-- Approved account contact reconciliation and persistent member profile review.
-- Private routines use existing authenticated owner approval and preserve membership IDs.
alter table oasis_private.portal_accounts add column if not exists profile_reviewed_at timestamptz;
alter table oasis_private.ops_profile_changes add column if not exists origin text not null default 'member' check (origin in ('member','signup_contact'));

create or replace function oasis_private.sync_signup_member_contact(p_user uuid,p_member uuid)
returns jsonb language plpgsql set search_path='' as $sync$
declare a oasis_private.portal_accounts%rowtype; m public.members%rowtype;
 verified_email text; claimed_phone text; normalized text; updates jsonb:='{}'; suggested jsonb:='{}'; pending_id uuid;
begin
 -- This internal function is called only by the approval trigger and one-time maintenance.
 select * into a from oasis_private.portal_accounts where user_id=p_user and state='approved' and member_id=p_member for update;
 if not found then return '{}'::jsonb;end if;
 select trim(email) into verified_email from auth.users where id=p_user and email_confirmed_at is not null and not coalesce(is_anonymous,false);
 if coalesce(verified_email,'')='' then return '{}'::jsonb;end if;
 select id into pending_id from oasis_private.ops_profile_changes where user_id=p_user and member_id=p_member and state='pending' order by created_at limit 1 for update;
 -- Serialize the uniqueness check against concurrent member writes. Existing duplicate
 -- contact records are never overwritten or moved to a different member.
 lock table public.members in share row exclusive mode;
 select * into m from public.members where id=p_member for update;
 if not found then return '{}'::jsonb;end if;
 if verified_email ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' and lower(trim(coalesce(m.email,'')))<>lower(verified_email) then
  if coalesce(trim(m.email),'')='' and not exists(select 1 from public.members n where n.id<>m.id and lower(trim(n.email))=lower(verified_email)) then
   updates:=updates||jsonb_build_object('email',verified_email);
  else suggested:=suggested||jsonb_build_object('email',verified_email);end if;
 end if;
 claimed_phone:=trim(coalesce(a.call_phone,''));normalized:=public.normalize_phone(claimed_phone);
 if claimed_phone ~ '^[+0-9 ()-]{7,25}$' and length(regexp_replace(claimed_phone,'[^0-9]','','g')) between 7 and 15 and public.normalize_phone(m.phone)<>normalized then
  if coalesce(trim(m.phone),'')='' and not exists(select 1 from public.members n where n.id<>m.id and normalized in (n.normalized_phone,public.normalize_phone(n.details->>'whatsapp_phone'))) then
   updates:=updates||jsonb_build_object('phone',claimed_phone);
  else suggested:=suggested||jsonb_build_object('phone',claimed_phone);end if;
 end if;
 if updates<>'{}'::jsonb then
  update public.members set email=coalesce(updates->>'email',m.email),phone=coalesce(updates->>'phone',m.phone) where id=m.id;
 end if;
 if suggested<>'{}'::jsonb then
  -- A pending member-authored request always takes priority over signup claims.
  if pending_id is null then
   insert into oasis_private.ops_profile_changes(user_id,member_id,data,origin) values(p_user,p_member,suggested,'signup_contact');
  else
   update oasis_private.ops_profile_changes set data=suggested||data where id=pending_id;
  end if;
 end if;
 return jsonb_build_object('filled',updates<>'{}','queued',suggested<>'{}','email_filled',updates?'email','phone_filled',updates?'phone');
end $sync$;
revoke all on function oasis_private.sync_signup_member_contact(uuid,uuid) from public,anon,authenticated;

create or replace function oasis_private.prepare_profile_review()
returns trigger language plpgsql set search_path='' as $review$
begin
 if new.state='approved' and (new.state is distinct from old.state or new.member_id is distinct from old.member_id) then new.profile_reviewed_at:=null;end if;
 return new;
end $review$;
revoke all on function oasis_private.prepare_profile_review() from public,anon,authenticated;
drop trigger if exists portal_profile_review_reset on oasis_private.portal_accounts;
create trigger portal_profile_review_reset before update of state,member_id on oasis_private.portal_accounts for each row execute function oasis_private.prepare_profile_review();

