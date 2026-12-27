alter table public.submissions add column registration_number bigint, add column registration_claimed_by uuid references auth.users(id) on delete set null;
alter table public.submissions add constraint registration_number_valid check (registration_number is null or (registration_number>0 and form_slug in ('member-update','youth-update','first-timer') and category in ('membership','visitor')));
create unique index registration_number_unique on public.submissions(category,registration_number) where registration_number is not null;
create index registration_claimed_by_idx on public.submissions(registration_claimed_by) where registration_claimed_by is not null;
create sequence oasis_private.visitor_registration_seq;
revoke all on sequence oasis_private.visitor_registration_seq from public,anon,authenticated;
CREATE OR REPLACE FUNCTION oasis_private.assign_member_number()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare last_assigned bigint; receipt text; reserved bigint;
begin
 if tg_op='UPDATE' then
  if new.membership_number is distinct from old.membership_number then raise exception 'Membership numbers are permanent';end if;
  return new;
 end if;
 perform pg_advisory_xact_lock(hashtextextended('oasis_member_number',0));
 if new.membership_number is null then
  receipt:=coalesce(nullif(current_setting('oasis.review_submission',true),''),nullif(current_setting('oasis.registration_reservation',true),''));
  if receipt is not null and auth.uid() is not null and oasis_private.my_role()='owner' then
   select registration_number into reserved from public.submissions where id=receipt::uuid and category='membership' and form_slug in ('member-update','youth-update') and status in ('new','reviewed') and member_id is null for update;
   if reserved is not null and exists(select 1 from public.members where membership_number=reserved) then reserved:=null;end if;
  end if;
  new.membership_number:=coalesce(reserved,nextval('oasis_private.member_number_seq'::regclass));
 else
  -- Browser clients cannot assign numbers, except the existing verified recovery path.
  if auth.uid() is not null and not exists(select 1 from oasis_private.ops_recovery r where r.object_type='members' and r.row_key=new.id::text and r.restored_at is null and r.data->>'membership_number'=new.membership_number::text) then
   raise exception 'Membership numbers are assigned automatically';
  end if;
  select last_value into last_assigned from oasis_private.member_number_seq;
  if new.membership_number>last_assigned then perform setval('oasis_private.member_number_seq'::regclass,new.membership_number,true);end if;
 end if;
 return new;
end $function$
;
CREATE OR REPLACE FUNCTION oasis_private.ops_dispatch(a text, p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); r text; account oasis_private.portal_accounts%rowtype; m public.members%rowtype;
 prog oasis_private.ops_programmes%rowtype; part oasis_private.ops_participants%rowtype;
 ch oasis_private.ops_profile_changes%rowtype; rec oasis_private.ops_recovery%rowtype;
 target_id uuid; mid uuid; dep text; d jsonb; result jsonb; v text; key text; membership_action text; verified_email text; member_group text;
 staff boolean; membership boolean; events boolean; care boolean; owner boolean;
