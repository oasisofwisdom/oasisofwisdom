alter table public.admin_roles drop constraint admin_roles_role_check, drop constraint staff_assigned_roles_valid;
alter table public.admin_roles add constraint admin_roles_role_check check (role = any(array['owner','editor','membership','prayer','events','bbc','forms','usher','records','communications','library','devotional','media'])),
 add constraint staff_assigned_roles_valid check (assigned_roles is null or (cardinality(assigned_roles) between 1 and 13 and array_position(assigned_roles,null::text) is null and assigned_roles <@ array['owner','editor','membership','prayer','events','bbc','forms','usher','records','communications','library','devotional','media'] and role=any(assigned_roles) and (not ('owner'=any(assigned_roles)) or assigned_roles=array['owner'])));
update oasis_private.connect_settings set require_staff_mfa=false where require_staff_mfa;

CREATE OR REPLACE FUNCTION oasis_private.staff_access(action text, p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor_id uuid:=auth.uid(); target_id uuid; requested text; requested_roles text[]; current_role text; current_roles text[]; is_protected boolean; primary_owner boolean; entry jsonb; address text;
begin
 if actor_id is null or oasis_private.my_role() is distinct from 'owner' or coalesce(auth.jwt()->>'aal','')<>'aal2' then
  raise exception 'Full-access administrator and authenticator verification required' using errcode='42501';
 end if;
 if p is null or jsonb_typeof(p)<>'object' or octet_length(p::text)>2000 then raise exception 'Invalid staff request';end if;
 select protected_owner into primary_owner from public.admin_roles where user_id=actor_id;
 if action='list' then
  return jsonb_build_object('primary_owner',primary_owner,'require_all_mfa',false,'staff',coalesce((select jsonb_agg(jsonb_build_object('id',a.user_id,'email',u.email,'role',a.role,'roles',coalesce(a.assigned_roles,array[a.role]),'protected',a.protected_owner,'self',a.user_id=actor_id,'mfa',exists(select 1 from auth.mfa_factors f where f.user_id=a.user_id and f.status='verified')) order by a.protected_owner desc,u.email) from public.admin_roles a join auth.users u on u.id=a.user_id),'[]'::jsonb));
 elsif action='lookup' then
  address:=lower(trim(coalesce(p->>'email','')));
  if length(address)>320 or address !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then raise exception 'Enter the exact account email';end if;
  select jsonb_build_object('id',u.id,'email',u.email,'verified',u.email_confirmed_at is not null,'mfa',exists(select 1 from auth.mfa_factors f where f.user_id=u.id and f.status='verified'),'role',a.role,'roles',coalesce(a.assigned_roles,array[a.role]),'protected',coalesce(a.protected_owner,false),'self',u.id=actor_id) into entry
  from auth.users u left join public.admin_roles a on a.user_id=u.id
  where lower(u.email)=address and not coalesce(u.is_anonymous,false) and not exists(select 1 from auth.users x where lower(x.email)=address and x.id<>u.id);
  return coalesce(entry,'null'::jsonb);
 elsif action not in ('assign','assign_multiple','revoke') then raise exception 'Unknown staff action';end if;
 target_id:=(p->>'id')::uuid;
 if target_id is null or target_id=actor_id then raise exception 'You cannot change your own staff access';end if;
 -- Serialize role changes, then recheck the acting owner to prevent a concurrent revocation race.
 perform pg_advisory_xact_lock(hashtextextended('oasis_staff_access',0));
 if oasis_private.my_role() is distinct from 'owner' then raise exception 'Owner access revoked' using errcode='42501';end if;
 select protected_owner into primary_owner from public.admin_roles where user_id=actor_id and role='owner' for update;
 if not found then raise exception 'Owner access revoked' using errcode='42501';end if;
 select role,protected_owner,coalesce(assigned_roles,array[role]) into current_role,is_protected,current_roles from public.admin_roles where user_id=target_id;
 if coalesce(is_protected,false) then raise exception 'Primary owner access is protected';end if;
 if current_role='owner' and not primary_owner then raise exception 'Only the primary owner can change a full-access administrator';end if;
 if action='revoke' then
  if current_role is null then raise exception 'No staff access to remove';end if;
  delete from public.admin_roles where user_id=target_id;
  insert into oasis_private.ops_audit(actor,object_type,row_key,action) values(actor_id,'admin_roles',target_id::text,'REVOKE '||array_to_string(current_roles,','));
 else
  if action='assign_multiple' then
   if jsonb_typeof(p->'roles') is distinct from 'array' then raise exception 'Choose at least one role';end if;
   if jsonb_array_length(p->'roles') not between 1 and 13 then raise exception 'Choose between one and thirteen roles';end if;
   select array_agg(distinct v order by v) into requested_roles from jsonb_array_elements_text(p->'roles') as t(v);
  else requested_roles:=array[p->>'role'];end if;
  if exists(select 1 from unnest(requested_roles) r where r is null or r not in ('owner','editor','membership','prayer','events','bbc','forms','usher','records','communications','library','devotional','media')) then raise exception 'Choose valid roles';end if;
  if 'owner'=any(requested_roles) and cardinality(requested_roles)>1 then raise exception 'Full access already includes all roles';end if;
  requested:=case when current_role=any(requested_roles) then current_role else requested_roles[1] end;
  if requested='owner' and not primary_owner then raise exception 'Only the primary owner can grant full access';end if;
  if not exists(select 1 from auth.users u where u.id=target_id and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)) then raise exception 'The account must verify its email first';end if;
  if exists(select 1 from unnest(requested_roles) r where oasis_private.staff_mfa_required(r)) and not exists(select 1 from auth.mfa_factors f where f.user_id=target_id and f.status='verified') then raise exception 'This role requires a verified authenticator. Set it up in My Oasis first';end if;
  if current_roles @> requested_roles and current_roles <@ requested_roles then return '{"ok":true,"unchanged":true}';end if;
  insert into public.admin_roles(user_id,role,assigned_roles) values(target_id,requested,requested_roles) on conflict(user_id) do update set role=excluded.role,assigned_roles=excluded.assigned_roles;
  insert into oasis_private.ops_audit(actor,object_type,row_key,action) values(actor_id,'admin_roles',target_id::text,coalesce('CHANGE '||array_to_string(current_roles,',')||' TO ','GRANT ')||array_to_string(requested_roles,','));
 end if;
 return '{"ok":true}';
end $function$;

