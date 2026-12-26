-- Membership staff are read-only reviewers and visitor follow-up officers.
-- Selected role changes only; other roles, existing records, staff assignments and encryption remain intact.
alter table oasis_private.portal_accounts add column if not exists department_choices text not null default '' check(length(department_choices)<=500);
create or replace function oasis_private.valid_department_claims(v text) returns boolean
language sql stable security definer set search_path='' as $$
 select coalesce(length(v)<=500 and (v='' or (
  not exists(select 1 from unnest(string_to_array(v,'; ')) t where not exists(select 1 from public.content c where c.kind='ministry' and c.published and c.title=t))
  and cardinality(string_to_array(v,'; '))=(select count(distinct t) from unnest(string_to_array(v,'; ')) t)
 )),false)
$$;
revoke all on function oasis_private.valid_department_claims(text) from public,anon,authenticated;
-- The caller must already be authorised to approve this member's record.
-- Existing active/inactive unit records and leadership roles must never be overwritten.
create or replace function oasis_private.apply_department_claims(mid uuid,v text) returns void
language sql security definer set search_path='' as $$
 insert into oasis_private.ops_units(unit_slug,member_id,role_label,status)
 select c.slug,mid,'Member','active' from public.content c
 where c.kind='ministry' and c.published and c.title=any(string_to_array(v,'; '))
 on conflict(unit_slug,member_id) do nothing
$$;
revoke all on function oasis_private.apply_department_claims(uuid,text) from public,anon,authenticated;