begin
 if u is null then raise exception 'Sign in first'; end if;
 if not oasis_private.mfa_ok() then raise exception 'Complete authenticator verification first'; end if;
 if not exists(select 1 from auth.users where auth.users.id=u and email_confirmed_at is not null) then raise exception 'Confirm your account email first'; end if;
 if p is null or jsonb_typeof(p)<>'object' or octet_length(p::text)>12000 then raise exception 'Invalid request'; end if;
 r:=oasis_private.my_role(); staff:=coalesce(r in ('owner','membership','events','prayer','editor','bbc'),false);
 owner:=coalesce(r='owner',false); membership:=owner; events:=owner or coalesce(r='events',false); care:=owner or coalesce(r='prayer',false);
 select * into account from oasis_private.portal_accounts where user_id=u;
 -- Portal actions intentionally never use user-supplied user_id for ownership.
 if a='account' then
  return jsonb_build_object('account',case when account.user_id is not null then to_jsonb(account)-'user_id' else null end,
   'email',(select email from auth.users where auth.users.id=u),'staff_role',r);
 elsif a='request_account' then
  if account.state='approved' then raise exception 'Account is already approved'; end if;
  v:=trim(coalesce(p->>'display_name',''));if length(v) not between 1 and 200 then raise exception 'Enter your full name'; end if;
  if coalesce(p->>'phone','') not in ('') and p->>'phone' !~ '^[+0-9 ()-]{7,25}$' then raise exception 'Invalid number'; end if;
  if not oasis_private.valid_department_claims(coalesce(p->>'department_choices',account.department_choices,'')) then raise exception 'Choose departments from the current list';end if;
  if coalesce(p->>'membership_intent','unknown') not in ('member','guest','unknown') then raise exception 'Choose your connection to Oasis';end if;
  insert into oasis_private.portal_accounts(user_id,display_name,call_phone,contact_opt_in,department_choices,membership_intent)
   values(u,v,coalesce(p->>'phone',''),coalesce((p->>'contact_opt_in')::boolean,false),coalesce(p->>'department_choices',account.department_choices,''),coalesce(p->>'membership_intent','unknown'))
   on conflict(user_id) do update set display_name=excluded.display_name,call_phone=excluded.call_phone,contact_opt_in=excluded.contact_opt_in,department_choices=excluded.department_choices,membership_intent=excluded.membership_intent,state='pending';
  return '{"ok":true}'::jsonb;
 elsif a='portal_programmes' then
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.starts_at) from (select id,title,kind,starts_at,description,registration_open,checkin_open,fee_copy from oasis_private.ops_programmes where published and not archived and start_time_confirmed and not attendance_test and starts_at>=now()-interval '1 day' order by starts_at limit 250) x),'[]');
 elsif a='portal_home' then
  if account.user_id is null then raise exception 'Request your account first'; end if;
  -- Pending applicants can see their own participation/reading only, not the member register.
  if account.state='approved' and account.member_id is not null then select * into m from public.members where public.members.id=account.member_id; end if;
  return jsonb_build_object('profile',case when m.id is null then null else jsonb_build_object('full_name',m.full_name,'phone',m.phone,'email',m.email,'whatsapp_phone',m.details->>'whatsapp_phone','birthday_month_day',m.details->>'birthday_month_day','occupation',m.details->>'occupation','school',m.details->>'school','student_status',m.details->>'student_status','preferred_title',m.details->>'preferred_title','other_title',m.details->>'other_title','gender',m.details->>'gender','marital_status',m.details->>'marital_status','work_study_status',m.details->>'work_study_status','area',m.details->>'area','course',m.details->>'course','level',m.details->>'level') end,
   'changes',coalesce((select jsonb_agg(jsonb_build_object('id',q.id,'state',q.state,'created_at',q.created_at) order by q.created_at desc) from oasis_private.ops_profile_changes q where q.user_id=u),'[]'),
   'registrations',coalesce((select jsonb_agg(to_jsonb(x) order by x.starts_at desc) from (select t.id,t.programme_id,t.pass_code,t.attended_at,t.attendance_method,t.payment_status,t.certificate,t.feedback,e.title,e.starts_at,e.kind from oasis_private.ops_participants t join oasis_private.ops_programmes e on t.programme_id=e.id where not e.attendance_test and (t.user_id=u or (account.state='approved' and account.member_id is not null and t.member_id=account.member_id)) order by e.starts_at desc limit 500) x),'[]'),
   'reading',coalesce((select jsonb_agg(plan_year::text||':'||day_number::text) from oasis_private.ops_reading z where z.user_id=u),'[]'),
   'saved',coalesce((select jsonb_agg(to_jsonb(x)-'user_id') from oasis_private.ops_saved x where x.user_id=u),'[]'),
   'care',coalesce((select jsonb_agg(jsonb_build_object('id',x.id,'category',x.category,'status',x.status,'preferred_date',x.preferred_date,'created_at',x.created_at) order by x.created_at desc) from oasis_private.ops_care x where x.user_id=u),'[]'),
   'units',coalesce((select jsonb_agg(jsonb_build_object('unit_slug',x.unit_slug,'status',x.status,'role_label',x.role_label,'title',c.title)) from oasis_private.ops_units x join public.content c on c.kind='ministry' and c.slug=x.unit_slug where account.state='approved' and x.member_id=account.member_id),'[]'),
   'leader_units',coalesce((select jsonb_agg(jsonb_build_object('slug',c.slug,'title',c.title)) from oasis_private.ops_unit_leaders x join public.content c on c.kind='ministry' and c.slug=x.unit_slug where x.user_id=u and account.state='approved' and account.member_id is not null),'[]'),
   'bbc',coalesce((select jsonb_agg(jsonb_build_object('title',e.title,'score',x.score,'total',jsonb_array_length(x.questions),'submitted_at',x.submitted_at) order by x.submitted_at desc) from oasis_private.ops_bbc_links l join public.exam_attempts x on x.id=l.attempt_id join public.exams e on e.id=x.exam_id where l.user_id=u and x.submitted_at is not null),'[]'));
 elsif a='contact_preference' then
  update oasis_private.portal_accounts set contact_opt_in=coalesce((p->>'enabled')::boolean,false) where user_id=u;
  return '{"ok":true}';
 elsif a='request_departments' then
  if account.user_id is null or account.state='declined' then raise exception 'Request or restore your portal account first';end if;
  v:=coalesce(p->>'department_choices','');
  if not oasis_private.valid_department_claims(v) then raise exception 'Choose departments from the current list';end if;
  if account.state='approved' and account.member_id is not null then
   if v='' then raise exception 'Choose at least one department to request';end if;
   if exists(select 1 from oasis_private.ops_profile_changes where user_id=u and state='pending') then raise exception 'A profile update is already awaiting review';end if;
   insert into oasis_private.ops_profile_changes(user_id,member_id,data) values(u,account.member_id,jsonb_build_object('departments',v));
  else
   update oasis_private.portal_accounts set department_choices=v where user_id=u;
  end if;
  return '{"ok":true}'::jsonb;
 elsif a='request_profile_change' then
  if account.state is distinct from 'approved' or account.member_id is null then raise exception 'A staff-approved member link is required'; end if;
  d:=p->'data';
  if jsonb_typeof(d) is distinct from 'object' or d='{}'::jsonb then raise exception 'Enter updates'; end if;
  for key in select jsonb_object_keys(d) loop
   if key not in ('phone','email','whatsapp_phone','birthday_month_day','occupation','school','student_status','preferred_title','other_title','gender','marital_status','work_study_status','area','course','level') or jsonb_typeof(d->key)<>'string' or length(d->>key)>200 then raise exception 'Invalid update field'; end if;
   v:=trim(d->>key);
   if v='' then raise exception 'Only send non-empty changes'; end if;
   if key in ('phone','whatsapp_phone') and v !~ '^[+0-9 ()-]{7,25}$' then raise exception 'Invalid phone'; end if;
   if key='email' and v !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then raise exception 'Invalid email'; end if;
   if key='birthday_month_day' and not oasis_private.valid_birthday(v) then raise exception 'Choose a valid day and month'; end if;
   if key in ('preferred_title','gender','marital_status','work_study_status','student_status') and not exists(select 1 from public.forms f cross join lateral jsonb_array_elements(f.fields) z cross join lateral jsonb_array_elements_text(case when jsonb_typeof(z->'options')='array' then z->'options' else '[]'::jsonb end) opt where f.slug='member-update' and z->>'key'=key and opt=v) then raise exception 'Select an available profile option';end if;
  end loop;
  if exists(select 1 from oasis_private.ops_profile_changes where user_id=u and state='pending') then raise exception 'A profile update is already awaiting review'; end if;
  insert into oasis_private.ops_profile_changes(user_id,member_id,data) values(u,account.member_id,d);
  return '{"ok":true}';
 elsif a in ('register','self_checkin') then
  if account.user_id is null or account.state='declined' then raise exception 'Request your portal account first'; end if;
  if a='register' then select * into prog from oasis_private.ops_programmes where ops_programmes.id=(p->>'programme_id')::uuid and published and not archived and not attendance_test and start_time_confirmed and registration_open and starts_at>=now()-interval '1 day';
  else select * into prog from oasis_private.ops_programmes where checkin_code=(p->>'code')::uuid and published and not archived and not attendance_test and start_time_confirmed and checkin_open and not attendance_complete and starts_at between now()-interval '6 hours' and now()+interval '1 hour'; end if;
  if prog.id is null then raise exception 'Registration or check-in is not currently open'; end if;
  mid:=case when account.state='approved' then account.member_id else null end;
  if mid is not null then select * into m from public.members where public.members.id=mid; end if;
  -- Serialise matching registrations for the same programme.
  perform pg_advisory_xact_lock(hashtextextended(prog.id::text,0));
  select * into part from oasis_private.ops_participants t where t.programme_id=prog.id and (t.user_id=u or (mid is not null and t.member_id=mid)) order by (t.user_id=u) desc limit 1;
  if part.id is null then
   insert into oasis_private.ops_participants(programme_id,user_id,member_id,display_name,payment_status)
    values(prog.id,u,mid,coalesce(m.full_name,account.display_name),case when prog.fee_copy='' then 'not required' else 'pending' end) returning * into part;
  elsif part.user_id is null then update oasis_private.ops_participants set user_id=u where ops_participants.id=part.id; end if;
  if a='self_checkin' and part.attended_at is null then update oasis_private.ops_participants set attended_at=now(),attendance_method='self QR' where ops_participants.id=part.id; end if;
  return jsonb_build_object('registered',true,'title',prog.title,'pass_code',part.pass_code,'checked_in',a='self_checkin' or part.attended_at is not null);
 elsif a='feedback' then
  update oasis_private.ops_participants t set feedback=trim(coalesce(p->>'text','')) where t.id=(p->>'id')::uuid and (t.user_id=u or (account.state='approved' and account.member_id is not null and t.member_id=account.member_id)) and t.attended_at is not null;
  if not found then raise exception 'Feedback is available for your attended programmes only'; end if;return '{"ok":true}';
 elsif a='portal_care' then
  if account.user_id is null or account.state='declined' then raise exception 'Request your account first'; end if;
  if (select count(*) from oasis_private.ops_care where user_id=u and created_at>now()-interval '1 day')>=3 then raise exception 'Please wait before submitting another request'; end if;
  insert into oasis_private.ops_care(user_id,display_name,category,request,preferred_date) values(u,account.display_name,p->>'category',trim(p->>'request'),nullif(p->>'preferred_date','')::date);
  return '{"ok":true}';
 elsif a='reading' then
  if coalesce((p->>'completed')::boolean,false) then
   insert into oasis_private.ops_reading(user_id,plan_year,day_number) values(u,(p->>'year')::int,(p->>'day')::int) on conflict do nothing;
  else delete from oasis_private.ops_reading where user_id=u and plan_year=(p->>'year')::int and day_number=(p->>'day')::int;end if;
  return '{"ok":true}';
 elsif a='reading_import' then
  if jsonb_typeof(p->'days') is distinct from 'array' or jsonb_array_length(p->'days')>365 then raise exception 'Invalid plan days';end if;
  insert into oasis_private.ops_reading(user_id,plan_year,day_number)
   select u,(p->>'year')::int,value::int from jsonb_array_elements_text(p->'days') on conflict do nothing;
  return '{"ok":true}';
 elsif a='save_sermon' then
  if (select count(*) from oasis_private.ops_saved where user_id=u)>=500 then raise exception 'Your saved list is full';end if;
  insert into oasis_private.ops_saved(user_id,title,url) values(u,trim(p->>'title'),p->>'url') on conflict(user_id,url) do nothing;return '{"ok":true}';
 elsif a='remove_sermon' then
  delete from oasis_private.ops_saved where user_id=u and ops_saved.id=(p->>'id')::uuid;return '{"ok":true}';
 elsif a='link_bbc' then
  -- The candidate's existing unguessable exam token is the proof, never a name match.
  select x.id into target_id from public.exam_attempts x where (x.secret=(p->>'token')::uuid or exists(select 1 from public.exam_codes c where c.id=x.code_id and c.code=(p->>'token')::uuid)) and x.submitted_at is not null;
  if target_id is null then raise exception 'Submitted exam token not found';end if;
  insert into oasis_private.ops_bbc_links(user_id,attempt_id) values(u,target_id) on conflict do nothing;
  if not exists(select 1 from oasis_private.ops_bbc_links where user_id=u and attempt_id=target_id) then raise exception 'Attempt is already linked';end if;
  return '{"ok":true}';
 elsif a='unit_roster' then
  dep:=p->>'unit';
  if not membership and not (coalesce(account.state='approved',false) and account.member_id is not null and exists(select 1 from oasis_private.ops_unit_leaders z where z.user_id=u and z.unit_slug=dep)) then raise exception 'Unit access denied';end if;
  return coalesce((select jsonb_agg(jsonb_build_object('member_id',z.member_id,'full_name',n.full_name,'status',z.status,'role_label',z.role_label) order by n.full_name) from oasis_private.ops_units z join public.members n on n.id=z.member_id where z.unit_slug=dep),'[]');
 elsif a='unit_status' then
  dep:=p->>'unit';if not membership and not (coalesce(account.state='approved',false) and account.member_id is not null and exists(select 1 from oasis_private.ops_unit_leaders z where z.user_id=u and z.unit_slug=dep)) then raise exception 'Unit access denied';end if;
  update oasis_private.ops_units set status=p->>'status',role_label=coalesce(p->>'role_label','') where unit_slug=dep and member_id=(p->>'member_id')::uuid;
  return '{"ok":true}';
 end if;
 -- Staff-only operations. Caller privileges are checked again for each data category.
 if not staff then raise exception 'Staff access required';end if;
 if a='staff_home' then
  return jsonb_build_object('role',r,
   'programmes',case when events then coalesce((select jsonb_agg(to_jsonb(x) order by x.starts_at desc) from (select e.*, (select count(*) from oasis_private.ops_participants t where t.programme_id=e.id) registered,(select count(*) from oasis_private.ops_participants t where t.programme_id=e.id and attended_at is not null) attended from oasis_private.ops_programmes e where not e.attendance_test order by e.starts_at desc limit 250) x),'[]') else '[]'::jsonb end,
   'accounts',case when membership then coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select q.*,au.email,(select coalesce(jsonb_agg(case when s.category='visitor' then 'OWBC-V-'||lpad(s.registration_number::text,greatest(3,length(s.registration_number::text)),'0') else oasis_private.display_member_number(s.registration_number) end order by s.created_at desc),'[]'::jsonb) from public.submissions s where s.registration_claimed_by=q.user_id and s.registration_number is not null) as registration_refs from oasis_private.portal_accounts q join auth.users au on au.id=q.user_id order by q.created_at desc limit 500) x),'[]') else '[]'::jsonb end,
   'profile_changes',case when membership then coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select q.*,n.full_name from oasis_private.ops_profile_changes q left join public.members n on n.id=q.member_id order by q.created_at desc limit 500) x),'[]') else '[]'::jsonb end,
   'templates',case when membership or owner then coalesce((select jsonb_agg(to_jsonb(x)) from oasis_private.ops_templates x),'[]') else '[]'::jsonb end,
   'unit_leaders',case when membership then coalesce((select jsonb_agg(jsonb_build_object('unit_slug',z.unit_slug,'user_id',z.user_id,'display_name',q.display_name)) from oasis_private.ops_unit_leaders z join oasis_private.portal_accounts q on q.user_id=z.user_id),'[]') else '[]'::jsonb end,
   'staff',case when membership or care or r='membership' then coalesce((select jsonb_agg(jsonb_build_object('id',z.user_id,'email',au.email,'role',z.role)) from public.admin_roles z join auth.users au on au.id=z.user_id where z.role in ('owner','membership','prayer')),'[]') else '[]'::jsonb end);
 elsif a='followup_directory' and (owner or r='membership') then
  -- Bounded, limited-field directory; no raw register or contact export.
  v:=trim(left(coalesce(p->>'search',''),100));
  return jsonb_build_object('total',(select count(*) from public.members n where v='' or strpos(lower(n.full_name),lower(v))>0),
   'rows',coalesce((select jsonb_agg(to_jsonb(x) order by x.full_name,x.id) from
    (select n.id,n.full_name,n.details->>'membership_status' as membership_status,
     coalesce((select string_agg(c.title,', ' order by c.title) from oasis_private.ops_units z join public.content c on c.kind='ministry' and c.slug=z.unit_slug where z.member_id=n.id and z.status='active'),'') departments
     from public.members n where v='' or strpos(lower(n.full_name),lower(v))>0
     order by n.full_name,n.id limit 25 offset greatest(0,least(100000,coalesce((p->>'offset')::integer,0)))) x),'[]'::jsonb));
 elsif a='members_brief' and (membership or events) then
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.full_name) from (select n.id,n.full_name from public.members n order by n.full_name limit 2000) x),'[]');
 elsif a='approve_account' and membership then
  target_id:=(p->>'user_id')::uuid;mid:=nullif(p->>'member_id','')::uuid;
  if coalesce(p->>'state','') not in ('approved','declined','pending') then raise exception 'Invalid account status'; end if;
  select * into account from oasis_private.portal_accounts q where q.user_id=target_id for update;
  if not found then raise exception 'Account request not found';end if;
  if p->>'state'='approved' then
   select trim(au.email) into verified_email from auth.users au where au.id=target_id and au.email_confirmed_at is not null and not coalesce(au.is_anonymous,false);
   if verified_email is null or verified_email='' then raise exception 'The account email must be verified before approval';end if;
   membership_action:=coalesce(p->>'membership_action',case when mid is not null then 'link' else '' end);
   if membership_action not in ('new','link','account_only') then raise exception 'Refresh the dashboard and choose create member, link existing member or account only';end if;
   if membership_action='new' then
    if coalesce((p->>'confirmed')::boolean,false) is not true then raise exception 'Confirm the person is a genuine Oasis member';end if;
    if account.member_id is not null then mid:=account.member_id;
    else
     if mid is not null then raise exception 'Clear the existing member selection before creating a new record';end if;
     lock table public.members in share row exclusive mode;
     d:=jsonb_build_object('full_name',account.display_name,'phone',account.call_phone,'email',verified_email);
     if exists(select 1 from oasis_private.member_candidates(d)) then raise exception 'A possible existing member matches this name or contact. Review and link the correct record or resolve the match first.';end if;
     member_group:=coalesce(p->>'member_group','');
     if member_group not in ('','Adult','Teenager','Child') then raise exception 'Choose a valid member group';end if;
     perform set_config('oasis.registration_reservation',coalesce((select s.id::text from public.submissions s where s.registration_claimed_by=target_id and s.category='membership' and s.registration_number is not null and s.member_id is null and s.status in ('new','reviewed') and lower(trim(s.data->>'email'))=lower(verified_email) order by s.created_at desc limit 1),''),true);
     insert into public.members(full_name,phone,email,details) values(trim(account.display_name),trim(account.call_phone),verified_email,jsonb_build_object('membership_status','New member')||case when member_group<>'' then jsonb_build_object('member_group',member_group) else '{}'::jsonb end) returning id into mid;
     perform set_config('oasis.registration_reservation','',true);
    end if;
   elsif membership_action='link' then
    if mid is null then raise exception 'Select the existing member record';end if;
   else
    if account.member_id is not null then raise exception 'This account is already linked. Review the existing link before changing it.';end if;
    mid:=null;
   end if;
   if mid is not null and exists(select 1 from oasis_private.portal_accounts q where q.member_id=mid and q.user_id<>target_id) then raise exception 'Member is already linked to another account';end if;
  end if;
  if mid is not null and not exists(select 1 from public.members n where n.id=mid) then raise exception 'Member record not found';end if;
  delete from oasis_private.ops_unit_leaders z where z.user_id=target_id and exists(select 1 from oasis_private.portal_accounts q where q.user_id=target_id and (p->>'state'<>'approved' or q.member_id is distinct from mid));
  update oasis_private.portal_accounts set state=p->>'state',member_id=case when p->>'state'='approved' then mid else null end,membership_intent=case when p->>'state'='approved' and mid is not null then 'member' when p->>'state'='approved' and membership_action='account_only' then 'guest' else membership_intent end where user_id=target_id;
  if not found then raise exception 'Account request not found';end if;
  if p->>'state'='approved' and mid is not null then
   perform oasis_private.apply_department_claims(mid,(select q.department_choices from oasis_private.portal_accounts q where q.user_id=target_id));
   update public.submissions s set member_id=mid where s.registration_claimed_by=target_id and s.category='visitor' and s.member_id is null and lower(trim(s.data->>'email'))=lower(verified_email);
   update oasis_private.ops_participants t set member_id=mid where t.user_id=target_id and t.member_id is null and not exists(select 1 from oasis_private.ops_participants z where z.programme_id=t.programme_id and z.member_id=mid);
  end if;
  return '{"ok":true}';
 elsif a='review_profile' and membership then
  select * into ch from oasis_private.ops_profile_changes where ops_profile_changes.id=(p->>'id')::uuid and state='pending' for update;
  if not found then raise exception 'Request is no longer pending';end if;
  if p->>'state'='approved' then
   if jsonb_typeof(p->'fields') is distinct from 'array' or jsonb_array_length(p->'fields')=0 then raise exception 'Select the updates to approve';end if;
   if exists(select 1 from jsonb_array_elements_text(p->'fields') k where not(ch.data?k)) then raise exception 'Unknown requested field';end if;
   ch.data:=(select jsonb_object_agg(j.key,j.value) from jsonb_each(ch.data) j where j.key in (select jsonb_array_elements_text(p->'fields')));
   if not exists(select 1 from oasis_private.portal_accounts q where q.user_id=ch.user_id and q.state='approved' and q.member_id=ch.member_id) then raise exception 'Account link is no longer valid';end if;
   -- Prevent a conflicting contact assignment. Existing member name is never overwritten.
   if exists(select 1 from public.members n where n.id<>ch.member_id and ((ch.data?'phone' and public.normalize_phone(ch.data->>'phone') in (n.normalized_phone,public.normalize_phone(n.details->>'whatsapp_phone'))) or (ch.data?'whatsapp_phone' and public.normalize_phone(ch.data->>'whatsapp_phone') in (n.normalized_phone,public.normalize_phone(n.details->>'whatsapp_phone'))) or (ch.data?'email' and lower(ch.data->>'email')=lower(n.email)))) then raise exception 'Contact matches another profile; resolve manually';end if;
   if ch.data?'departments' then perform oasis_private.apply_department_claims(ch.member_id,ch.data->>'departments');end if;
   update public.members n set phone=coalesce(ch.data->>'phone',n.phone),email=coalesce(ch.data->>'email',n.email),details=n.details||(ch.data-'phone'-'email'-'departments') where n.id=ch.member_id and (ch.data-'departments')<>'{}'::jsonb;
  elsif p->>'state'<>'declined' then raise exception 'Invalid review status'; end if;
  update oasis_private.ops_profile_changes set state=p->>'state',approved_fields=case when p->>'state'='approved' then array(select jsonb_object_keys(ch.data)) else '{}'::text[] end where ops_profile_changes.id=ch.id;return '{"ok":true}';
 elsif a='programme_save' and events then
  target_id:=nullif(p->>'id','')::uuid;
  if target_id is null then
   insert into oasis_private.ops_programmes(title,kind,starts_at,description,published,registration_open,fee_copy)
   values(trim(p->>'title'),p->>'kind',(p->>'starts_at')::timestamptz,coalesce(p->>'description',''),coalesce((p->>'published')::boolean,false),coalesce((p->>'registration_open')::boolean,false),coalesce(p->>'fee_copy','')) returning ops_programmes.id into target_id;
  else
   update oasis_private.ops_programmes e set title=trim(p->>'title'),kind=p->>'kind',starts_at=(p->>'starts_at')::timestamptz,description=coalesce(p->>'description',''),published=coalesce((p->>'published')::boolean,false),registration_open=coalesce((p->>'registration_open')::boolean,false),fee_copy=coalesce(p->>'fee_copy',''),start_time_confirmed=true,calendar_sync_locked=true where e.id=target_id and not e.attendance_test;
  end if;
  return jsonb_build_object('id',target_id);
 elsif a='programme_state' and events then
  update oasis_private.ops_programmes e set
   checkin_open=case when p->>'operation'='open' then true when p->>'operation' in ('close','complete','archive') then false else e.checkin_open end,
   attendance_complete=case when p->>'operation'='complete' then true when p->>'operation'='open' then false else e.attendance_complete end,
   archived=case when p->>'operation'='archive' then true when p->>'operation'='restore' then false else e.archived end
  where e.id=(p->>'id')::uuid and not e.attendance_test and (p->>'operation'<>'open' or e.start_time_confirmed) and p->>'operation' in ('open','close','complete','archive','restore');
  if not found then raise exception 'Programme/action not found';end if;return '{"ok":true}';
 elsif a='participants' and events then
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.display_name) from (select id,member_id,display_name,registered_at,attended_at,attendance_method,payment_status,certificate,feedback,pass_code from oasis_private.ops_participants where programme_id=(p->>'id')::uuid order by display_name limit 2000) x),'[]');
 elsif a='staff_guest' and events then
  select * into prog from oasis_private.ops_programmes e where e.id=(p->>'programme_id')::uuid and not e.archived;
  if prog.id is null then raise exception 'Programme not found';end if;
  v:=trim(coalesce(p->>'display_name',''));
  if length(v) not between 1 and 200 then raise exception 'Enter participant name';end if;
  perform pg_advisory_xact_lock(hashtextextended(prog.id::text,0));
  if exists(select 1 from oasis_private.ops_participants t where t.programme_id=prog.id and lower(trim(t.display_name))=lower(v)) then raise exception 'A participant with that name already exists. Review the register first.';end if;
  insert into oasis_private.ops_participants(programme_id,display_name,attended_at,attendance_method,payment_status) values(prog.id,v,now(),'staff',case when prog.fee_copy='' then 'not required' else 'pending' end);
  return '{"ok":true}';
 elsif a='staff_attendance' and events then
  select * into prog from oasis_private.ops_programmes e where e.id=(p->>'programme_id')::uuid and not e.archived;
  if prog.id is null then raise exception 'Programme not found';end if;
  perform pg_advisory_xact_lock(hashtextextended(prog.id::text,0));
  mid:=nullif(p->>'member_id','')::uuid;
  if mid is not null then
   select * into m from public.members n where n.id=mid;if not found then raise exception 'Member not found';end if;
   select * into part from oasis_private.ops_participants t where t.programme_id=prog.id and t.member_id=mid;
   if part.id is null then
    insert into oasis_private.ops_participants(programme_id,member_id,display_name,payment_status) values(prog.id,mid,m.full_name,case when prog.fee_copy='' then 'not required' else 'pending' end) returning * into part;
   end if;
  else select * into part from oasis_private.ops_participants t where t.programme_id=prog.id and t.pass_code=(p->>'pass_code')::uuid;end if;
  if part.id is null then raise exception 'Pass not recognised for this programme';end if;
  update oasis_private.ops_participants t set attended_at=coalesce(t.attended_at,now()),attendance_method='staff' where t.id=part.id;
  return jsonb_build_object('name',part.display_name);
 elsif a='participant_update' and events then
  update oasis_private.ops_participants t set
   payment_status=coalesce(p->>'payment_status',t.payment_status),
   certificate=case when p?'certificate' then (p->>'certificate')::boolean else t.certificate end,
   attended_at=case when p->>'operation'='undo_checkin' then null else t.attended_at end,
   attendance_method=case when p->>'operation'='undo_checkin' then null else t.attendance_method end
  where t.id=(p->>'id')::uuid and (not coalesce((p->>'certificate')::boolean,false) or t.attended_at is not null);
  if not found then raise exception 'Participant not found or attendance not verified';end if;return '{"ok":true}';
 elsif a='absence_report' and membership then
  -- Only sessions explicitly marked complete, never infer actual absence from incomplete records.
  with sessions as(select e.id from oasis_private.ops_programmes e where e.kind='service' and e.attendance_complete and not e.archived and e.starts_at<=now() order by e.starts_at desc limit 3)
  select jsonb_build_object('sessions',(select count(*) from sessions),'not_recorded',case when (select count(*) from sessions)=3 then coalesce((select jsonb_agg(jsonb_build_object('id',n.id,'full_name',n.full_name) order by n.full_name) from public.members n where not exists(select 1 from oasis_private.ops_participants t join sessions s on s.id=t.programme_id where t.member_id=n.id and t.attended_at is not null)),'[]') else '[]'::jsonb end) into result;
  return result;
 elsif a='followups' and (membership or r='membership') then
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select s.id,s.created_at,s.data->>'full_name' as name,s.data->>'phone' as phone,s.data->>'whatsapp_phone' as whatsapp,s.data->>'follow_up' as permission,s.data->>'interested_unit' as interested_unit,s.status,coalesce(f.state,'new') stage,f.assigned_to,f.next_contact,f.last_contact,f.notes from public.submissions s left join oasis_private.ops_followups f on f.visitor_id=s.id where s.category='visitor' and s.status<>'archived' order by s.created_at desc limit 500) x),'[]');
 elsif a='followup_save' and (membership or r='membership') then
  target_id:=(p->>'id')::uuid;
  if not exists(select 1 from public.submissions s where s.id=target_id and s.category='visitor') then raise exception 'Visitor not found';end if;
  if nullif(p->>'assigned_to','') is not null and not exists(select 1 from public.admin_roles z where z.user_id=(p->>'assigned_to')::uuid and z.role in ('owner','membership')) then raise exception 'Select a membership officer';end if;
  insert into oasis_private.ops_followups(visitor_id,assigned_to,state,next_contact,last_contact,notes) values(target_id,nullif(p->>'assigned_to','')::uuid,p->>'state',nullif(p->>'next_contact','')::date,nullif(p->>'last_contact','')::date,coalesce(p->>'notes',''))
   on conflict(visitor_id) do update set assigned_to=excluded.assigned_to,state=excluded.state,next_contact=excluded.next_contact,last_contact=excluded.last_contact,notes=excluded.notes,updated_at=now();
  return '{"ok":true}';
 elsif a='care_list' and care then
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select * from oasis_private.ops_care order by created_at desc limit 500) x),'[]');
 elsif a='prayer_tracker' and care then
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select s.id,s.created_at,s.data->>'full_name' as name,coalesce(z.state,'received') state,z.assigned_to,z.notes from public.submissions s left join oasis_private.ops_prayer_status z on z.submission_id=s.id where s.category='prayer' and s.status<>'archived' order by s.created_at desc limit 300) x),'[]');
 elsif a='prayer_track' and care then
  target_id:=(p->>'id')::uuid;
  if not exists(select 1 from public.submissions s where s.id=target_id and s.category='prayer') then raise exception 'Prayer request not found';end if;
  if nullif(p->>'assigned_to','') is not null and not exists(select 1 from public.admin_roles z where z.user_id=(p->>'assigned_to')::uuid and z.role in ('owner','prayer')) then raise exception 'Choose a prayer care officer';end if;
  insert into oasis_private.ops_prayer_status(submission_id,state,assigned_to,notes) values(target_id,p->>'state',nullif(p->>'assigned_to','')::uuid,coalesce(p->>'notes','')) on conflict(submission_id) do update set state=excluded.state,assigned_to=excluded.assigned_to,notes=excluded.notes,updated_at=now();
  return '{"ok":true}';
 elsif a='care_save' and care then
  if nullif(p->>'assigned_to','') is not null and not exists(select 1 from public.admin_roles z where z.user_id=(p->>'assigned_to')::uuid and z.role in ('owner','prayer')) then raise exception 'Choose a prayer care officer';end if;
  target_id:=nullif(p->>'id','')::uuid;
  if target_id is null then insert into oasis_private.ops_care(display_name,category,request,preferred_date,status,confidential_note,assigned_to) values(trim(coalesce(p->>'display_name','')),p->>'category',p->>'request',nullif(p->>'preferred_date','')::date,p->>'status',coalesce(p->>'note',''),nullif(p->>'assigned_to','')::uuid);
  else update oasis_private.ops_care c set status=p->>'status',confidential_note=coalesce(p->>'note',''),preferred_date=nullif(p->>'preferred_date','')::date,assigned_to=nullif(p->>'assigned_to','')::uuid where c.id=target_id;end if;
  return '{"ok":true}';
 elsif a='unit_add' and membership then
  dep:=p->>'unit';if not exists(select 1 from public.content c where c.kind='ministry' and c.slug=dep) then raise exception 'Unknown department';end if;
  insert into oasis_private.ops_units(unit_slug,member_id,role_label,status) values(dep,(p->>'member_id')::uuid,coalesce(p->>'role_label',''),'active') on conflict(unit_slug,member_id) do update set status='active',role_label=excluded.role_label;
  return '{"ok":true}';
 elsif a='unit_leader' and owner then
  dep:=p->>'unit';target_id:=(p->>'user_id')::uuid;
  if not exists(select 1 from public.content c where c.kind='ministry' and c.slug=dep) then raise exception 'Unknown department';end if;
  if coalesce((p->>'enabled')::boolean,false) then
   if not exists(select 1 from oasis_private.portal_accounts q where q.user_id=target_id and q.state='approved' and q.member_id is not null) then raise exception 'Approve and link the leader account first';end if;
   insert into oasis_private.ops_unit_leaders(unit_slug,user_id) values(dep,target_id) on conflict do nothing;
  else delete from oasis_private.ops_unit_leaders where unit_slug=dep and user_id=target_id;end if;return '{"ok":true}';
 elsif a='template_save' and membership then
  insert into oasis_private.ops_templates(title,body) values(trim(p->>'title'),trim(p->>'body'));return '{"ok":true}';
 elsif a='audit' and owner then
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.occurred_at desc) from (select z.id,z.object_type,z.row_key,z.action,z.occurred_at,au.email as actor from oasis_private.ops_audit z left join auth.users au on au.id=z.actor order by z.occurred_at desc limit 300) x),'[]');
 elsif a='recovery' and owner then
  return coalesce((select jsonb_agg(jsonb_build_object('id',z.id,'object_type',z.object_type,'row_key',z.row_key,'deleted_at',z.deleted_at,'restored_at',z.restored_at) order by z.deleted_at desc) from (select * from oasis_private.ops_recovery order by deleted_at desc limit 300) z),'[]');
 elsif a='restore' and owner then
  select * into rec from oasis_private.ops_recovery z where z.id=(p->>'id')::bigint and restored_at is null for update;
  if not found then raise exception 'Recovery record not available';end if;
  case rec.object_type
   when 'members' then insert into public.members select * from jsonb_populate_record(null::public.members,rec.data);
   when 'submissions' then insert into public.submissions select * from jsonb_populate_record(null::public.submissions,rec.data);
   when 'content' then insert into public.content select * from jsonb_populate_record(null::public.content,rec.data);
   when 'forms' then insert into public.forms select * from jsonb_populate_record(null::public.forms,rec.data);
   else raise exception 'Unsupported recovery record';
  end case;
  update oasis_private.ops_recovery z set restored_at=now() where z.id=rec.id;return '{"ok":true}';
 elsif a='backup' and owner then
  -- Explicit private export. No auth tokens, exam answer keys/code secrets, or storage credentials.
  return jsonb_build_object('exported_at',now(),'members',(select coalesce(jsonb_agg(to_jsonb(n)),'[]') from public.members n),
   'submissions',(select coalesce(jsonb_agg(to_jsonb(n)),'[]') from public.submissions n),
   'member_history',(select coalesce(jsonb_agg(to_jsonb(n)),'[]') from public.member_change_history n),
   'programmes',(select coalesce(jsonb_agg(to_jsonb(n)-'checkin_code'),'[]') from oasis_private.ops_programmes n),
   'participants',(select coalesce(jsonb_agg(to_jsonb(n)-'pass_code'),'[]') from oasis_private.ops_participants n),
   'accounts',(select coalesce(jsonb_agg(to_jsonb(n)),'[]') from oasis_private.portal_accounts n),
   'followups',(select coalesce(jsonb_agg(to_jsonb(n)),'[]') from oasis_private.ops_followups n),
   'care',(select coalesce(jsonb_agg(to_jsonb(n)),'[]') from oasis_private.ops_care n),
   'units',(select coalesce(jsonb_agg(to_jsonb(n)),'[]') from oasis_private.ops_units n),
   'unit_leaders',(select coalesce(jsonb_agg(to_jsonb(n)),'[]') from oasis_private.ops_unit_leaders n),
   'profile_changes',(select coalesce(jsonb_agg(to_jsonb(n)),'[]') from oasis_private.ops_profile_changes n),
   'reading',(select coalesce(jsonb_agg(to_jsonb(n)),'[]') from oasis_private.ops_reading n),
   'saved',(select coalesce(jsonb_agg(to_jsonb(n)),'[]') from oasis_private.ops_saved n),
   'recovery',(select coalesce(jsonb_agg(to_jsonb(n)),'[]') from oasis_private.ops_recovery n),
   'templates',(select coalesce(jsonb_agg(to_jsonb(n)),'[]') from oasis_private.ops_templates n), 'prayer_tracker',(select coalesce(jsonb_agg(to_jsonb(n)),'[]') from oasis_private.ops_prayer_status n));
 else raise exception 'Action not authorised';
 end if;
