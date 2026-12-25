begin;
alter table oasis_private.connect_notices add column inbox_enabled boolean not null default true, add column push_enabled boolean not null default true, add column manual_batch uuid, add column manual_sender uuid references auth.users(id) on delete set null, add column manual_member_id uuid, add column manual_preview boolean not null default false;
alter table oasis_private.connect_notices drop constraint connect_notices_kind_check;
alter table oasis_private.connect_notices add constraint connect_notices_kind_check check(kind in ('account','profile','welcome','registration','programme','birthday','bbc','unit','test','sermon','manual'));
create index connect_manual_batch_idx on oasis_private.connect_notices(manual_batch,manual_sender) where manual_batch is not null;
create or replace function oasis_private.manual_recipient_ok(uid uuid,mid uuid) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from oasis_private.portal_accounts a join auth.users u on u.id=a.user_id where a.user_id=uid and a.state='approved' and a.contact_opt_in and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false) and a.member_id is not distinct from mid and (mid is null or exists(select 1 from public.members m where m.id=mid)))
$$;
revoke all on function oasis_private.manual_recipient_ok(uuid,uuid) from public,anon,authenticated;
create or replace function oasis_private.manual_message(action text,p jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); r text:=oasis_private.my_role(); ids uuid[]; batch uuid; notify boolean; mail boolean; preview boolean; enabled boolean; title text; msg text; n integer; result jsonb; rec record;
begin
 if u is null or r not in ('owner','membership') or r is null or not oasis_private.mfa_ok() then raise exception 'Membership communications access required' using errcode='42501';end if;
 if p is null or jsonb_typeof(p)<>'object' or length(p::text)>18000 then raise exception 'Invalid request';end if;
 select email_enabled into enabled from oasis_private.connect_settings;
 if action='recipients' then
  return jsonb_build_object('email_enabled',enabled,'recipients',coalesce((select jsonb_agg(to_jsonb(x) order by x.name) from (
   select m.id member_id,a.user_id,m.full_name name,coalesce(a.display_name,'') account_name,coalesce(oasis_private.manual_recipient_ok(a.user_id,m.id),false) eligible,coalesce(a.contact_opt_in,false) consent,coalesce(a.state,'no_account') state,exists(select 1 from oasis_private.connect_push_devices d where d.user_id=a.user_id and d.enabled) device,case when a.user_id is not null then au.email else null end email
   from public.members m left join oasis_private.portal_accounts a on a.member_id=m.id left join auth.users au on au.id=a.user_id
   union all select null,a.user_id,a.display_name,a.display_name,oasis_private.manual_recipient_ok(a.user_id,null),a.contact_opt_in,a.state,exists(select 1 from oasis_private.connect_push_devices d where d.user_id=a.user_id and d.enabled),au.email from oasis_private.portal_accounts a join auth.users au on au.id=a.user_id where a.member_id is null and a.state='approved'
  ) x),'[]'::jsonb));
 elsif action='history' then
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select manual_batch batch,min(n.title) title,min(n.created_at) created_at,count(*) recipients,count(*) filter(where inbox_enabled) inbox_count,count(*) filter(where email_state='sent') email_sent,count(*) filter(where email_state in ('queued','sending')) email_queued,count(*) filter(where email_state in ('failed','skipped')) email_failed,count(*) filter(where email_state<>'not_requested') email_requested,count(*) filter(where exists(select 1 from oasis_private.connect_push_queue q where q.notice_id=n.id and q.state='sent')) push_sent,count(*) filter(where exists(select 1 from oasis_private.connect_push_queue q where q.notice_id=n.id and q.state in ('queued','sending'))) push_queued,count(*) filter(where exists(select 1 from oasis_private.connect_push_queue q where q.notice_id=n.id and q.state in ('skipped','failed')) and not exists(select 1 from oasis_private.connect_push_queue q where q.notice_id=n.id and q.state='sent')) push_failed from oasis_private.connect_notices n where kind='manual' and (r='owner' or manual_sender=u) group by manual_batch order by min(n.created_at) desc limit 50) x),'[]'::jsonb);
 elsif action='details' then
  batch:=(p->>'batch')::uuid;
  return coalesce((select jsonb_agg(jsonb_build_object('name',coalesce(a.display_name,'Account removed'),'email_state',n.email_state,'inbox',n.inbox_enabled,'read',n.read_at is not null,'push_states',coalesce((select jsonb_agg(q.state) from oasis_private.connect_push_queue q where q.notice_id=n.id),'[]')) order by a.display_name) from oasis_private.connect_notices n left join oasis_private.portal_accounts a on a.user_id=n.user_id where n.kind='manual' and n.manual_batch=batch and (r='owner' or n.manual_sender=u)),'[]');
 end if;
 if action not in ('preview','send') then raise exception 'Unknown communication action';end if;
 if jsonb_typeof(p->'recipients') is distinct from 'array' or jsonb_array_length(p->'recipients') not between 1 and 200 then raise exception 'Select 1–200 recipients';end if;
 select array_agg(distinct v::uuid) into ids from jsonb_array_elements_text(p->'recipients') v;
 notify:=coalesce((p->>'notify')::boolean,false);mail:=coalesce((p->>'email')::boolean,false);preview:=coalesce((p->>'preview_on_phone')::boolean,false);
 if not notify and not mail then raise exception 'Select at least one delivery method';end if;
 if mail and not enabled then raise exception 'Automatic email is disabled. Enable the existing email service first.';end if;
 select count(*) into n from oasis_private.portal_accounts a where a.user_id=any(ids) and oasis_private.manual_recipient_ok(a.user_id,a.member_id);
 select jsonb_build_object('selected',cardinality(ids),'eligible',n,'skipped',cardinality(ids)-n,'inbox',case when notify then n else 0 end,'push',case when notify then (select count(*) from oasis_private.portal_accounts a where a.user_id=any(ids) and oasis_private.manual_recipient_ok(a.user_id,a.member_id) and exists(select 1 from oasis_private.connect_push_devices d where d.user_id=a.user_id and d.enabled)) else 0 end,'email',case when mail then n else 0 end) into result;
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
 insert into oasis_private.connect_notices(key,user_id,kind,title,body,email_state,inbox_enabled,push_enabled,manual_batch,manual_sender,manual_member_id,manual_preview)
 select 'manual:'||batch||':'||a.user_id,a.user_id,'manual',title,msg,case when mail then 'queued' else 'not_requested' end,notify,notify,batch,u,a.member_id,notify and preview
 from oasis_private.portal_accounts a where a.user_id=any(ids) and oasis_private.manual_recipient_ok(a.user_id,a.member_id);
 return result||jsonb_build_object('batch',batch);