CREATE OR REPLACE FUNCTION oasis_private.can_manage(p text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select coalesce(oasis_private.my_role() = 'owner' or oasis_private.my_role() = any(
    case p when 'content' then array['editor'] when 'membership' then array[]::text[] when 'visitor' then array[]::text[]
    when 'prayer' then array['prayer'] when 'event' then array['events'] when 'feedback' then array[]::text[]
    when 'testimony' then array['prayer'] when 'bbc' then array['bbc'] else array[]::text[] end
  ),false)
$function$;


create policy "Membership follow-up read only responses" on public.submissions for select to authenticated using ((select oasis_private.my_role())='membership' and category in ('membership','visitor','feedback'));
create policy "Membership follow-up read only definitions" on public.forms for select to authenticated using ((select oasis_private.my_role())='membership' and category in ('membership','visitor','feedback'));

CREATE OR REPLACE FUNCTION oasis_private.staff_mfa_required(staff_role text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select coalesce(staff_role in ('owner','editor'),true)
 or exists(select 1 from oasis_private.connect_settings where require_staff_mfa)
$function$;


CREATE OR REPLACE FUNCTION oasis_private.manual_message(action text, p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); r text:=oasis_private.my_role(); ids uuid[]; batch uuid; notify boolean; mail boolean; preview boolean; enabled boolean; title text; msg text; n integer; result jsonb; rec record; scheduled timestamptz;
begin
 if u is null or r is distinct from 'owner' or not oasis_private.mfa_ok() then raise exception 'Membership communications access required' using errcode='42501';end if;
 if p is null or jsonb_typeof(p)<>'object' or length(p::text)>18000 then raise exception 'Invalid request';end if;
 select email_enabled into enabled from oasis_private.connect_settings;
 if action='recipients' then
  return jsonb_build_object('email_enabled',enabled,'recipients',coalesce((select jsonb_agg(to_jsonb(x) order by x.name) from (
   select m.id member_id,a.user_id,m.full_name name,coalesce(a.display_name,'') account_name,coalesce(oasis_private.manual_recipient_ok(a.user_id,m.id),false) eligible,coalesce(a.contact_opt_in,false) consent,coalesce(a.state,'no_account') state,exists(select 1 from oasis_private.connect_push_devices d where d.user_id=a.user_id and d.enabled) device,case when a.user_id is not null then au.email else null end email
   from public.members m left join oasis_private.portal_accounts a on a.member_id=m.id left join auth.users au on au.id=a.user_id
   union all select null,a.user_id,a.display_name,a.display_name,oasis_private.manual_recipient_ok(a.user_id,null),a.contact_opt_in,a.state,exists(select 1 from oasis_private.connect_push_devices d where d.user_id=a.user_id and d.enabled),au.email from oasis_private.portal_accounts a join auth.users au on au.id=a.user_id where a.member_id is null and a.state='approved'
  ) x),'[]'::jsonb));
 elsif action='history' then
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select manual_batch batch,min(n.title) title,min(n.created_at) created_at,min(n.due_at) due_at,bool_and(n.manual_cancelled_at is not null) cancelled,count(*) recipients,count(*) filter(where inbox_enabled) inbox_count,count(*) filter(where email_state='sent') email_sent,count(*) filter(where email_state in ('queued','sending')) email_queued,count(*) filter(where email_state in ('failed','skipped')) email_failed,count(*) filter(where email_state<>'not_requested') email_requested,count(*) filter(where exists(select 1 from oasis_private.connect_push_queue q where q.notice_id=n.id and q.state='sent')) push_sent,count(*) filter(where exists(select 1 from oasis_private.connect_push_queue q where q.notice_id=n.id and q.state in ('queued','sending'))) push_queued,count(*) filter(where exists(select 1 from oasis_private.connect_push_queue q where q.notice_id=n.id and q.state in ('skipped','failed')) and not exists(select 1 from oasis_private.connect_push_queue q where q.notice_id=n.id and q.state='sent')) push_failed from oasis_private.connect_notices n where kind='manual' and (r='owner' or manual_sender=u) group by manual_batch order by min(n.created_at) desc limit 50) x),'[]'::jsonb);
 elsif action='cancel' then
  batch:=(p->>'batch')::uuid;
  update oasis_private.connect_notices set manual_cancelled_at=now(),inbox_enabled=false,push_enabled=false,email_state=case when email_state='queued' then 'skipped' else email_state end
  where kind='manual' and manual_batch=batch and (r='owner' or manual_sender=u) and due_at>now() and manual_cancelled_at is null;
  if not found then raise exception 'No future scheduled message to cancel';end if;
  return '{"ok":true}';
 elsif action='details' then
  batch:=(p->>'batch')::uuid;
  return coalesce((select jsonb_agg(jsonb_build_object('name',coalesce(a.display_name,'Account removed'),'email_state',n.email_state,'inbox',n.inbox_enabled and n.due_at<=now(), 'scheduled',n.due_at>now() and n.manual_cancelled_at is null,'cancelled',n.manual_cancelled_at is not null,'read',n.read_at is not null,'push_states',coalesce((select jsonb_agg(q.state) from oasis_private.connect_push_queue q where q.notice_id=n.id),'[]')) order by a.display_name) from oasis_private.connect_notices n left join oasis_private.portal_accounts a on a.user_id=n.user_id where n.kind='manual' and n.manual_batch=batch and (r='owner' or n.manual_sender=u)),'[]');
 end if;
 if action not in ('preview','send') then raise exception 'Unknown communication action';end if;
 if jsonb_typeof(p->'recipients') is distinct from 'array' or jsonb_array_length(p->'recipients') not between 1 and 200 then raise exception 'Select 1–200 recipients';end if;
 select array_agg(distinct v::uuid) into ids from jsonb_array_elements_text(p->'recipients') v;
 notify:=coalesce((p->>'notify')::boolean,false);mail:=coalesce((p->>'email')::boolean,false);preview:=coalesce((p->>'preview_on_phone')::boolean,false);
 if not notify and not mail then raise exception 'Select at least one delivery method';end if;
 if mail and not enabled then raise exception 'Automatic email is disabled. Enable the existing email service first.';end if;
 select count(*) into n from oasis_private.portal_accounts a where a.user_id=any(ids) and oasis_private.manual_recipient_ok(a.user_id,a.member_id);
 select jsonb_build_object('selected',cardinality(ids),'eligible',n,'skipped',cardinality(ids)-n,'inbox',case when notify then n else 0 end,'push',case when notify then (select count(*) from oasis_private.portal_accounts a where a.user_id=any(ids) and oasis_private.manual_recipient_ok(a.user_id,a.member_id) and exists(select 1 from oasis_private.connect_push_devices d where d.user_id=a.user_id and d.enabled)) else 0 end,'email',case when mail then n else 0 end) into result;
 scheduled:=coalesce(nullif(p->>'schedule_at','')::timestamptz,now());
 if nullif(p->>'schedule_at','') is not null and (scheduled<=now() or scheduled>now()+interval '90 days') then raise exception 'Schedule a future time within 90 days';end if;
 result:=result||jsonb_build_object('due_at',scheduled,'scheduled',scheduled>now());
 if action='preview' then return result;end if;
 title:=trim(coalesce(p->>'title',''));msg:=trim(coalesce(p->>'body',''));batch:=(p->>'batch')::uuid;
 if batch is null or length(title) not between 1 and 160 or length(msg) not between 1 and 1400 then raise exception 'Enter a title and message (maximum 160 and 1400 characters)';end if;
 perform pg_advisory_xact_lock(hashtextextended(u::text,0));
 if exists(select 1 from oasis_private.connect_notices where manual_batch=batch) then
  if exists(select 1 from oasis_private.connect_notices where manual_batch=batch and manual_sender is distinct from u) then raise exception 'Message reference unavailable';end if;
  return jsonb_build_object('batch',batch,'already_created',true);
 end if;
 if n=0 then raise exception 'No selected recipients are eligible';end if;
 if (select count(distinct manual_batch) from oasis_private.connect_notices where manual_sender=u and created_at>now()-interval '1 hour')>=10 then raise exception 'Hourly message limit reached';end if;
 -- Only selected verified, approved, consented accounts. Never send to an arbitrary email address.
 insert into oasis_private.connect_notices(key,user_id,kind,title,body,email_state,inbox_enabled,push_enabled,manual_batch,manual_sender,manual_member_id,manual_preview,due_at)
 select 'manual:'||batch||':'||a.user_id,a.user_id,'manual',title,msg,case when mail then 'queued' else 'not_requested' end,notify,notify,batch,u,a.member_id,notify and preview,scheduled
 from oasis_private.portal_accounts a where a.user_id=any(ids) and oasis_private.manual_recipient_ok(a.user_id,a.member_id);
 return result||jsonb_build_object('batch',batch);
end $function$;


CREATE OR REPLACE FUNCTION oasis_private.connect_unit_access(dep text, write_access boolean DEFAULT false)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select coalesce(oasis_private.my_role()='owner',false) or exists(
  select 1 from oasis_private.portal_accounts a where a.user_id=auth.uid() and a.state='approved' and a.member_id is not null and
   (exists(select 1 from oasis_private.ops_unit_leaders l where l.user_id=a.user_id and l.unit_slug=dep)
    or (not write_access and exists(select 1 from oasis_private.ops_units u where u.member_id=a.member_id and u.unit_slug=dep and u.status='active')))
 )