CREATE OR REPLACE FUNCTION oasis_private.staff_mfa_required(staff_role text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select coalesce(staff_role='owner',true)
$function$;

CREATE OR REPLACE FUNCTION oasis_private.recovery_protected(p uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select exists(select 1 from public.admin_roles a where a.user_id=p and
  (a.protected_owner or a.role='owner' or exists(select 1 from unnest(coalesce(a.assigned_roles,array[a.role])) r where oasis_private.staff_mfa_required(r))))
$function$;

CREATE OR REPLACE FUNCTION oasis_private.connect_dispatch(a text, p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); r text; dep text; eid uuid; mid uuid; rec oasis_private.connect_unit_events%rowtype; n integer; stamp timestamptz; allow_write boolean; dept_title text; account oasis_private.portal_accounts%rowtype;
begin
 if u is null or not oasis_private.mfa_ok() or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null) then raise exception 'Verified sign-in required' using errcode='42501';end if;
 r:=oasis_private.my_role(); select * into account from oasis_private.portal_accounts where user_id=u;
 if a='inbox' then
  return jsonb_build_object('items',coalesce((select jsonb_agg(to_jsonb(z) order by z.created_at desc) from (select id,kind,title,body,greatest(created_at,due_at) created_at,read_at from oasis_private.connect_notices where user_id=u and inbox_enabled and due_at<=now() and (kind<>'manual' or due_at<=created_at or oasis_private.manual_recipient_ok(user_id,manual_member_id)) and (kind<>'unit' or oasis_private.unit_notice_recipient_ok(user_id,key)) order by created_at desc limit 100) z),'[]'),
   'unread',(select count(*) from oasis_private.connect_notices where user_id=u and inbox_enabled and due_at<=now() and (kind<>'manual' or due_at<=created_at or oasis_private.manual_recipient_ok(user_id,manual_member_id)) and (kind<>'unit' or oasis_private.unit_notice_recipient_ok(user_id,key)) and read_at is null),
   'preferences',coalesce((select to_jsonb(q)-'user_id' from oasis_private.connect_preferences q where q.user_id=u),'{"programmes":false,"birthdays":false,"bbc":false}'::jsonb));
 elsif a='mark_read' then
  update oasis_private.connect_notices set read_at=coalesce(read_at,now()) where user_id=u and inbox_enabled and due_at<=now() and (kind<>'manual' or due_at<=created_at or oasis_private.manual_recipient_ok(user_id,manual_member_id)) and (kind<>'unit' or oasis_private.unit_notice_recipient_ok(user_id,key)) and (p->>'id' is null or id=(p->>'id')::uuid);return '{"ok":true}';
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
  select title into dept_title from public.content where kind='ministry' and slug=dep and published;
  if not found then raise exception 'Department not found';end if;
  if a='unit_event' then
   stamp:=(p->>'starts_at')::timestamptz;if stamp is null or stamp<now()-interval '1 year' or stamp>now()+interval '2 years' then raise exception 'Invalid meeting time';end if;
   insert into oasis_private.connect_unit_events(unit_slug,title,starts_at,details,created_by) values(dep,trim(p->>'title'),stamp,coalesce(p->>'details',''),u) returning id into eid;
   n:=0;
   -- Do not notify people about historical attendance records entered later.
   if stamp>=now()-interval '15 minutes' then
    perform oasis_private.connect_notice('unit-meeting:'||eid||':'||x.user_id,x.user_id,null,'unit',left(dept_title,175)||' — meeting scheduled',left(trim(p->>'title')||' · '||to_char(stamp at time zone 'Africa/Lagos','Dy, DD Mon YYYY, HH24:MI')||' WAT' || case when trim(coalesce(p->>'details',''))<>'' then ' · '||trim(p->>'details') else '' end,1400),false)
      from oasis_private.portal_accounts x where oasis_private.unit_notice_recipient_ok(x.user_id,'unit-meeting:'||eid||':'||x.user_id);
    get diagnostics n=row_count;
   end if;
   return jsonb_build_object('ok',true,'notified',n);
  elsif a='unit_announce' then
   insert into oasis_private.connect_unit_announcements(unit_slug,title,body,created_by) values(dep,trim(p->>'title'),trim(p->>'body'),u) returning id into eid;
   -- Rich notice content is visible only inside the secure portal. Push uses a generic preview.
   perform oasis_private.connect_notice('unit:'||eid||':'||x.user_id,x.user_id,null,'unit',left(dept_title,175)||' — department announcement',left(trim(p->>'title')||' · '||trim(p->>'body'),1400),false)
      from oasis_private.portal_accounts x where oasis_private.unit_notice_recipient_ok(x.user_id,'unit:'||eid||':'||x.user_id);
   get diagnostics n=row_count;
   return jsonb_build_object('ok',true,'notified',n);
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
  if coalesce((p->>'enabled')::boolean,false) then raise exception 'Only full-access administrators require authenticator enrolment';end if;
  update oasis_private.connect_settings set require_staff_mfa=false;return '{"ok":true}';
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

CREATE OR REPLACE FUNCTION oasis_private.devotional_dispatch(a text, p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); mid uuid; item jsonb; n int:=0; dt date:=(now() at time zone 'Africa/Lagos')::date; f date; t date;
begin
 if u is null or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null and not coalesce(is_anonymous,false)) or not oasis_private.mfa_ok() then raise exception 'Sign in and complete verification' using errcode='42501';end if;
 if a in ('member','read','save','unsave','preferences') then
  if not exists(select 1 from oasis_private.portal_accounts where user_id=u and state='approved') then raise exception 'Your My Oasis account must be approved' using errcode='42501';end if;
  if a='member' then
   return jsonb_build_object('enabled',coalesce((select enabled from oasis_private.devotional_preferences where user_id=u),true),
    'items',coalesce((select jsonb_agg(to_jsonb(r) order by r.publish_day desc) from (select d.id,d.title,d.scripture_ref,d.publish_day,s.saved_at,s.read_at from oasis_private.devotional_reading s join oasis_private.devotionals d on d.id=s.devotional_id where s.user_id=u and oasis_private.devotional_available(d.publish_day,d.state) and (s.saved_at is not null or s.read_at is not null) order by d.publish_day desc limit 2000) r),'[]'::jsonb));
  elsif a='preferences' then
   insert into oasis_private.devotional_preferences(user_id,enabled) values(u,coalesce((p->>'enabled')::boolean,false)) on conflict(user_id) do update set enabled=excluded.enabled;
   if not coalesce((p->>'enabled')::boolean,false) then update oasis_private.connect_notices set push_enabled=false where user_id=u and kind='devotional' and due_at>=now()-interval '24 hours';end if;
   return '{"ok":true}';
  end if;
  mid:=nullif(p->>'id','')::uuid;
  if not exists(select 1 from oasis_private.devotionals where id=mid and oasis_private.devotional_available(publish_day,state)) then raise exception 'Devotional is not available';end if;
  if a='read' then insert into oasis_private.devotional_reading(user_id,devotional_id,read_at) values(u,mid,now()) on conflict(user_id,devotional_id) do update set read_at=coalesce(devotional_reading.read_at,excluded.read_at);
  elsif a='save' then insert into oasis_private.devotional_reading(user_id,devotional_id,saved_at) values(u,mid,now()) on conflict(user_id,devotional_id) do update set saved_at=coalesce(devotional_reading.saved_at,excluded.saved_at);
  else update oasis_private.devotional_reading set saved_at=null where user_id=u and devotional_id=mid;end if;
  return '{"ok":true}';
 end if;
 if oasis_private.my_role() not in ('owner','editor','devotional') or oasis_private.my_role() is null then raise exception 'Authorised content administrator required' using errcode='42501';end if;
 if a='admin_list' then
  return jsonb_build_object('today',dt,'notifications_enabled',(select notifications_enabled from oasis_private.devotional_settings where id),
   'items',coalesce((select jsonb_agg(to_jsonb(r)-'created_by' order by r.publish_day nulls last,r.source_point nulls last,r.created_at desc) from (select * from oasis_private.devotionals order by publish_day nulls last,source_point nulls last,created_at desc limit 2000) r),'[]'::jsonb));
 elsif a='admin_save' then mid:=oasis_private.devotional_save_item(p,u,false);return jsonb_build_object('id',mid);
 elsif a='import' then
  if jsonb_typeof(p->'items') is distinct from 'array' or jsonb_array_length(p->'items') not between 1 and 100 then raise exception 'Import 1–100 entries at a time';end if;
  for item in select value from jsonb_array_elements(p->'items') loop
   if jsonb_typeof(item) is distinct from 'object' or item?'id' then raise exception 'Imports must be new entries';end if;
   if nullif(item->>'source_point','') is not null and trim(coalesce(item->>'source_book',''))<>'' and exists(select 1 from oasis_private.devotionals where lower(source_book)=lower(trim(item->>'source_book')) and source_point=(item->>'source_point')::int) then continue;end if;
   perform oasis_private.devotional_save_item(item,u,true);n:=n+1;
  end loop;return jsonb_build_object('imported',n);
 elsif a='schedule_batch' then
  if p->>'confirmed' is distinct from 'true' or jsonb_typeof(p->'ids') is distinct from 'array' or jsonb_array_length(p->'ids') not between 1 and 100 then raise exception 'Approve 1–100 reviewed drafts';end if;
  f:=nullif(p->>'start_day','')::date;if f is null or f<dt then raise exception 'Choose today or a future starting date';end if;
  if coalesce(p->>'mode','open') not in ('open','insert') then raise exception 'Invalid scheduling mode';end if;
  -- Serialize approval, date changes and publication operations with this short transaction.
  lock table oasis_private.devotionals in share row exclusive mode;
  if coalesce(p->>'mode','open')='insert' then
   if f<=dt then raise exception 'Insertions must start tomorrow or later; today is protected';end if;
   if exists(select 1 from oasis_private.devotionals where state='approved' and publish_day>=f and notified_at is not null) then raise exception 'Cannot move an already notified devotional';end if;
   if coalesce((p->>'expected_shifted')::int,-1)<>(select count(*) from oasis_private.devotionals where state='approved' and publish_day>=f) then raise exception 'Schedule has changed. Refresh and review the affected dates.';end if;
   -- Move latest first to avoid collisions with the unique approved-day index.
   for mid in select id from oasis_private.devotionals where state='approved' and publish_day>=f order by publish_day desc loop
    update oasis_private.devotionals set publish_day=publish_day+jsonb_array_length(p->'ids'),updated_at=now() where id=mid;
   end loop;
  end if;
  for item in select value from jsonb_array_elements(p->'ids') loop
   mid:=trim(both '"' from item::text)::uuid;
   update oasis_private.devotionals set state='approved',publish_day=f+n,updated_at=now() where id=mid and state='draft' and notified_at is null;
   if not found then raise exception 'Only current drafts can be batch scheduled';end if;n:=n+1;
  end loop;return jsonb_build_object('scheduled',n);
 elsif a='archive' then
  mid:=nullif(p->>'id','')::uuid;update oasis_private.devotionals set state='archived',updated_at=now() where id=mid;
  if not found then raise exception 'Devotional not found';end if;return '{"ok":true}';
 elsif a='configure' then
  if oasis_private.my_role() is distinct from 'owner' then raise exception 'Owner access required' using errcode='42501';end if;
  update oasis_private.devotional_settings set notifications_enabled=coalesce((p->>'enabled')::boolean,false) where id;return '{"ok":true}';
 elsif a='analytics' then
  f:=nullif(p->>'from','')::date;t:=nullif(p->>'to','')::date;
  if f is null or t is null or f>t or t>dt or t-f>365 then raise exception 'Choose up to 366 past days';end if;
  return oasis_private.devotional_report(f,t);
 end if;raise exception 'Unsupported devotional action';