create or replace function oasis_private.reconcile_approved_signup()
returns trigger language plpgsql security definer set search_path='' as $sync$
begin
 if new.state='approved' and new.member_id is not null and (new.state is distinct from old.state or new.member_id is distinct from old.member_id) then
  perform oasis_private.sync_signup_member_contact(new.user_id,new.member_id);
 end if;
 return new;
end $sync$;
revoke all on function oasis_private.reconcile_approved_signup() from public,anon,authenticated;
drop trigger if exists portal_signup_contact_sync on oasis_private.portal_accounts;
create trigger portal_signup_contact_sync after update of state,member_id on oasis_private.portal_accounts for each row execute function oasis_private.reconcile_approved_signup();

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
   'changes',coalesce((select jsonb_agg(jsonb_build_object('id',q.id,'state',q.state,'created_at',q.created_at,'origin',q.origin) order by q.created_at desc) from oasis_private.ops_profile_changes q where q.user_id=u),'[]'),
   'registrations',coalesce((select jsonb_agg(to_jsonb(x) order by x.starts_at desc) from (select t.id,t.programme_id,t.pass_code,t.attended_at,t.attendance_method,t.payment_status,t.certificate,t.feedback,e.title,e.starts_at,e.kind from oasis_private.ops_participants t join oasis_private.ops_programmes e on t.programme_id=e.id where not e.attendance_test and (t.user_id=u or (account.state='approved' and account.member_id is not null and t.member_id=account.member_id)) order by e.starts_at desc limit 500) x),'[]'),
   'reading',coalesce((select jsonb_agg(plan_year::text||':'||day_number::text) from oasis_private.ops_reading z where z.user_id=u),'[]'),
   'saved',coalesce((select jsonb_agg(to_jsonb(x)-'user_id') from oasis_private.ops_saved x where x.user_id=u),'[]'),
   'care',coalesce((select jsonb_agg(jsonb_build_object('id',x.id,'category',x.category,'status',x.status,'preferred_date',x.preferred_date,'created_at',x.created_at) order by x.created_at desc) from oasis_private.ops_care x where x.user_id=u),'[]'),
   'units',coalesce((select jsonb_agg(jsonb_build_object('unit_slug',x.unit_slug,'status',x.status,'role_label',x.role_label,'title',c.title)) from oasis_private.ops_units x join public.content c on c.kind='ministry' and c.slug=x.unit_slug where account.state='approved' and x.member_id=account.member_id),'[]'),
   'leader_units',coalesce((select jsonb_agg(jsonb_build_object('slug',c.slug,'title',c.title)) from oasis_private.ops_unit_leaders x join public.content c on c.kind='ministry' and c.slug=x.unit_slug where x.user_id=u and account.state='approved' and account.member_id is not null),'[]'),
   'bbc',coalesce((select jsonb_agg(jsonb_build_object('title',e.title,'score',x.score,'total',jsonb_array_length(x.questions),'submitted_at',x.submitted_at) order by x.submitted_at desc) from oasis_private.ops_bbc_links l join public.exam_attempts x on x.id=l.attempt_id join public.exams e on e.id=x.exam_id where l.user_id=u and x.submitted_at is not null),'[]'));
 elsif a='confirm_profile_review' then
  if account.state is distinct from 'approved' or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null and not coalesce(is_anonymous,false)) then raise exception 'An approved, verified account is required' using errcode='42501';end if;
  update oasis_private.portal_accounts set profile_reviewed_at=now() where user_id=u and state='approved' and member_id is not distinct from account.member_id;
  return '{"ok":true}'::jsonb;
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
  -- A member may add their own updates to the signup-only review, without bypassing staff approval.
  perform pg_advisory_xact_lock(hashtextextended(u::text,723));
  select q.* into account from oasis_private.portal_accounts q where q.user_id=u and q.state='approved' and q.member_id=account.member_id for update;
  if not found then raise exception 'Verified member link required';end if;
  if exists(select 1 from oasis_private.ops_profile_changes where user_id=u and state='pending' and (origin<>'signup_contact' or member_id is distinct from account.member_id)) then raise exception 'A profile update is already awaiting review'; end if;
  select * into ch from oasis_private.ops_profile_changes where user_id=u and member_id=account.member_id and state='pending' and origin='signup_contact' order by created_at limit 1 for update;
  if found then update oasis_private.ops_profile_changes set data=ch.data||d,origin='member' where id=ch.id;
  else insert into oasis_private.ops_profile_changes(user_id,member_id,data) values(u,account.member_id,d); end if;
  update oasis_private.portal_accounts set profile_reviewed_at=now() where user_id=u;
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
    if (account.state is distinct from 'approved' or account.member_id is distinct from mid) and coalesce((p->>'confirmed')::boolean,false) is not true then raise exception 'Confirm the person belongs to the selected member record';end if;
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
  if (p?'expected_data' and p->'expected_data' is distinct from ch.data) or (ch.origin='signup_contact' and not(p?'expected_data')) then raise exception 'Profile request has changed. Refresh the review and compare the latest values.';end if;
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
end $function$;