$function$;


CREATE OR REPLACE FUNCTION oasis_private.connect_dispatch(a text, p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); r text; dep text; eid uuid; mid uuid; rec oasis_private.connect_unit_events%rowtype; n integer; stamp timestamptz; allow_write boolean; account oasis_private.portal_accounts%rowtype;
begin
 if u is null or not oasis_private.mfa_ok() or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null) then raise exception 'Verified sign-in required' using errcode='42501';end if;
 r:=oasis_private.my_role(); select * into account from oasis_private.portal_accounts where user_id=u;
 if a='inbox' then
  return jsonb_build_object('items',coalesce((select jsonb_agg(to_jsonb(z) order by z.created_at desc) from (select id,kind,title,body,greatest(created_at,due_at) created_at,read_at from oasis_private.connect_notices where user_id=u and inbox_enabled and due_at<=now() and (kind<>'manual' or due_at<=created_at or oasis_private.manual_recipient_ok(user_id,manual_member_id)) order by created_at desc limit 100) z),'[]'),
   'unread',(select count(*) from oasis_private.connect_notices where user_id=u and inbox_enabled and due_at<=now() and (kind<>'manual' or due_at<=created_at or oasis_private.manual_recipient_ok(user_id,manual_member_id)) and read_at is null),
   'preferences',coalesce((select to_jsonb(q)-'user_id' from oasis_private.connect_preferences q where q.user_id=u),'{"programmes":false,"birthdays":false,"bbc":false}'::jsonb));
 elsif a='mark_read' then
  update oasis_private.connect_notices set read_at=coalesce(read_at,now()) where user_id=u and inbox_enabled and due_at<=now() and (kind<>'manual' or due_at<=created_at or oasis_private.manual_recipient_ok(user_id,manual_member_id)) and (p->>'id' is null or id=(p->>'id')::uuid);return '{"ok":true}';
 elsif a='preferences' then
  if account.user_id is null then raise exception 'Request an account first';end if;
  insert into oasis_private.connect_preferences(user_id,programmes,birthdays,bbc) values(u,coalesce((p->>'programmes')::boolean,false),coalesce((p->>'birthdays')::boolean,false),coalesce((p->>'bbc')::boolean,false)) on conflict(user_id) do update set programmes=excluded.programmes,birthdays=excluded.birthdays,bbc=excluded.bbc;
  return '{"ok":true}';
 elsif a='report' then return oasis_private.connect_report((p->>'from')::date,(p->>'to')::date);
 elsif a='unit_dashboard' then
  dep:=p->>'unit';if not oasis_private.connect_unit_access(dep,false) then raise exception 'Department access denied' using errcode='42501';end if;
  allow_write:=oasis_private.connect_unit_access(dep,true);
  return jsonb_build_object('can_manage',allow_write,
    'events',coalesce((select jsonb_agg(to_jsonb(z) order by z.starts_at desc) from (select e.id,e.title,e.starts_at,e.details,e.complete,
     case when allow_write then (select count(*) from oasis_private.connect_unit_attendance t where t.event_id=e.id) else null end as attended,
     case when allow_write then coalesce((select jsonb_agg(t.member_id) from oasis_private.connect_unit_attendance t where t.event_id=e.id),'[]') else '[]'::jsonb end as checked
     from oasis_private.connect_unit_events e where e.unit_slug=dep order by e.starts_at desc limit 100) z),'[]'),
    'announcements',coalesce((select jsonb_agg(to_jsonb(z) order by z.created_at desc) from (select id,title,body,created_at from oasis_private.connect_unit_announcements where unit_slug=dep order by created_at desc limit 100) z),'[]'));
 elsif a in ('unit_event','unit_announce','unit_checkin','unit_complete') then
  dep:=p->>'unit';if not oasis_private.connect_unit_access(dep,true) then raise exception 'Department management access denied' using errcode='42501';end if;
  if not exists(select 1 from public.content where kind='ministry' and slug=dep and published) then raise exception 'Department not found';end if;
  if a='unit_event' then
   stamp:=(p->>'starts_at')::timestamptz;if stamp is null or stamp<now()-interval '1 year' or stamp>now()+interval '2 years' then raise exception 'Invalid meeting time';end if;
   insert into oasis_private.connect_unit_events(unit_slug,title,starts_at,details,created_by) values(dep,trim(p->>'title'),stamp,coalesce(p->>'details',''),u);
  elsif a='unit_announce' then
   insert into oasis_private.connect_unit_announcements(unit_slug,title,body,created_by) values(dep,trim(p->>'title'),trim(p->>'body'),u) returning id into eid;
   -- Private department announcements appear in-app, never in emailed or public content.
   perform oasis_private.connect_notice('unit:'||eid||':'||x.user_id,x.user_id,null,'unit','Department announcement','A new announcement is available in My Oasis → My departments.',false)
    from oasis_private.portal_accounts x join oasis_private.ops_units z on z.member_id=x.member_id where x.state='approved' and z.unit_slug=dep and z.status='active';
  else
   eid:=(p->>'id')::uuid;select * into rec from oasis_private.connect_unit_events where id=eid and unit_slug=dep for update;
   if not found then raise exception 'Meeting not found';end if;
   if rec.complete then raise exception 'Attendance is closed for this meeting';end if;
   if a='unit_complete' then update oasis_private.connect_unit_events set complete=true where id=eid;
   else
    mid:=(p->>'member_id')::uuid;
    if not exists(select 1 from oasis_private.ops_units where unit_slug=dep and member_id=mid and status='active') then raise exception 'Select an active department member';end if;
    if coalesce((p->>'present')::boolean,true) then insert into oasis_private.connect_unit_attendance(event_id,member_id) values(eid,mid) on conflict do nothing;
    else delete from oasis_private.connect_unit_attendance where event_id=eid and member_id=mid;end if;
   end if;
  end if;return '{"ok":true}';
 elsif a='security_status' then
  if r is null then raise exception 'Staff access required' using errcode='42501';end if;
  return jsonb_build_object('staff',(select count(*) from public.admin_roles),
    'enrolled',(select count(distinct a.user_id) from public.admin_roles a join auth.mfa_factors f on f.user_id=a.user_id and f.status='verified'),
    'current_enrolled',exists(select 1 from auth.mfa_factors where user_id=u and status='verified'),
    'require_mfa',(select require_staff_mfa from oasis_private.connect_settings),
    'last_export',case when r='owner' then (select backup_exported_at from oasis_private.connect_settings) else null end,
    'last_verified',case when r='owner' then (select backup_verified_at from oasis_private.connect_settings) else null end);
 elsif a='enforce_mfa' then
  if r is distinct from 'owner' or coalesce(auth.jwt()->>'aal','')<>'aal2' then raise exception 'Owner authenticator verification required';end if;
  if coalesce((p->>'enabled')::boolean,false) and exists(select 1 from public.admin_roles a where not exists(select 1 from auth.mfa_factors f where f.user_id=a.user_id and f.status='verified')) then raise exception 'Every existing staff account must enrol before enforcing MFA';end if;
  update oasis_private.connect_settings set require_staff_mfa=coalesce((p->>'enabled')::boolean,false);return '{"ok":true}';
 elsif a='backup_export' then
  if r is distinct from 'owner' then raise exception 'Owner access required' using errcode='42501';end if;
  return oasis_private.ops_dispatch('backup','{}')||jsonb_build_object('connect_unit_events',(select coalesce(jsonb_agg(to_jsonb(q)),'[]') from oasis_private.connect_unit_events q),'connect_unit_attendance',(select coalesce(jsonb_agg(to_jsonb(q)),'[]') from oasis_private.connect_unit_attendance q),'connect_unit_announcements',(select coalesce(jsonb_agg(to_jsonb(q)),'[]') from oasis_private.connect_unit_announcements q),'connect_preferences',(select coalesce(jsonb_agg(to_jsonb(q)),'[]') from oasis_private.connect_preferences q),'connect_notices',(select coalesce(jsonb_agg(to_jsonb(q)),'[]') from oasis_private.connect_notices q where kind<>'test'),'member_snapshots',(select coalesce(jsonb_agg(to_jsonb(q)),'[]') from oasis_private.connect_member_snapshots q));
 elsif a='backup_record' then
  if r is distinct from 'owner' then raise exception 'Owner access required' using errcode='42501';end if;
  if p->>'kind'='export' then update oasis_private.connect_settings set backup_exported_at=now();
  elsif p->>'kind'='verify' then update oasis_private.connect_settings set backup_verified_at=now();
  else raise exception 'Unknown backup action';end if;return '{"ok":true}';
 elsif a='email_status' then
  if r is distinct from 'owner' then raise exception 'Membership staff only' using errcode='42501';end if;
  return jsonb_build_object('enabled',(select email_enabled from oasis_private.connect_settings),
   'counts',(select coalesce(jsonb_object_agg(email_state,total),'{}') from (select email_state,count(*) total from oasis_private.connect_notices group by email_state) q),
   'today',(select count(*) from oasis_private.connect_attempts where attempted_at>=date_trunc('day',now())),
   'month',(select count(*) from oasis_private.connect_attempts where attempted_at>=date_trunc('month',now())),
   'recent',coalesce((select jsonb_agg(to_jsonb(q) order by q.created_at desc) from (select kind,title,email_state,created_at,sent_at from oasis_private.connect_notices order by created_at desc limit 60) q),'[]'));
 elsif a='email_enable' then
  if r is distinct from 'owner' or coalesce(auth.jwt()->>'aal','')<>'aal2' then raise exception 'Owner authenticator verification required';end if;
  update oasis_private.connect_settings set email_enabled=coalesce((p->>'enabled')::boolean,false);return '{"ok":true}';
 elsif a='email_test' then
  if r is distinct from 'owner' or coalesce(auth.jwt()->>'aal','')<>'aal2' then raise exception 'Owner authenticator verification required';end if;
  if exists(select 1 from oasis_private.connect_notices where key like 'test:%' and kind='test' and user_id=u and created_at>now()-interval '5 minutes') then raise exception 'Please wait five minutes between test messages';end if;
  perform oasis_private.connect_notice('test:'||gen_random_uuid(),u,null,'test','My Oasis email delivery test','This test confirms delivery from the church notification system. No membership information is included.');
  return '{"ok":true}';
 end if;
 raise exception 'Action not authorised' using errcode='42501';