end $function$;

CREATE OR REPLACE FUNCTION oasis_private.library_dispatch(a text, p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); mid uuid; d oasis_private.library_publications%rowtype; old_row oasis_private.library_publications%rowtype; setting oasis_private.library_settings%rowtype; pg integer; st text; wanted text;
begin
 if u is null or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null and not coalesce(is_anonymous,false)) or not oasis_private.mfa_ok() then
  raise exception 'Sign in and complete account verification first' using errcode='42501';
 end if;
 if a in ('saved','save','opened','progress','remove') then
  if not exists(select 1 from oasis_private.portal_accounts q where q.user_id=u and q.state='approved') then raise exception 'Your My Oasis account must be approved before saving reading progress' using errcode='42501';end if;
  if a='saved' then
   return coalesce((select jsonb_agg(to_jsonb(r) order by r.updated_at desc) from (
    select x.id,x.title,x.author,x.series,x.category,x.description,x.publication_date,x.drive_id,x.resource_key,x.file_bytes,x.page_count,x.cover_url,x.audio_url,x.video_url,x.media_title,s.reading_state,s.last_page,s.last_opened_at,s.updated_at
    from oasis_private.library_reading s join oasis_private.library_publications x on x.id=s.publication_id where s.user_id=u and x.state='published' order by s.updated_at desc limit 2000) r),'[]');
  end if;
  mid:=nullif(p->>'id','')::uuid;
  if a='remove' then delete from oasis_private.library_reading where user_id=u and publication_id=mid;return '{"ok":true}';end if;
  select * into d from oasis_private.library_publications where id=mid and state='published';
  if not found then raise exception 'This publication is no longer available';end if;
  if a='save' then
   insert into oasis_private.library_reading(user_id,publication_id) values(u,mid) on conflict do nothing;
  elsif a='opened' then
   insert into oasis_private.library_reading(user_id,publication_id,reading_state,last_opened_at) values(u,mid,'reading',now())
   on conflict (user_id,publication_id) do update set reading_state=case when library_reading.reading_state='completed' then 'completed' else 'reading' end,last_opened_at=now(),updated_at=now();
  else
   st:=coalesce(p->>'state','reading');if st not in ('saved','reading','completed') then raise exception 'Invalid reading status';end if;
   pg:=nullif(p->>'page','')::integer;
   if pg is not null and (pg<1 or pg>coalesce(d.page_count,10000)) then raise exception 'Page number is out of range';end if;
   insert into oasis_private.library_reading(user_id,publication_id,reading_state,last_page) values(u,mid,st,pg)
   on conflict (user_id,publication_id) do update set reading_state=excluded.reading_state,last_page=coalesce(excluded.last_page,library_reading.last_page),updated_at=now();
  end if;
  return '{"ok":true}';
 end if;
 -- Owner only. Never let a linked ordinary member create or publish a file.
 if coalesce(oasis_private.my_role(),'') not in ('owner','library') then raise exception 'Digital Library manager required' using errcode='42501';end if;
 if a in ('configure','folder') and oasis_private.my_role() is distinct from 'owner' then raise exception 'Only the owner may change the Google Drive configuration' using errcode='42501';end if;
 if a='admin_list' then
  return jsonb_build_object('is_owner',oasis_private.my_role()='owner','settings',(select case when oasis_private.my_role()='owner' then to_jsonb(q)-'id' else jsonb_build_object('google_client_id',q.google_client_id,'drive_email',q.drive_email,'folder_id',q.folder_id) end from oasis_private.library_settings q where id),
   'items',coalesce((select jsonb_agg(to_jsonb(x)-'created_by' order by x.updated_at desc) from (select * from oasis_private.library_publications order by updated_at desc limit 2000) x),'[]'));
 elsif a='configure' then
  update oasis_private.library_settings set
    folder_id=case when google_client_id is distinct from trim(coalesce(p->>'client_id','')) or drive_email is distinct from lower(trim(coalesce(p->>'email',''))) then '' else folder_id end,
    google_client_id=trim(coalesce(p->>'client_id','')),drive_email=lower(trim(coalesce(p->>'email',''))) where id;
  return '{"ok":true}';
 elsif a='folder' then
  select * into setting from oasis_private.library_settings where id for update;
  if setting.google_client_id='' or setting.drive_email='' or lower(trim(coalesce(p->>'email','')))<>setting.drive_email then raise exception 'Connect the configured church Google account first';end if;
  if setting.folder_id<>'' and setting.folder_id<>coalesce(p->>'folder_id','') then raise exception 'A different church library folder is already configured';end if;
  update oasis_private.library_settings set folder_id=coalesce(p->>'folder_id','') where id;
  return '{"ok":true}';
 elsif a='archive' then
  mid:=nullif(p->>'id','')::uuid;
  update oasis_private.library_publications set state='archived',updated_at=now() where id=mid;
  if not found then raise exception 'Publication not found';end if;return '{"ok":true}';
 elsif a='admin_save' then
  mid:=nullif(p->>'id','')::uuid;
  wanted:=coalesce(p->>'state','draft');
  if wanted not in ('draft','published') then raise exception 'Invalid publication status';end if;
  if wanted='published' and p->>'confirmed' is distinct from 'true' then raise exception 'Confirm this PDF is approved for public reading and downloading';end if;
  if mid is not null then
   select * into old_row from oasis_private.library_publications where id=mid for update;
   if not found then raise exception 'Publication not found';end if;
   if old_row.updated_at::text is distinct from (p->>'expected_updated_at')::timestamptz::text then raise exception 'Publication changed. Refresh and try again.';end if;
  end if;
  if mid is null then
   insert into oasis_private.library_publications(title,author,series,category,description,publication_date,drive_id,resource_key,drive_managed,file_bytes,page_count,cover_url,audio_url,video_url,media_title,state,created_by)
   values(trim(p->>'title'),trim(p->>'author'),trim(coalesce(p->>'series','')),p->>'category',trim(coalesce(p->>'description','')),coalesce(nullif(p->>'publication_date','')::date,current_date),p->>'drive_id',coalesce(p->>'resource_key',''),coalesce(p->>'drive_managed'='true',false),nullif(p->>'file_bytes','')::bigint,nullif(p->>'page_count','')::integer,trim(coalesce(p->>'cover_url','')),trim(coalesce(p->>'audio_url','')),trim(coalesce(p->>'video_url','')),trim(coalesce(p->>'media_title','')),wanted,u) returning id into mid;
  else
   update oasis_private.library_publications set title=trim(p->>'title'),author=trim(p->>'author'),series=trim(coalesce(p->>'series','')),category=p->>'category',description=trim(coalesce(p->>'description','')),
    publication_date=coalesce(nullif(p->>'publication_date','')::date,current_date),drive_id=p->>'drive_id',resource_key=coalesce(p->>'resource_key',''),drive_managed=coalesce(p->>'drive_managed'='true',false),file_bytes=nullif(p->>'file_bytes','')::bigint,page_count=nullif(p->>'page_count','')::integer,
    cover_url=trim(coalesce(p->>'cover_url','')),audio_url=trim(coalesce(p->>'audio_url','')),video_url=trim(coalesce(p->>'video_url','')),media_title=trim(coalesce(p->>'media_title','')),state=wanted,updated_at=now() where id=mid;
  end if;
  return jsonb_build_object('id',mid);
 end if;
 raise exception 'Unsupported library action';