CREATE OR REPLACE FUNCTION oasis_private.request_profile_extended(p_data jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); m public.members%rowtype; std jsonb; ext jsonb:='{}'; k text; v text; mid uuid;
begin
 if u is null or not oasis_private.mfa_ok() or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null and not coalesce(is_anonymous,false)) then raise exception 'Verified sign-in required' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended(u::text,723));
 select n.* into m from oasis_private.portal_accounts a join public.members n on n.id=a.member_id where a.user_id=u and a.state='approved' for update of a;
 if m.id is null then raise exception 'Verified member link required' using errcode='42501';end if;
 if jsonb_typeof(p_data) is distinct from 'object' or p_data='{}'::jsonb or octet_length(p_data::text)>10000 then raise exception 'Enter valid profile changes';end if;
 if exists(select 1 from oasis_private.ops_profile_changes where user_id=u and state='pending' and (origin<>'signup_contact' or member_id is distinct from m.id)) then raise exception 'A profile update is already awaiting review';end if;
 for k in select jsonb_object_keys(p_data) loop
  if k in ('wedding_date','employer_business','expected_graduation','graduation_date') then
   if jsonb_typeof(p_data->k) is distinct from 'string' then raise exception 'Invalid update field';end if;
   v:=trim(p_data->>k);
   if length(v) not between 1 and 200 then raise exception 'Invalid update field';end if;
   if k in ('wedding_date','expected_graduation','graduation_date') then
    if v !~ '^\d{4}-\d{2}-\d{2}$' then raise exception 'Choose a valid date';end if;
    if k in ('wedding_date','graduation_date') and v::date>(now() at time zone 'Africa/Lagos')::date then raise exception 'Choose a date that has already occurred';end if;
    perform v::date;
   end if;
   if k='wedding_date' and coalesce(p_data->>'marital_status',m.details->>'marital_status') is distinct from 'Married' then raise exception 'Choose Married before entering a wedding date';end if;
   ext:=ext||jsonb_build_object(k,v);
  end if;
 end loop;
 std:=p_data-'wedding_date'-'employer_business'-'expected_graduation'-'graduation_date';
 if std<>'{}'::jsonb then
  perform oasis_private.ops_dispatch('request_profile_change',jsonb_build_object('data',std));
  update oasis_private.ops_profile_changes set data=data||ext where user_id=u and member_id=m.id and state='pending';
 else
  select id into mid from oasis_private.ops_profile_changes where user_id=u and member_id=m.id and state='pending' and origin='signup_contact' order by created_at limit 1 for update;
  if mid is not null then update oasis_private.ops_profile_changes set data=data||ext,origin='member' where id=mid;
  else insert into oasis_private.ops_profile_changes(user_id,member_id,data) values(u,m.id,ext);end if;
 end if;
 update oasis_private.portal_accounts set profile_reviewed_at=now() where user_id=u;
 return '{"ok":true}'::jsonb;
end $function$;