end $function$;


CREATE OR REPLACE FUNCTION oasis_private.ops_dispatch(a text, p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); r text; account oasis_private.portal_accounts%rowtype; m public.members%rowtype;
 prog oasis_private.ops_programmes%rowtype; part oasis_private.ops_participants%rowtype;
 ch oasis_private.ops_profile_changes%rowtype; rec oasis_private.ops_recovery%rowtype;
 target_id uuid; mid uuid; dep text; d jsonb; result jsonb; v text; key text;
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
  insert into oasis_private.portal_accounts(user_id,display_name,call_phone,contact_opt_in,department_choices)
   values(u,v,coalesce(p->>'phone',''),coalesce((p->>'contact_opt_in')::boolean,false),coalesce(p->>'department_choices',account.department_choices,''))
   on conflict(user_id) do update set display_name=excluded.display_name,call_phone=excluded.call_phone,contact_opt_in=excluded.contact_opt_in,department_choices=excluded.department_choices,state='pending';
  return '{"ok":true}'::jsonb;
 elsif a='portal_programmes' then
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.starts_at) from (select id,title,kind,starts_at,description,registration_open,checkin_open,fee_copy from oasis_private.ops_programmes where published and not archived and starts_at>=now()-interval '1 day' order by starts_at limit 250) x),'[]');
 elsif a='portal_home' then
  if account.user_id is null then raise exception 'Request your account first'; end if;
  -- Pending applicants can see their own participation/reading only, not the member register.
  if account.state='approved' and account.member_id is not null then select * into m from public.members where public.members.id=account.member_id; end if;
  return jsonb_build_object('profile',case when m.id is null then null else jsonb_build_object('full_name',m.full_name,'phone',m.phone,'email',m.email,'whatsapp_phone',m.details->>'whatsapp_phone','birthday_month_day',m.details->>'birthday_month_day','occupation',m.details->>'occupation','school',m.details->>'school','student_status',m.details->>'student_status') end,
   'changes',coalesce((select jsonb_agg(jsonb_build_object('id',q.id,'state',q.state,'created_at',q.created_at) order by q.created_at desc) from oasis_private.ops_profile_changes q where q.user_id=u),'[]'),
   'registrations',coalesce((select jsonb_agg(to_jsonb(x) order by x.starts_at desc) from (select t.id,t.programme_id,t.pass_code,t.attended_at,t.attendance_method,t.payment_status,t.certificate,t.feedback,e.title,e.starts_at,e.kind from oasis_private.ops_participants t join oasis_private.ops_programmes e on t.programme_id=e.id where t.user_id=u or (account.state='approved' and account.member_id is not null and t.member_id=account.member_id) order by e.starts_at desc limit 500) x),'[]'),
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
   if key not in ('phone','email','whatsapp_phone','birthday_month_day','occupation','school','student_status') or jsonb_typeof(d->key)<>'string' or length(d->>key)>200 then raise exception 'Invalid update field'; end if;
   v:=trim(d->>key);
   if v='' then raise exception 'Only send non-empty changes'; end if;
   if key in ('phone','whatsapp_phone') and v !~ '^[+0-9 ()-]{7,25}$' then raise exception 'Invalid phone'; end if;
   if key='email' and v !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then raise exception 'Invalid email'; end if;
   if key='birthday_month_day' and not oasis_private.valid_birthday(v) then raise exception 'Choose a valid day and month'; end if;
  end loop;
  if exists(select 1 from oasis_private.ops_profile_changes where user_id=u and state='pending') then raise exception 'A profile update is already awaiting review'; end if;
  insert into oasis_private.ops_profile_changes(user_id,member_id,data) values(u,account.member_id,d);
  return '{"ok":true}';
 elsif a in ('register','self_checkin') then
  if account.user_id is null or account.state='declined' then raise exception 'Request your portal account first'; end if;
  if a='register' then select * into prog from oasis_private.ops_programmes where ops_programmes.id=(p->>'programme_id')::uuid and published and not archived and registration_open and starts_at>=now()-interval '1 day';
  else select * into prog from oasis_private.ops_programmes where checkin_code=(p->>'code')::uuid and published and not archived and checkin_open and not attendance_complete and starts_at between now()-interval '24 hours' and now()+interval '4 hours'; end if;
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
   'programmes',case when events then coalesce((select jsonb_agg(to_jsonb(x) order by x.starts_at desc) from (select e.*, (select count(*) from oasis_private.ops_participants t where t.programme_id=e.id) registered,(select count(*) from oasis_private.ops_participants t where t.programme_id=e.id and attended_at is not null) attended from oasis_private.ops_programmes e order by e.starts_at desc limit 250) x),'[]') else '[]'::jsonb end,
   'accounts',case when membership then coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select q.*,au.email from oasis_private.portal_accounts q join auth.users au on au.id=q.user_id order by q.created_at desc limit 500) x),'[]') else '[]'::jsonb end,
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
  if p->>'state' not in ('approved','declined','pending') then raise exception 'Invalid account status'; end if;
  if mid is not null and not exists(select 1 from public.members n where n.id=mid) then raise exception 'Member record not found';end if;
  delete from oasis_private.ops_unit_leaders z where z.user_id=target_id and exists(select 1 from oasis_private.portal_accounts q where q.user_id=target_id and (p->>'state'<>'approved' or q.member_id is distinct from mid));
  update oasis_private.portal_accounts set state=p->>'state',member_id=case when p->>'state'='approved' then mid else null end where user_id=target_id;
  if not found then raise exception 'Account request not found';end if;
  if p->>'state'='approved' and mid is not null then
   perform oasis_private.apply_department_claims(mid,(select q.department_choices from oasis_private.portal_accounts q where q.user_id=target_id));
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
   update oasis_private.ops_programmes e set title=trim(p->>'title'),kind=p->>'kind',starts_at=(p->>'starts_at')::timestamptz,description=coalesce(p->>'description',''),published=coalesce((p->>'published')::boolean,false),registration_open=coalesce((p->>'registration_open')::boolean,false),fee_copy=coalesce(p->>'fee_copy','') where e.id=target_id;
  end if;
  return jsonb_build_object('id',target_id);
 elsif a='programme_state' and events then
  update oasis_private.ops_programmes e set
   checkin_open=case when p->>'operation'='open' then true when p->>'operation' in ('close','complete','archive') then false else e.checkin_open end,
   attendance_complete=case when p->>'operation'='complete' then true when p->>'operation'='open' then false else e.attendance_complete end,
   archived=case when p->>'operation'='archive' then true when p->>'operation'='restore' then false else e.archived end
  where e.id=(p->>'id')::uuid and p->>'operation' in ('open','close','complete','archive','restore');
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