end $function$;

CREATE OR REPLACE FUNCTION oasis_private.manual_message(action text, p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); r text:=oasis_private.my_role(); ids uuid[]; batch uuid; notify boolean; mail boolean; preview boolean; enabled boolean; title text; msg text; n integer; result jsonb; rec record; scheduled timestamptz;
begin
 if u is null or coalesce(r,'') not in ('owner','communications') or not oasis_private.mfa_ok() then raise exception 'Membership communications access required' using errcode='42501';end if;
 if p is null or jsonb_typeof(p)<>'object' or length(p::text)>18000 then raise exception 'Invalid request';end if;
 select email_enabled into enabled from oasis_private.connect_settings;
 if action='recipients' then
  return jsonb_build_object('email_enabled',enabled,'recipients',coalesce((select jsonb_agg(to_jsonb(x) order by x.name) from (
   select m.id member_id,a.user_id,m.full_name name,coalesce(a.display_name,'') account_name,coalesce(oasis_private.manual_recipient_ok(a.user_id,m.id),false) eligible,coalesce(a.contact_opt_in,false) consent,coalesce(a.state,'no_account') state,exists(select 1 from oasis_private.connect_push_devices d where d.user_id=a.user_id and d.enabled) device,case when r='owner' and a.user_id is not null then au.email else null end email, coalesce((select array_agg(distinct c.title order by c.title) from oasis_private.ops_units ou join public.content c on c.kind='ministry' and c.slug=ou.unit_slug where ou.member_id=m.id and ou.status='active'),'{}'::text[]) departments
   from public.members m left join oasis_private.portal_accounts a on a.member_id=m.id left join auth.users au on au.id=a.user_id where r='owner' or coalesce(oasis_private.manual_recipient_ok(a.user_id,m.id),false)
   union all select null,a.user_id,a.display_name,a.display_name,oasis_private.manual_recipient_ok(a.user_id,null),a.contact_opt_in,a.state,exists(select 1 from oasis_private.connect_push_devices d where d.user_id=a.user_id and d.enabled),case when r='owner' then au.email else null end,'{}'::text[] from oasis_private.portal_accounts a join auth.users au on au.id=a.user_id where a.member_id is null and a.state='approved' and (r='owner' or oasis_private.manual_recipient_ok(a.user_id,null))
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
 r:=oasis_private.my_role(); staff:=coalesce(r in ('owner','membership','events','prayer','editor','bbc','records','communications'),false);
 owner:=coalesce(r='owner',false); membership:=owner or coalesce(r='records',false); events:=owner or coalesce(r='events',false); care:=owner or coalesce(r='prayer',false);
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
  dep:=p->>'unit';if r='records' and dep='church-leadership' then raise exception 'Only the owner may change Church Leadership membership' using errcode='42501';end if;if not membership and not (coalesce(account.state='approved',false) and account.member_id is not null and exists(select 1 from oasis_private.ops_unit_leaders z where z.user_id=u and z.unit_slug=dep)) then raise exception 'Unit access denied';end if;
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
   'templates',case when owner then coalesce((select jsonb_agg(to_jsonb(x)) from oasis_private.ops_templates x),'[]') else '[]'::jsonb end,
   'unit_leaders',case when membership then coalesce((select jsonb_agg(jsonb_build_object('unit_slug',z.unit_slug,'user_id',z.user_id,'display_name',q.display_name)) from oasis_private.ops_unit_leaders z join oasis_private.portal_accounts q on q.user_id=z.user_id),'[]') else '[]'::jsonb end,
   'staff',case when membership or care or r='membership' then coalesce((select jsonb_agg(jsonb_build_object('id',z.user_id,'email',au.email,'role',z.role)) from public.admin_roles z join auth.users au on au.id=z.user_id where z.role in ('owner','membership','records','prayer')),'[]') else '[]'::jsonb end);
 elsif a='followup_directory' and (membership or r='membership') then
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
  if not owner and exists(select 1 from public.admin_roles ar where ar.user_id=target_id) then raise exception 'Only the owner may change a staff member’s account link' using errcode='42501';end if;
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
  if not owner and exists(select 1 from public.admin_roles ar where ar.user_id=ch.user_id) then raise exception 'Only the owner may review a staff account’s profile request' using errcode='42501';end if;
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
 elsif a='absence_report' and owner then
  -- Only sessions explicitly marked complete, never infer actual absence from incomplete records.
  with sessions as(select e.id from oasis_private.ops_programmes e where e.kind='service' and e.attendance_complete and not e.archived and e.starts_at<=now() order by e.starts_at desc limit 3)
  select jsonb_build_object('sessions',(select count(*) from sessions),'not_recorded',case when (select count(*) from sessions)=3 then coalesce((select jsonb_agg(jsonb_build_object('id',n.id,'full_name',n.full_name) order by n.full_name) from public.members n where not exists(select 1 from oasis_private.ops_participants t join sessions s on s.id=t.programme_id where t.member_id=n.id and t.attended_at is not null)),'[]') else '[]'::jsonb end) into result;
  return result;
 elsif a='followups' and (membership or r='membership') then
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select s.id,s.created_at,s.data->>'full_name' as name,s.data->>'phone' as phone,s.data->>'whatsapp_phone' as whatsapp,s.data->>'follow_up' as permission,s.data->>'interested_unit' as interested_unit,s.status,coalesce(f.state,'new') stage,f.assigned_to,f.next_contact,f.last_contact,f.notes from public.submissions s left join oasis_private.ops_followups f on f.visitor_id=s.id where s.category='visitor' and s.status<>'archived' order by s.created_at desc limit 500) x),'[]');
 elsif a='followup_save' and (membership or r='membership') then
  target_id:=(p->>'id')::uuid;
  if not exists(select 1 from public.submissions s where s.id=target_id and s.category='visitor') then raise exception 'Visitor not found';end if;
  if nullif(p->>'assigned_to','') is not null and not exists(select 1 from public.admin_roles z where z.user_id=(p->>'assigned_to')::uuid and z.role in ('owner','membership','records')) then raise exception 'Select a membership officer';end if;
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
  dep:=p->>'unit';if r='records' and dep='church-leadership' then raise exception 'Only the owner may change Church Leadership membership' using errcode='42501';end if;if not exists(select 1 from public.content c where c.kind='ministry' and c.slug=dep) then raise exception 'Unknown department';end if;
  insert into oasis_private.ops_units(unit_slug,member_id,role_label,status) values(dep,(p->>'member_id')::uuid,coalesce(p->>'role_label',''),'active') on conflict(unit_slug,member_id) do update set status='active',role_label=excluded.role_label;
  return '{"ok":true}';
 elsif a='unit_leader' and owner then
  dep:=p->>'unit';target_id:=(p->>'user_id')::uuid;
  if not exists(select 1 from public.content c where c.kind='ministry' and c.slug=dep) then raise exception 'Unknown department';end if;
  if coalesce((p->>'enabled')::boolean,false) then
   if not exists(select 1 from oasis_private.portal_accounts q where q.user_id=target_id and q.state='approved' and q.member_id is not null) then raise exception 'Approve and link the leader account first';end if;
   insert into oasis_private.ops_unit_leaders(unit_slug,user_id) values(dep,target_id) on conflict do nothing;
  else delete from oasis_private.ops_unit_leaders where unit_slug=dep and user_id=target_id;end if;return '{"ok":true}';
 elsif a='template_save' and owner then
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