end $function$
;
create or replace function oasis_private.submit_registration(p_slug text,p_version integer,p_data jsonb,p_honeypot text default '',p_consent boolean default false)
returns jsonb language plpgsql security definer set search_path='' as $$
declare receipt_id uuid; n bigint; cat text; code text;
begin
 if p_slug not in ('member-update','youth-update','first-timer') or p_slug is null then raise exception 'Invalid registration form';end if;
 receipt_id:=oasis_private.submit_form(p_slug,p_version,p_data,p_honeypot,p_consent);
 select category into cat from public.submissions s where s.id=receipt_id;
 if cat='visitor' and p_slug='first-timer' then
  n:=nextval('oasis_private.visitor_registration_seq'::regclass);
  code:='OWBC-V-'||lpad(n::text,greatest(3,length(n::text)),'0');
 elsif cat='membership' and p_slug in ('member-update','youth-update') then
  perform pg_advisory_xact_lock(hashtextextended('oasis_member_number',0));
  n:=nextval('oasis_private.member_number_seq'::regclass);
  code:=oasis_private.display_member_number(n);
 else raise exception 'Registration form configuration changed';end if;
 update public.submissions s set registration_number=n where s.id=receipt_id;
 return jsonb_build_object('receipt',receipt_id,'code',code,'kind',cat);