CREATE OR REPLACE FUNCTION oasis_private.review_member_submission(p_submission uuid, p_member uuid, p_fields text[], p_expected_updated_at timestamp with time zone, p_allow_same_name boolean DEFAULT false)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare s public.submissions%rowtype; m public.members%rowtype; nid uuid; clean jsonb; existing_data jsonb; updates jsonb; result_data jsonb; actual_fields text[]; existing_match boolean; repeat_match boolean;
begin
 if auth.uid() is null or not oasis_private.can_manage('membership') then raise exception 'Not authorised'; end if;
 select * into s from public.submissions where id=p_submission and category in ('membership','visitor') for update;
 if not found or s.status not in ('new','reviewed') or s.member_id is not null then raise exception 'Response is not pending; refresh the dashboard.'; end if;
 if s.category='visitor' then
  if p_member is null then raise exception 'A visitor response may only update an existing member. It cannot create a new member.'; end if;
  if exists(select 1 from unnest(p_fields) f where not f=any(array['full_name','phone','whatsapp_phone','alternate_phone','email','birthday_month_day','preferred_title','other_title','gender','marital_status','work_study_status','area','interested_unit'])) then raise exception 'Visitor-only answers stay in the original visitor response.'; end if;
 end if;
 if p_fields is null or cardinality(p_fields)>35 then raise exception 'Invalid field selection'; end if;
 if exists(select 1 from unnest(p_fields) f where not oasis_private.member_has_value(s.data->f)) then raise exception 'Only non-blank submitted values may be selected'; end if;
 select coalesce(jsonb_object_agg(k,v),'{}') into clean from jsonb_each(s.data) x(k,v) where oasis_private.member_has_value(v) and k=any(p_fields);
 -- Serialize review and normal member writes to prevent two pending forms creating the same profile.
 lock table public.members in share row exclusive mode;
 repeat_match:=s.duplicate_submission or exists(select 1 from oasis_private.member_candidates(s.data));
 perform set_config('oasis.review_submission',s.id::text,true);
 if p_member is null then
  if not oasis_private.member_has_value(clean->'full_name') then raise exception 'Select the submitted full name to create a member'; end if;
  if not (oasis_private.member_has_value(clean->'phone') or oasis_private.member_has_value(clean->'email') or oasis_private.member_has_value(clean->'whatsapp_phone')) then raise exception 'A call number, WhatsApp number or email must be selected to create a member'; end if;
  if exists(select 1 from oasis_private.member_candidates(s.data) where contact_match) then raise exception 'A contact already matches a member. Review the existing record instead.'; end if;
  if exists(select 1 from oasis_private.member_candidates(s.data) where name_match) and p_allow_same_name is distinct from true then raise exception 'A similar name exists; verify this is a different person first.'; end if;
  if exists(select 1 from oasis_private.member_candidates(clean) where contact_match) then raise exception 'Selected contact already belongs to another record'; end if;
  insert into public.members(full_name,phone,email,details) values(trim(clean->>'full_name'),trim(coalesce(clean->>'phone','')),trim(coalesce(clean->>'email','')),clean-'full_name'-'phone'-'email') returning id into nid;
  select coalesce(array_agg(k order by k),'{}') into actual_fields from jsonb_object_keys(clean) k;
 else
  select * into m from public.members where id=p_member for update;
  if not found then raise exception 'Member no longer exists'; end if;
  if p_expected_updated_at is distinct from m.updated_at then raise exception 'Member record changed. Refresh and review the updated values before approving.'; end if;
  existing_data:=oasis_private.member_profile(m);
  select coalesce(jsonb_object_agg(k,v),'{}') into updates from jsonb_each(clean) x(k,v)
   where not oasis_private.member_same_value(k,existing_data->k,v);
  result_data:=existing_data||updates;
  -- Reject an actual reassignment of a contact that is already in another person's record.
  if (updates ? 'phone' or updates ? 'email' or updates ? 'alternate_phone' or updates ? 'whatsapp_phone') and exists(
   select 1 from oasis_private.member_candidates(updates) c where c.contact_match and c.member_id<>p_member
  ) then raise exception 'A selected contact belongs to another member. Resolve that conflict first.'; end if;
  if updates<>'{}' then
   update public.members set full_name=trim(result_data->>'full_name'),phone=trim(coalesce(result_data->>'phone','')),
     email=trim(coalesce(result_data->>'email','')),details=result_data-'full_name'-'phone'-'email' where id=p_member;
  end if;
  nid:=p_member;
  select coalesce(array_agg(k order by k),'{}') into actual_fields from jsonb_object_keys(updates) k;
 end if;
 if s.form_slug in ('member-update','youth-update') and clean?'unit' then
  perform oasis_private.apply_department_claims(nid,clean->>'unit');
 end if;
 perform set_config('oasis.review_submission','',true);
 update public.submissions set status='merged',member_id=nid,duplicate_submission=repeat_match or p_member is not null,
   match_type=case when p_member is not null then 'repeat' else 'new' end,reviewed_at=now(),approved_fields=actual_fields where id=s.id;
 return nid;