CREATE OR REPLACE FUNCTION oasis_private.membership_review_candidates(p_submission uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare s public.submissions%rowtype;
begin
 if auth.uid() is null or coalesce(oasis_private.my_role(),'') not in ('owner','records') then raise exception 'Not authorised'; end if;
 select * into s from public.submissions where id=p_submission and category in ('membership','visitor');
 if not found then raise exception 'Membership response unavailable'; end if;
 return coalesce((select jsonb_agg(to_jsonb(c) order by c.contact_match desc,c.name_match desc) from oasis_private.member_candidates(s.data) c),'[]');
end $function$;

CREATE OR REPLACE FUNCTION oasis_private.review_member_submission(p_submission uuid, p_member uuid, p_fields text[], p_expected_updated_at timestamp with time zone, p_allow_same_name boolean DEFAULT false)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare s public.submissions%rowtype; m public.members%rowtype; nid uuid; clean jsonb; existing_data jsonb; updates jsonb; result_data jsonb; actual_fields text[]; existing_match boolean; repeat_match boolean;
begin
 if auth.uid() is null or coalesce(oasis_private.my_role(),'') not in ('owner','records') then raise exception 'Not authorised'; end if;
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

CREATE OR REPLACE FUNCTION oasis_private.member_units_editor(p_member uuid, p_selected text[] DEFAULT NULL::text[], p_expected text[] DEFAULT NULL::text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare current_units text[]; options jsonb;
begin
 if auth.uid() is null or coalesce(oasis_private.my_role(),'') not in ('owner','records') then raise exception 'Full-access administrator required' using errcode='42501';end if;
 if p_member is not null and not exists(select 1 from public.members where id=p_member) then raise exception 'Member not found';end if;
 if p_member is not null then perform pg_advisory_xact_lock(hashtextextended(p_member::text,827));end if;
 select coalesce(array_agg(v.unit_slug order by v.unit_slug),'{}'::text[]) into current_units from oasis_private.ops_units v join public.content c on c.kind='ministry' and c.slug=v.unit_slug and c.published where v.member_id=p_member and v.status='active';
 if p_selected is not null then
  if oasis_private.my_role()='records' and (('church-leadership'=any(p_selected)) is distinct from ('church-leadership'=any(current_units))) then raise exception 'Only the owner may change Church Leadership membership' using errcode='42501';end if;
  if p_member is null or p_expected is null or cardinality(p_selected)>100 or exists(select 1 from unnest(p_selected) x where x is null or not exists(select 1 from public.content c where c.kind='ministry' and c.published and c.slug=x)) then raise exception 'Choose published departments';end if;
  if current_units is distinct from (select coalesce(array_agg(distinct x order by x),'{}'::text[]) from unnest(p_expected) x) then raise exception 'Department memberships changed; reopen the editor';end if;
  -- Preserve active leaders and their roles; the existing explicit leader-revocation control remains separate.
  if exists(select 1 from oasis_private.ops_unit_leaders l join oasis_private.portal_accounts a on a.user_id=l.user_id where a.member_id=p_member and l.unit_slug=any(current_units) and not l.unit_slug=any(p_selected)) then raise exception 'Revoke department leadership access before removing this membership';end if;
  update oasis_private.ops_units set status='inactive' where member_id=p_member and unit_slug=any(current_units) and not unit_slug=any(p_selected);
  insert into oasis_private.ops_units(unit_slug,member_id,role_label,status) select distinct x,p_member,'Member','active' from unnest(p_selected) x on conflict(unit_slug,member_id) do update set status='active';
  current_units:=p_selected;
 end if;
 select coalesce(jsonb_agg(jsonb_build_object('slug',slug,'title',title) order by title),'[]'::jsonb) into options from public.content where kind='ministry' and published;
 return jsonb_build_object('options',options,'active',current_units);
end $function$;

CREATE OR REPLACE FUNCTION oasis_private.save_family_links(p_family_id uuid, p_name text, p_changes jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare fid uuid:=coalesce(p_family_id,gen_random_uuid()); x jsonb; mid uuid; person public.members%rowtype; rel text; ids uuid[]:='{}'; active_n int:=0; ref_n int:=0; existing_n int;
begin
 if auth.uid() is null or coalesce(oasis_private.my_role(),'') not in ('owner','records') then raise exception 'Full-access membership administration required' using errcode='42501';end if;
 if jsonb_typeof(p_changes) is distinct from 'array' or jsonb_array_length(p_changes) not between 1 and 100 or length(trim(coalesce(p_name,''))) not between 1 and 120 then raise exception 'Enter a family name and 1–100 member changes';end if;
 perform pg_advisory_xact_lock(hashtextextended(fid::text,0));
 for x in select value from jsonb_array_elements(p_changes) order by value->>'id' loop
  mid:=(x->>'id')::uuid;rel:=coalesce(x->>'relationship','');
  if mid is null or mid=any(ids) or rel not in ('','Reference person','Spouse','Child','Parent','Sibling','Guardian','Other relative') then raise exception 'Invalid or repeated family member';end if;
  ids:=array_append(ids,mid);
  select * into person from public.members where id=mid for update;
  if not found or person.updated_at is distinct from (x->>'updated_at')::timestamptz then raise exception 'A member record changed; refresh and review again';end if;
  if person.details ? 'family_link' and person.details#>>'{family_link,id}' is distinct from fid::text then raise exception 'A selected member already belongs to another family; remove their existing link first';end if;
  if rel='' and person.details#>>'{family_link,id}' is distinct from fid::text then raise exception 'Cannot remove an unrelated member';end if;
  if rel<>'' then active_n:=active_n+1;end if;
  if rel='Reference person' then ref_n:=ref_n+1;end if;
 end loop;
 if exists(select 1 from public.members where details#>>'{family_link,id}'=fid::text and id<>all(ids)) then raise exception 'Family membership changed; refresh and review again';end if;
 select count(*) into existing_n from public.members where details#>>'{family_link,id}'=fid::text;
 if p_family_id is not null and existing_n=0 then raise exception 'Family no longer exists';end if;
 if (active_n>0 and ref_n<>1) or (p_family_id is null and active_n<2) then raise exception 'Select exactly one reference person and at least two people for a new family';end if;
 for x in select value from jsonb_array_elements(p_changes) loop
  mid:=(x->>'id')::uuid;rel:=coalesce(x->>'relationship','');
  update public.members set details=case when rel='' then details-'family_link' else jsonb_set(details,'{family_link}',jsonb_build_object('id',fid,'name',trim(p_name),'relationship',rel,'verified_at',now()),true) end where id=mid;
 end loop;
 return jsonb_build_object('family_id',fid,'members',active_n);
end $function$;

CREATE OR REPLACE FUNCTION oasis_private.link_verified_family_account(p_user_id uuid, p_member_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a oasis_private.portal_accounts%rowtype;
begin
 if auth.uid() is null or coalesce(oasis_private.my_role(),'') not in ('owner','records') then raise exception 'Full-access membership administration required' using errcode='42501';end if;
 if oasis_private.my_role()='records' and exists(select 1 from public.admin_roles ar where ar.user_id=p_user_id) then raise exception 'Only the owner may link a staff account' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_member_id::text,1));
 perform 1 from public.members where id=p_member_id for update;
 if not found then raise exception 'Member record not found';end if;
 select * into a from oasis_private.portal_accounts where user_id=p_user_id for update;
 if not found or a.state<>'approved' or a.member_id is not null or not exists(select 1 from auth.users u where u.id=p_user_id and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)) then raise exception 'Select an approved, verified and unlinked account';end if;
 if exists(select 1 from oasis_private.portal_accounts where member_id=p_member_id) then raise exception 'Member already has a linked account';end if;
 update oasis_private.portal_accounts set member_id=p_member_id where user_id=p_user_id;
 update oasis_private.ops_participants t set member_id=p_member_id where t.user_id=p_user_id and t.member_id is null and not exists(select 1 from oasis_private.ops_participants z where z.programme_id=t.programme_id and z.member_id=p_member_id);
 return jsonb_build_object('ok',true);
end $function$;

CREATE OR REPLACE FUNCTION oasis_private.pending_reviews()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if auth.uid() is null or coalesce(oasis_private.my_role(),'') not in ('owner','membership','records')
    or not exists(select 1 from auth.users where id=auth.uid() and email_confirmed_at is not null) then
  raise exception 'Authorised membership staff only' using errcode='42501';
 end if;
 return jsonb_build_object(
  'accounts',(select count(*) from oasis_private.portal_accounts where state='pending'),
  'profile_changes',(select count(*) from oasis_private.ops_profile_changes where state='pending')
 );
end;
$function$;

CREATE OR REPLACE FUNCTION oasis_private.record_response_followup(p_id uuid, p_state text, p_channel text, p_note text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare s public.submissions%rowtype; r text:=oasis_private.my_role();
begin
 if auth.uid() is null or r is null then raise exception 'Staff access required' using errcode='42501'; end if;
 select * into s from public.submissions where id=p_id for update;
 if not found or not (oasis_private.can_manage(s.category) or (r='forms' and s.category in ('membership','visitor','event','feedback')) or (r in ('membership','records') and s.category in ('membership','visitor','feedback'))) then raise exception 'Response unavailable' using errcode='42501'; end if;
 if s.category in ('prayer','testimony') then raise exception 'Use the existing pastoral care workflow for confidential matters'; end if;
 if p_state not in ('new','in_progress','responded','resolved') or p_channel not in ('none','email','phone','whatsapp','my_oasis') or p_state is null or p_channel is null or length(coalesce(p_note,''))>1000 then raise exception 'Invalid follow-up'; end if;
 if jsonb_array_length(coalesce(s.followup_log,'[]'::jsonb))>=200 then raise exception 'Follow-up history limit reached';end if;
 update public.submissions set followup_state=p_state,followup_log=coalesce(s.followup_log,'[]'::jsonb)||jsonb_build_array(jsonb_build_object('at',now(),'actor',auth.uid(),'state',p_state,'channel',p_channel,'note',trim(coalesce(p_note,'')))) where id=p_id;
 return jsonb_build_object('ok',true);
end $function$;

create policy "Records manager member read" on public.members for select to authenticated using ((select oasis_private.my_role())='records');
create policy "Records manager member insert" on public.members for insert to authenticated with check ((select oasis_private.my_role())='records');
create policy "Records manager member update" on public.members for update to authenticated using ((select oasis_private.my_role())='records') with check ((select oasis_private.my_role())='records');
create policy "Records manager form read" on public.forms for select to authenticated using ((select oasis_private.my_role())='records' and category in ('membership','visitor','feedback'));
create policy "Records manager response read" on public.submissions for select to authenticated using ((select oasis_private.my_role())='records' and category in ('membership','visitor','feedback'));
create policy "Records manager response review" on public.submissions for update to authenticated using ((select oasis_private.my_role())='records' and category in ('membership','visitor','feedback')) with check ((select oasis_private.my_role())='records' and category in ('membership','visitor','feedback') and status in ('new','reviewed','archived'));
create or replace function oasis_private.guard_records_response_update() returns trigger language plpgsql set search_path='' as $$
begin
 if current_user='authenticated' and oasis_private.my_role()='records' and (to_jsonb(new)-'status'-'reviewed_at') is distinct from (to_jsonb(old)-'status'-'reviewed_at') then raise exception 'Use the verified membership review process to change submission data' using errcode='42501';end if;return new;
end $$;
create trigger zz_guard_records_response_update before update on public.submissions for each row execute function oasis_private.guard_records_response_update();
revoke all on function oasis_private.guard_records_response_update() from public,anon,authenticated;
create policy "Scoped media and prayer content read" on public.content for select to authenticated using (((select oasis_private.my_role())='media' and kind in ('sermon','gallery')) or ((select oasis_private.my_role())='devotional' and kind in ('devotional','daily-prayer')));
create policy "Scoped media and prayer content insert" on public.content for insert to authenticated with check (((select oasis_private.my_role())='media' and kind in ('sermon','gallery')) or ((select oasis_private.my_role())='devotional' and kind in ('devotional','daily-prayer')));
create policy "Scoped media and prayer content update" on public.content for update to authenticated using (((select oasis_private.my_role())='media' and kind in ('sermon','gallery')) or ((select oasis_private.my_role())='devotional' and kind in ('devotional','daily-prayer'))) with check (((select oasis_private.my_role())='media' and kind in ('sermon','gallery')) or ((select oasis_private.my_role())='devotional' and kind in ('devotional','daily-prayer')));
create policy "Scoped media and prayer content delete" on public.content for delete to authenticated using (((select oasis_private.my_role())='media' and kind in ('sermon','gallery')) or ((select oasis_private.my_role())='devotional' and kind in ('devotional','daily-prayer')));
create policy "Media manager uploads public media" on storage.objects for insert to authenticated with check ((select oasis_private.my_role())='media' and bucket_id in ('gallery','resources'));
create policy "Devotional manager upload public resource" on storage.objects for insert to authenticated with check ((select oasis_private.my_role())='devotional' and bucket_id='resources');
-- The media manager must never PATCH the whole church settings row.
create or replace function oasis_private.media_settings(action text, p jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $fn$
declare allowed text[]:=array['youtube','channel','playlist','live_url','live_status','spotify','apple','podcast_rss','amazon_music','deezer','anchor']; result jsonb; k text; v jsonb; current_payload jsonb;
begin
 if auth.uid() is null or coalesce(oasis_private.my_role(),'') not in ('owner','media') then raise exception 'Media manager required' using errcode='42501';end if;
 if action='get' then
  select coalesce(jsonb_object_agg(j.key,j.value),'{}'::jsonb) into result from public.content c cross join lateral jsonb_each(c.payload) j where c.kind='settings' and c.slug='church' and j.key=any(allowed);return result;
 elsif action='save' then
  if jsonb_typeof(p) is distinct from 'object' or octet_length(p::text)>8000 then raise exception 'Invalid media settings';end if;
  for k,v in select key,value from jsonb_each(p) loop
   if not (k=any(allowed)) or jsonb_typeof(v)<>'string' or length(v#>>'{}')>1000 then raise exception 'Only listed media fields may be changed';end if;
   if k='live_status' and (v#>>'{}') not in ('live','offline','unknown') then raise exception 'Invalid live status';end if;
   if k in ('channel','playlist') and (v#>>'{}')<>'' and (v#>>'{}') !~ '^[A-Za-z0-9_-]+$' then raise exception 'Enter a valid YouTube identifier';end if;
   if k not in ('live_status','channel','playlist') and (v#>>'{}')<>'' and (v#>>'{}') !~ '^https://' then raise exception 'Use an HTTPS media link';end if;
   if k in ('youtube','live_url') and (v#>>'{}')<>'' and (v#>>'{}') !~ '^https://(www[.]|m[.])?(youtube[.]com|youtu[.]be|youtube-nocookie[.]com)/' then raise exception 'Use a valid YouTube link';end if;
  end loop;
  select payload into current_payload from public.content where kind='settings' and slug='church' for update;
  if not found then raise exception 'Church settings not found';end if;
  update public.content set payload=current_payload||p,updated_at=now() where kind='settings' and slug='church';
  return '{"ok":true}'::jsonb;
 end if;raise exception 'Unsupported media settings action';
end $fn$;
revoke all on function oasis_private.media_settings(text,jsonb) from public,anon,authenticated;
grant execute on function oasis_private.media_settings(text,jsonb) to authenticated;
create or replace function public.oasis_media_settings(action text,payload jsonb default '{}'::jsonb) returns jsonb language sql set search_path='' as $fn$ select oasis_private.media_settings(action,payload) $fn$;
revoke all on function public.oasis_media_settings(text,jsonb) from public,anon,authenticated;
grant execute on function public.oasis_media_settings(text,jsonb) to authenticated;

CREATE OR REPLACE FUNCTION oasis_private.apply_department_claims(mid uuid, v text)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
 insert into oasis_private.ops_units(unit_slug,member_id,role_label,status)
 select c.slug,mid,'Member','active' from public.content c
 where c.kind='ministry' and c.published and c.slug<>'church-leadership' and c.title=any(string_to_array(v,'; '))
 on conflict(unit_slug,member_id) do nothing
$function$;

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
  if receipt is not null and auth.uid() is not null and oasis_private.my_role() in ('owner','records') then
   select registration_number into reserved from public.submissions where id=receipt::uuid and category='membership' and form_slug in ('member-update','youth-update') and status in ('new','reviewed') and member_id is null for update;
   if reserved is not null and exists(select 1 from public.members where membership_number=reserved) then reserved:=null;end if;
  end if;
  new.membership_number:=coalesce(reserved,nextval('oasis_private.member_number_seq'::regclass));
 else
  -- Browser clients cannot assign numbers, except the existing verified recovery path.
  if auth.uid() is not null and (oasis_private.my_role() is distinct from 'owner' or not exists(select 1 from oasis_private.ops_recovery r where r.object_type='members' and r.row_key=new.id::text and r.restored_at is null and r.data->>'membership_number'=new.membership_number::text)) then
   raise exception 'Membership numbers are assigned automatically';
  end if;
  select last_value into last_assigned from oasis_private.member_number_seq;
  if new.membership_number>last_assigned then perform setval('oasis_private.member_number_seq'::regclass,new.membership_number,true);end if;
 end if;
 return new;
end $function$;

CREATE OR REPLACE FUNCTION oasis_private.validate_young_guardian()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare gid uuid; g public.members%rowtype; item jsonb; seen uuid[]:='{}'; fl jsonb; guarded boolean;
begin
 if tg_op='INSERT' then guarded:=new.details ?| array['family_link','guardian_links','guardian_member_id','guardian_name','guardian_phone','guardian_relationship','guardian_email','guardian_external_relationship','guardian_verified_at','member_group'];
 else guarded:=(new.details->'family_link' is distinct from old.details->'family_link' or new.details->'guardian_links' is distinct from old.details->'guardian_links' or new.details->'guardian_member_id' is distinct from old.details->'guardian_member_id' or new.details->'guardian_name' is distinct from old.details->'guardian_name' or new.details->'guardian_phone' is distinct from old.details->'guardian_phone' or new.details->'guardian_relationship' is distinct from old.details->'guardian_relationship' or new.details->'guardian_email' is distinct from old.details->'guardian_email' or new.details->'guardian_external_relationship' is distinct from old.details->'guardian_external_relationship' or new.details->'guardian_verified_at' is distinct from old.details->'guardian_verified_at' or new.details->'member_group' is distinct from old.details->'member_group');end if;
 if guarded and auth.uid() is not null and coalesce(oasis_private.my_role(),'') not in ('owner','records') then raise exception 'Authorised membership records managers only' using errcode='42501';end if;
 fl:=new.details->'family_link';
 if fl is not null then
  if jsonb_typeof(fl)<>'object' or coalesce(fl->>'id','') !~ '^[0-9a-fA-F-]{36}$' or length(trim(coalesce(fl->>'name',''))) not between 1 and 120 or coalesce(fl->>'relationship','') not in ('Reference person','Spouse','Child','Parent','Sibling','Guardian','Other relative') then raise exception 'Invalid family link';end if;
  perform (fl->>'id')::uuid;
 end if;
 if tg_op='UPDATE' and new.details->>'member_group' in ('Child','Teenager') and coalesce(old.details->>'member_group','') not in ('Child','Teenager') and exists(select 1 from public.members n where n.id<>new.id and (n.details->>'guardian_member_id'=new.id::text or n.details->'guardian_links' @> jsonb_build_array(jsonb_build_object('member_id',new.id::text)))) then raise exception 'Remove existing guardian links before classifying this member as a child or teenager';end if;
 if new.details->>'member_group' not in ('Child','Teenager') or new.details->>'member_group' is null then return new;end if;
 if new.details ? 'guardian_links' then
  if jsonb_typeof(new.details->'guardian_links')<>'array' or jsonb_array_length(new.details->'guardian_links')>4 then raise exception 'Choose up to four verified guardians';end if;
  for item in select value from jsonb_array_elements(new.details->'guardian_links') loop
   if jsonb_typeof(item)<>'object' or length(trim(coalesce(item->>'relationship',''))) not between 1 and 80 then raise exception 'Record each guardian relationship';end if;
   gid:=(item->>'member_id')::uuid;
   if gid is null or gid=new.id or gid=any(seen) then raise exception 'Guardian links must identify different adult members';end if;
   select * into g from public.members where id=gid;
   if not found or g.details->>'member_group' in ('Child','Teenager') then raise exception 'Choose a verified adult guardian record';end if;
   seen:=array_append(seen,gid);
  end loop;
 elsif nullif(new.details->>'guardian_member_id','') is not null then
  gid:=(new.details->>'guardian_member_id')::uuid;
  if gid=new.id then raise exception 'A member cannot be their own guardian';end if;
  select * into g from public.members where id=gid;
  if not found or g.details->>'member_group' in ('Child','Teenager') or length(trim(coalesce(new.details->>'guardian_relationship','')))=0 then raise exception 'Choose a verified adult guardian and relationship';end if;
  seen:=array_append(seen,gid);
 end if;
 if cardinality(seen)=0 and new.details->>'member_group'='Child' and (length(trim(coalesce(new.details->>'guardian_name','')))=0 or coalesce(new.details->>'guardian_phone','') !~ '^[+0-9 ()-]{7,25}$' or length(trim(coalesce(new.details->>'guardian_relationship','')))=0) then raise exception 'A child requires a verified guardian or guardian contact';end if;
 if cardinality(seen)=0 and (coalesce(new.details->>'guardian_name','')<>'' or coalesce(new.details->>'guardian_phone','')<>'') and (length(trim(coalesce(new.details->>'guardian_name','')))=0 or coalesce(new.details->>'guardian_phone','') !~ '^[+0-9 ()-]{7,25}$') then raise exception 'Enter the guardian name and valid phone together';end if;
 return new;
end $function$;

create policy "Records manager history read" on public.member_change_history for select to authenticated using ((select oasis_private.my_role())='records');
create or replace function oasis_private.guard_records_member_identity() returns trigger language plpgsql set search_path='' as $$
begin
 if current_user='authenticated' and oasis_private.my_role()='records' and new.id is distinct from old.id then raise exception 'Member identity is permanent' using errcode='42501';end if;return new;
end $$;
create trigger zz_guard_records_member_identity before update on public.members for each row execute function oasis_private.guard_records_member_identity();
revoke all on function oasis_private.guard_records_member_identity() from public,anon,authenticated;