end $$;
revoke all on function oasis_private.manual_message(text,jsonb) from public,anon,authenticated;
grant execute on function oasis_private.manual_message(text,jsonb) to authenticated;
create or replace function public.oasis_manual_message(action text,payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select oasis_private.manual_message(action,payload)$$;
revoke all on function public.oasis_manual_message(text,jsonb) from public,anon,authenticated;
grant execute on function public.oasis_manual_message(text,jsonb) to authenticated;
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
  return jsonb_build_object('items',coalesce((select jsonb_agg(to_jsonb(z) order by z.created_at desc) from (select id,kind,title,body,created_at,read_at from oasis_private.connect_notices where user_id=u and inbox_enabled order by created_at desc limit 100) z),'[]'),
   'unread',(select count(*) from oasis_private.connect_notices where user_id=u and inbox_enabled and read_at is null),
   'preferences',coalesce((select to_jsonb(q)-'user_id' from oasis_private.connect_preferences q where q.user_id=u),'{"programmes":false,"birthdays":false,"bbc":false}'::jsonb));
 elsif a='mark_read' then
  update oasis_private.connect_notices set read_at=coalesce(read_at,now()) where user_id=u and inbox_enabled and (p->>'id' is null or id=(p->>'id')::uuid);return '{"ok":true}';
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
  if coalesce(r,'') not in ('owner','membership') then raise exception 'Membership staff only' using errcode='42501';end if;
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
end $function$
;
CREATE OR REPLACE FUNCTION oasis_private.push_enqueue()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if new.user_id is not null and new.push_enabled and (new.kind<>'test' or new.key like 'push-test:%') then
  insert into oasis_private.connect_push_queue(notice_id,device_id)
   select new.id,d.id from oasis_private.connect_push_devices d where d.user_id=new.user_id and d.enabled and (new.kind<>'sermon' or d.sermon_alerts) and (not oasis_private.push_is_reminder(new.kind,new.key) or d.reminders or oasis_private.push_email_reminder_allowed(new.user_id,new.kind)) on conflict do nothing;
 end if;return new;
end $function$
;
CREATE OR REPLACE FUNCTION oasis_private.connect_claim(worker text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare cfg oasis_private.connect_settings%rowtype; slots integer; outbox jsonb;
begin
 select * into cfg from oasis_private.connect_settings for update;
 if worker is null or worker<>cfg.worker_token then raise exception 'Worker denied' using errcode='42501';end if;
 -- Reclaim interrupted leases; Resend idempotency key is stable for every notice.
 update oasis_private.connect_notices set email_state=case when tries>=3 then 'failed' else 'queued' end
 where email_state='sending' and last_attempt_at<now()-interval '15 minutes';
 slots:=least(8,60-(select count(*) from oasis_private.connect_attempts where attempted_at>=date_trunc('day',now())),1800-(select count(*) from oasis_private.connect_attempts where attempted_at>=date_trunc('month',now())));
 if slots<=0 then return '[]';end if;
 -- Skip revoked opt-ins/links, but retain in-app notices.
 update oasis_private.connect_notices n set email_state='skipped' where n.email_state='queued' and
 ((n.kind in ('birthday','programme') or (n.kind='bbc' and n.key like 'bbc-reminder:%')) and not exists(
  select 1 from oasis_private.portal_accounts a join oasis_private.connect_preferences f on f.user_id=a.user_id where a.user_id=n.user_id and a.state<>'declined' and a.contact_opt_in
  and case n.kind when 'birthday' then f.birthdays when 'programme' then f.programmes else f.bbc end
 )) or (n.email_state='queued' and n.kind='welcome' and not exists(select 1 from public.submissions s where s.id=n.visitor_id and s.data->>'follow_up'='Yes'));
 update oasis_private.connect_notices n set email_state='skipped' where n.kind='manual' and n.email_state='queued' and not oasis_private.manual_recipient_ok(n.user_id,n.manual_member_id);
 with picked as (
  select n.id,coalesce(a.email,s.data->>'email') recipient from oasis_private.connect_notices n
  left join auth.users a on a.id=n.user_id and a.email_confirmed_at is not null
  left join public.submissions s on s.id=n.visitor_id
  where n.email_state='queued' and n.due_at<=now() and n.created_at>=now()-interval '48 hours' and (cfg.email_enabled or n.kind='test') and n.tries<3
    and coalesce(a.email,s.data->>'email','') ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
  order by case when n.kind='test' then 0 else 1 end,n.created_at limit slots for update of n skip locked
 ), claimed as (
  update oasis_private.connect_notices n set email_state='sending',tries=n.tries+1,last_attempt_at=now() from picked p where n.id=p.id
  returning n.id,n.title,n.body,n.tries,p.recipient
 ), ledger as (insert into oasis_private.connect_attempts(notice_id) select id from claimed returning id)
 select coalesce(jsonb_agg(to_jsonb(c)),'[]') into outbox from claimed c;
 return outbox;
end $function$
;
CREATE OR REPLACE FUNCTION oasis_private.push_worker(worker text, a text, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare outbox jsonb; id_value uuid; state_value text; d_id uuid; episode jsonb; episode_id text; episode_title text; published timestamptz; initialized boolean;
begin
 if not exists(select 1 from oasis_private.connect_settings where worker_token=worker) then raise exception 'Worker denied' using errcode='42501';end if;
 if a='keys' then
  if p?'public_key' and p?'private_jwk' then insert into oasis_private.connect_push_keys(public_key,private_jwk) values(p->>'public_key',p->'private_jwk') on conflict(id) do nothing;end if;
  return coalesce((select jsonb_build_object('public_key',public_key,'private_jwk',private_jwk) from oasis_private.connect_push_keys),'null'::jsonb);
 elsif a='sermon_poll' then
  update oasis_private.connect_sermon_state set last_poll=now() where id and (last_poll is null or last_poll<now()-interval '55 minutes');
  return jsonb_build_object('poll',found);
 elsif a='sermon_ingest' then
  if jsonb_typeof(p->'episodes') is distinct from 'array' or jsonb_array_length(p->'episodes') not between 1 and 50 then raise exception 'Invalid sermon feed';end if;
  select baseline_ready into initialized from oasis_private.connect_sermon_state where id for update;
  for episode in select value from jsonb_array_elements(p->'episodes') loop
   episode_id:=episode->>'id';episode_title:=left(trim(episode->>'title'),160);published:=(episode->>'published')::timestamptz;
   if not coalesce(episode_id ~ '^[0-9a-f]{64}$' and length(episode_title)>0 and published is not null,false) then continue;end if;
   insert into oasis_private.connect_sermon_seen(id,published) values(episode_id,published) on conflict do nothing;
   if found and initialized and published between now()-interval '48 hours' and now()+interval '15 minutes' then
    perform oasis_private.connect_notice('sermon:'||episode_id||':'||a.user_id,a.user_id,null,'sermon','New sermon on My Oasis',episode_title,false)
    from oasis_private.portal_accounts a where a.state<>'declined' and exists(select 1 from oasis_private.connect_push_devices d where d.user_id=a.user_id and d.enabled and d.sermon_alerts);
   end if;
  end loop;
  update oasis_private.connect_sermon_state set baseline_ready=true where id;
  return '{"ok":true}';
 elsif a='claim' then
  update oasis_private.connect_push_queue q set state='skipped' where q.state in ('queued','sending') and (q.created_at<now()-interval '24 hours' or not exists(select 1 from oasis_private.connect_push_devices d join oasis_private.portal_accounts a on a.user_id=d.user_id and a.state<>'declined' join oasis_private.connect_notices n on n.id=q.notice_id where d.id=q.device_id and d.enabled and n.push_enabled and (n.kind<>'manual' or oasis_private.manual_recipient_ok(n.user_id,n.manual_member_id)) and (n.kind<>'sermon' or d.sermon_alerts) and
    (not oasis_private.push_is_reminder(n.kind,n.key) or d.reminders or oasis_private.push_email_reminder_allowed(n.user_id,n.kind))));
  update oasis_private.connect_push_queue set state=case when tries>=3 then 'failed' else 'queued' end where state='sending' and last_attempt_at<now()-interval '15 minutes';
  with picked as (select q.id,d.endpoint,d.p256dh,d.auth_secret,
   case when d.previews and (n.kind in ('birthday','programme','registration','sermon','welcome') or (n.kind='manual' and n.manual_preview) or (n.kind='test' and n.key like 'push-test:%') or (n.kind='bbc' and n.key like 'bbc-reminder:%')) then n.title else null end as title,
   case when d.previews and (n.kind in ('birthday','programme','registration','sermon','welcome') or (n.kind='test' and n.key like 'push-test:%') or (n.kind='bbc' and n.key like 'bbc-reminder:%')) then n.body else null end as body,
   case when n.kind='sermon' then 'media' else 'notifications' end as destination
   from oasis_private.connect_push_queue q join oasis_private.connect_push_devices d on d.id=q.device_id join oasis_private.connect_notices n on n.id=q.notice_id
   where q.state='queued' and q.tries<3 and d.enabled and (q.last_attempt_at is null or q.last_attempt_at<now()-interval '15 minutes') order by q.created_at limit 12 for update of q skip locked),
  claimed as (update oasis_private.connect_push_queue q set state='sending',tries=q.tries+1,last_attempt_at=now() from picked p where q.id=p.id returning q.id,q.tries,p.endpoint,p.p256dh,p.auth_secret,p.title,p.body,p.destination)
  select coalesce(jsonb_agg(to_jsonb(c)),'[]') into outbox from claimed c;return outbox;
 elsif a='finish' then
  id_value:=(p->>'id')::uuid;state_value:=p->>'state';
  if state_value not in ('sent','gone','retry','failed') then raise exception 'Invalid delivery result';end if;
  update oasis_private.connect_push_queue set state=case when state_value='sent' then 'sent' when state_value='retry' and tries<3 then 'queued' else 'failed' end
  where id=id_value and state='sending' and tries=(p->>'attempt')::int returning device_id into d_id;
  if state_value='gone' and d_id is not null then update oasis_private.connect_push_devices set enabled=false,p256dh=null,auth_secret=null,previews=false,sermon_alerts=false,reminders=false where id=d_id;end if;
  return '{"ok":true}';
 end if;raise exception 'Worker action unavailable';
end $function$
;
commit;