CREATE OR REPLACE FUNCTION oasis_private.connect_change_notice()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid; title text; k text;
begin
 if TG_TABLE_NAME='portal_accounts' then
  if new.state in ('approved','declined') and (new.state is distinct from old.state or (new.state='approved' and new.member_id is not null and new.member_id is distinct from old.member_id)) then
   perform oasis_private.connect_notice('account:'||new.user_id||':'||new.state||':'||txid_current(),new.user_id,null,'account',
    case when new.state='approved' then 'Your My Oasis account is approved' else 'Your My Oasis account was reviewed' end,
    case when new.state='approved' and new.member_id is not null then 'Your My Oasis account has been approved and linked to your church membership record. Please sign in, open My Profile and review or update your details, including your contact information. Any changes will be reviewed by the membership team.' when new.state='approved' then 'Your My Oasis account has been approved. Please sign in and review your account information under My Profile. Visitors and external participants do not need to register as church members.' else 'Your account request was reviewed. Sign in to My Oasis or contact our membership team for assistance.' end);
  end if;
 elsif TG_TABLE_NAME='ops_profile_changes' then
  if new.state in ('approved','declined') and old.state='pending' then
   perform oasis_private.connect_notice('profile:'||new.id,new.user_id,null,'profile','Your profile update was reviewed',
    case when new.state='approved' then 'The church has approved selected changes to your profile. Sign in to My Oasis to view the updated information.' else 'The church has reviewed your requested update. It was not applied. Sign in or contact the membership team.' end);
  end if;
 elsif TG_TABLE_NAME='submissions' then
  if old.status='new' and new.status in ('reviewed','merged') and new.category='visitor' and new.data->>'follow_up'='Yes' and coalesce(new.data->>'email','') ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then
   -- A single welcome per submitted email within a month; no prayer or private details in email.
   if not exists(select 1 from oasis_private.connect_notices n join public.submissions s on s.id=n.visitor_id
      where n.kind='welcome' and lower(s.data->>'email')=lower(new.data->>'email') and n.created_at>now()-interval '30 days') then
    perform oasis_private.connect_notice('welcome:'||new.id,null,new.id,'welcome','Welcome to Oasis of Wisdom Bible Church','Thank you for worshipping with us. We are delighted to welcome you to the Oasis family. Visit our official website to learn about our programmes and services.');
   end if;
  end if;
 elsif TG_TABLE_NAME='ops_participants' then
  if new.user_id is not null then
   perform oasis_private.connect_notice('registration:'||new.id,new.user_id,null,'registration','Programme registration received','Your registration has been recorded. Sign in to My Oasis to view the programme details and your personal pass.');
  end if;
 elsif TG_TABLE_NAME='ops_bbc_links' then
  perform oasis_private.connect_notice('bbc-result:'||new.attempt_id,new.user_id,null,'bbc','Your BBC result is linked','Your linked Bible Challenge result is available in My Oasis. Sign in to view it.');
 end if;
 return new;
end $function$;

CREATE OR REPLACE FUNCTION oasis_private.profile_context()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); m public.members%rowtype;
begin
 if u is null or not oasis_private.mfa_ok() or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null and not coalesce(is_anonymous,false)) then raise exception 'Verified sign-in required' using errcode='42501';end if;
 select n.* into m from oasis_private.portal_accounts a join public.members n on n.id=a.member_id where a.user_id=u and a.state='approved';
 if m.id is null then return jsonb_build_object('has_family',false,'extras','{}'::jsonb);end if;
 return jsonb_build_object('has_family',coalesce(m.details#>>'{family_link,id}','')<>'','extras',jsonb_build_object('member_group',m.details->>'member_group','wedding_date',m.details->>'wedding_date','employer_business',m.details->>'employer_business','expected_graduation',m.details->>'expected_graduation','graduation_date',m.details->>'graduation_date'));
end $function$;

drop trigger if exists connect_account_notice on oasis_private.portal_accounts;
create trigger connect_account_notice after update of state,member_id on oasis_private.portal_accounts for each row execute function oasis_private.connect_change_notice();

-- Repair previously approved linked records, without issuing mass approval notices.
-- Non-empty contact differences enter the same staff-review queue; no member is recreated.
do $repair$
declare a record;
begin
 for a in select user_id,member_id from oasis_private.portal_accounts where state='approved' and member_id is not null order by member_id loop
  perform oasis_private.sync_signup_member_contact(a.user_id,a.member_id);
 end loop;
end $repair$;