end $$;
revoke all on function oasis_private.submit_registration(text,integer,jsonb,text,boolean) from public,anon,authenticated;
grant execute on function oasis_private.submit_registration(text,integer,jsonb,text,boolean) to anon,authenticated;
create or replace function public.oasis_submit_registration(p_slug text,p_version integer,p_data jsonb,p_honeypot text default '',p_consent boolean default false)
returns jsonb language sql security invoker set search_path='' as $$ select oasis_private.submit_registration(p_slug,p_version,p_data,p_honeypot,p_consent) $$;
revoke all on function public.oasis_submit_registration(text,integer,jsonb,text,boolean) from public,anon,authenticated;
grant execute on function public.oasis_submit_registration(text,integer,jsonb,text,boolean) to anon,authenticated;
create or replace function oasis_private.claim_registration(p_receipt uuid default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); verified text; s public.submissions%rowtype; refs jsonb;
begin
 if u is null or not oasis_private.mfa_ok() then raise exception 'Verified sign-in required' using errcode='42501';end if;
 select lower(trim(email)) into verified from auth.users where id=u and email_confirmed_at is not null and not coalesce(is_anonymous,false);
 if verified is null or verified='' then raise exception 'Verified sign-in required' using errcode='42501';end if;
 if p_receipt is not null then
  select * into s from public.submissions x where x.id=p_receipt and x.registration_number is not null and lower(trim(x.data->>'email'))=verified and (x.registration_claimed_by is null or x.registration_claimed_by=u) for update;
  if not found then raise exception 'Registration could not be linked. Sign in using the email on your form, or contact the church.' using errcode='42501';end if;
  if s.registration_claimed_by is null then
   update public.submissions set registration_claimed_by=u where id=s.id;
   perform oasis_private.connect_notice('intake-account:'||u,u,null,'account','Your Oasis registration is linked','Welcome to My Oasis. Your registration has been connected to your verified account. Staff will review your membership details; your permanent membership card will appear after approval.');
  end if;
 end if;
 select coalesce(jsonb_agg(jsonb_build_object('code',case when x.category='visitor' then 'OWBC-V-'||lpad(x.registration_number::text,greatest(3,length(x.registration_number::text)),'0') else oasis_private.display_member_number(x.registration_number) end,'kind',x.category,'created_at',x.created_at) order by x.created_at desc),'[]'::jsonb) into refs from public.submissions x where x.registration_claimed_by=u and x.registration_number is not null and lower(trim(x.data->>'email'))=verified;
 return jsonb_build_object('references',refs,'prefill',case when s.id is not null then jsonb_build_object('name',s.data->>'full_name','phone',s.data->>'phone','intent',case when s.category='visitor' then 'guest' else 'member' end) else null end);
end $$;
revoke all on function oasis_private.claim_registration(uuid) from public,anon,authenticated;
grant execute on function oasis_private.claim_registration(uuid) to authenticated;
create or replace function public.oasis_claim_registration(p_receipt uuid default null)
returns jsonb language sql security invoker set search_path='' as $$ select oasis_private.claim_registration(p_receipt) $$;
revoke all on function public.oasis_claim_registration(uuid) from public,anon,authenticated;
grant execute on function public.oasis_claim_registration(uuid) to authenticated;
notify pgrst,'reload schema';