end $function$;


CREATE OR REPLACE FUNCTION public.validate_form()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare field jsonb; seen text[]:='{}';
begin
 for field in select value from jsonb_array_elements(new.fields) loop
  if coalesce(field->>'key','') !~ '^[a-z][a-z0-9_]{0,49}$' or field->>'key'=any(seen)
     or coalesce(length(field->>'label'),0) not between 1 and 140
     or coalesce(field->>'type','') not in ('text','tel','email','textarea','select','multiselect','date','number','checkbox','birthday') then raise exception 'Invalid or duplicate form field'; end if;
  if field->>'type' in ('select','multiselect') then
   if jsonb_typeof(field->'options') is distinct from 'array' then raise exception 'Select fields need an options array'; end if;
   if jsonb_array_length(field->'options') not between 1 and 60 then raise exception 'Select fields need options'; end if;
   if field->>'type'='multiselect' and (exists(select 1 from jsonb_array_elements(field->'options') o where jsonb_typeof(o)<>'string' or trim(o#>>'{}')='' or strpos(o#>>'{}','; ')>0) or jsonb_array_length(field->'options')<>(select count(distinct o) from jsonb_array_elements_text(field->'options') o)) then raise exception 'Multiple-choice options must be unique and contain no semicolon-space separators';end if;
  end if;
  seen:=array_append(seen,field->>'key');
 end loop;
 if tg_op='UPDATE' then
  if new.slug<>old.slug or new.category<>old.category then raise exception 'Form slug and category cannot be changed'; end if;
  if new.fields is distinct from old.fields or new.title<>old.title or new.description<>old.description then new.version:=old.version+1; else new.version:=old.version; end if;
 end if;
 new.updated_at:=now(); return new;
end $function$;


CREATE OR REPLACE FUNCTION oasis_private.submit_form(p_slug text, p_version integer, p_data jsonb, p_honeypot text DEFAULT ''::text, p_consent boolean DEFAULT false)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare f public.forms%rowtype; field jsonb; k text; v text; r uuid; allowed text[]:='{}'; submit_phone text;
begin
 if p_consent is distinct from true then raise exception 'Consent is required'; end if;
 if coalesce(p_honeypot,'')<>'' then raise exception 'Submission rejected'; end if;
 select * into f from public.forms where slug=p_slug and active=true;
 if not found then raise exception 'This form is closed or unavailable'; end if;
 if p_version is distinct from f.version then raise exception 'This form changed. Refresh and try again.'; end if;
 if jsonb_typeof(p_data) is distinct from 'object' or octet_length(p_data::text)>25000 then raise exception 'Invalid or oversized response'; end if;
 for field in select value from jsonb_array_elements(f.fields) loop
  k:=field->>'key';allowed:=array_append(allowed,k);v:=trim(coalesce(p_data->>k,''));
  if coalesce((field->>'required')::boolean,false) and (v='' or (field->>'type'='checkbox' and v<>'true')) then raise exception 'Required field missing: %',field->>'label'; end if;
  if v<>'' then
   if jsonb_typeof(p_data->k) not in ('string','number','boolean') then raise exception 'Invalid answer'; end if;
   if length(v)>(case when field->>'type'='textarea' then 6000 else 500 end) then raise exception 'Answer too long'; end if;
   if field->>'type'='select' and not exists(select 1 from jsonb_array_elements_text(field->'options') o where o=v) then raise exception 'Invalid selection'; end if;
   if field->>'type'='multiselect' and (jsonb_typeof(p_data->k)<>'string' or exists(select 1 from unnest(string_to_array(v,'; ')) x where not exists(select 1 from jsonb_array_elements_text(field->'options') o where o=x)) or cardinality(string_to_array(v,'; '))<>(select count(distinct x) from unnest(string_to_array(v,'; ')) x)) then raise exception 'Invalid department selection';end if;
   if field->>'type'='email' and v !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then raise exception 'Invalid email address'; end if;
   if field->>'type'='tel' and v !~ '^[+0-9 ()-]{7,25}$' then raise exception 'Invalid phone number'; end if;
   if (field->>'type'='birthday' or k='birthday_month_day') and not oasis_private.valid_birthday(v) then raise exception 'Choose a valid birthday day and month; no year is needed.'; end if;
   if field->>'type'='date' then perform v::date; end if;
   if field->>'type'='number' then perform v::numeric; end if;
   if field->>'type'='checkbox' and v not in ('true','false') then raise exception 'Invalid checkbox'; end if;
  end if;
 end loop;
 if exists(select 1 from jsonb_object_keys(p_data) as a(key_name) where not (a.key_name=any(allowed))) then raise exception 'Unexpected field'; end if;
 -- Privacy-preserving duplicate throttle by same exact payload or phone within the same form.
 submit_phone:=regexp_replace(coalesce(p_data->>'phone',''),'[^0-9]','','g');
 if exists(select 1 from public.submissions s where s.form_slug=p_slug and s.created_at>now()-interval '20 seconds'
   and (s.data=p_data or (length(submit_phone)>6 and regexp_replace(coalesce(s.data->>'phone',''),'[^0-9]','','g')=submit_phone))) then raise exception 'Please wait before sending another response'; end if;
 insert into public.submissions(form_slug,form_title,category,version,schema_snapshot,data) values(f.slug,f.title,f.category,f.version,f.fields,p_data) returning id into r;
 return r;
end $function$;


-- Amend the current intake definitions; the form version trigger automatically increments the version.
update public.forms f set fields=(select jsonb_agg(
 case when z.value->>'key'='unit' and f.slug in ('member-update','youth-update') then
 z.value||jsonb_build_object('type','multiselect','label','Departments or fellowships you currently belong to (select all that apply)','required',false,'options',(select jsonb_agg(c.title order by c.title) from public.content c where c.kind='ministry' and c.published))
 when z.value->>'key'='unit' and f.slug='join-unit' then z.value||jsonb_build_object('type','multiselect','label','Departments you would like to join (select all that apply)','options',(select jsonb_agg(c.title order by c.title) from public.content c where c.kind='ministry' and c.published))
 when z.value->>'key'='interested_unit' then z.value||jsonb_build_object('type','multiselect','label','Departments you would like to join (select all that apply)','required',false,'options',(select jsonb_agg(c.title order by c.title) from public.content c where c.kind='ministry' and c.published))
 else z.value end order by z.n) from jsonb_array_elements(f.fields) with ordinality z(value,n))
 where f.slug in ('first-timer','member-update','youth-update','join-unit');

-- Aggregate reports only for limited membership staff.
CREATE OR REPLACE FUNCTION oasis_private.connect_report(from_day date, to_day date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r text:=oasis_private.my_role(); start_at timestamptz; end_at timestamptz;
begin
 if coalesce(r,'') not in ('owner','membership','events') then raise exception 'Reporting access denied' using errcode='42501';end if;
 if from_day is null or to_day is null or to_day<from_day or to_day-from_day>366 then raise exception 'Choose a report range of up to one year';end if;
 start_at:=from_day::timestamp at time zone 'Africa/Lagos';end_at:=(to_day+1)::timestamp at time zone 'Africa/Lagos';
 return jsonb_build_object(
 'from',from_day,'to',to_day,
 'programmes',coalesce((select jsonb_agg(to_jsonb(z) order by z.starts_at) from (
  select p.id,p.title,p.kind,p.starts_at,p.attendance_complete,
  (select count(*) from oasis_private.ops_participants a where a.programme_id=p.id) registered,
  (select count(*) from oasis_private.ops_participants a where a.programme_id=p.id and a.attended_at is not null and a.attendance_method='staff') staff_verified,
  (select count(*) from oasis_private.ops_participants a where a.programme_id=p.id and a.attended_at is not null and a.attendance_method='self QR') self_reported
  from oasis_private.ops_programmes p where p.starts_at>=start_at and p.starts_at<end_at and (p.published or p.attendance_complete)
 ) z),'[]'),
 'membership',case when r in ('owner','membership') then jsonb_build_object(
  'personal_details',r='owner',
  'current_members',(select count(*) from public.members),
  'visitor_submissions',(select count(*) from public.submissions s where s.category='visitor' and s.created_at>=start_at and s.created_at<end_at),
  'marked_returned',(select count(*) from public.submissions s join oasis_private.ops_followups f on f.visitor_id=s.id where s.category='visitor' and s.created_at>=start_at and s.created_at<end_at and f.state='returned'),
  'marked_closed',(select count(*) from public.submissions s join oasis_private.ops_followups f on f.visitor_id=s.id where s.category='visitor' and s.created_at>=start_at and s.created_at<end_at and f.state='closed'),
  'snapshots',coalesce((select jsonb_agg(to_jsonb(z) order by z.day) from oasis_private.connect_member_snapshots z where z.day between from_day and to_day),'[]'),
  'no_recent_record',case when r='owner' then coalesce((with recent as (select id from oasis_private.ops_programmes where kind='service' and attendance_complete and starts_at<now() order by starts_at desc limit 3)
   select jsonb_agg(jsonb_build_object('id',m.id,'name',m.full_name) order by m.full_name) from public.members m where (select count(*) from recent)=3 and not exists(select 1 from oasis_private.ops_participants p join recent on recent.id=p.programme_id where p.member_id=m.id and p.attended_at is not null)),'[]') else '[]'::jsonb end,
  'completed_service_sample',(select count(*) from (select 1 from oasis_private.ops_programmes where kind='service' and attendance_complete and starts_at<now() limit 3) q),
  'education',case when r='owner' then coalesce((select jsonb_agg(jsonb_build_object('name',m.full_name,'school',m.details->>'school','status',m.details->>'student_status','expected_graduation',m.details->>'expected_graduation','graduation_date',m.details->>'graduation_date','relocation',m.details->>'relocation','relocation_date',m.details->>'relocation_date') order by m.full_name) from public.members m where coalesce(m.details->>'student_status','')<>'' or coalesce(m.details->>'expected_graduation','')<>'' or coalesce(m.details->>'relocation_date','')<>''),'[]') else '[]'::jsonb end
 ) else null end
 );
end $function$;

