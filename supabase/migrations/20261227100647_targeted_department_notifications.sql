create or replace function oasis_private.unit_notice_recipient_ok(uid uuid,k text)
returns boolean language plpgsql stable security definer set search_path='' as $$
declare item uuid; dep text;
begin
 if uid is null or split_part(k,3) is distinct from uid::text or split_part(k,2) !~ '^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$' then return false;end if;
 item:=split_part(k,2)::uuid;
 if split_part(k,1)='unit-meeting' then select unit_slug into dep from oasis_private.connect_unit_events where id=item;
 elsif split_part(k,1)='unit' then select unit_slug into dep from oasis_private.connect_unit_announcements where id=item;
 else return false;end if;
 if dep is null or not exists(select 1 from public.content where kind='ministry' and slug=dep and published) then return false;end if;
 return exists(select 1 from oasis_private.portal_accounts a join auth.users au on au.id=a.user_id where a.user_id=uid and a.state='approved' and a.member_id is not null and au.email_confirmed_at is not null and not coalesce(au.is_anonymous,false) and
 (exists(select 1 from oasis_private.ops_units z where z.member_id=a.member_id and z.unit_slug=dep and z.status='active')
 or exists(select 1 from oasis_private.ops_unit_leaders l where l.user_id=uid and l.unit_slug=dep)));
end $$;
revoke all on function oasis_private.unit_notice_recipient_ok(uuid,text) from public,anon,authenticated;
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
end $function$
;
CREATE OR REPLACE FUNCTION oasis_private.push_worker(worker text, a text, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare outbox jsonb; id_value uuid; state_value text; d_id uuid; episode jsonb; episode_id text; episode_title text; published timestamptz; initialized boolean; active_live jsonb; was_new boolean; current_videos jsonb; live_state jsonb;
begin
 if not exists(select 1 from oasis_private.connect_settings where worker_token=worker) then raise exception 'Worker denied' using errcode='42501';end if;
 if a='keys' then
  if p?'public_key' and p?'private_jwk' then insert into oasis_private.connect_push_keys(public_key,private_jwk) values(p->>'public_key',p->'private_jwk') on conflict(id) do nothing;end if;
  return coalesce((select jsonb_build_object('public_key',public_key,'private_jwk',private_jwk) from oasis_private.connect_push_keys),'null'::jsonb);
 elsif a='sermon_poll' then
  update oasis_private.connect_sermon_state set last_poll=now() where id and (last_poll is null or last_poll<now()-interval '2 minutes 45 seconds');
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
    from oasis_private.portal_accounts a where a.state<>'declined';
   end if;
  end loop;
  update oasis_private.connect_sermon_state set baseline_ready=true where id;
  return '{"ok":true}';
 elsif a='media_podcast_status' then
  update public.oasis_media_status set podcast_attempt_at=now(),podcast_ok=coalesce((p->>'ok')::boolean,false),podcast_checked_at=case when coalesce((p->>'ok')::boolean,false) then now() else podcast_checked_at end where id;
  return '{"ok":true}';
 elsif a='media_ingest' then
  if jsonb_typeof(p->'videos') is distinct from 'array' or jsonb_array_length(p->'videos')>100 then raise exception 'Invalid video metadata';end if;
  select videos,live into current_videos,live_state from public.oasis_media_status where id for update;
  initialized:=jsonb_array_length(current_videos)>0;
  active_live:=p->'live';
  for episode in select value from jsonb_array_elements(p->'videos') loop
   episode_id:=episode->>'id'; episode_title:=left(trim(episode->>'title'),220);
   if not coalesce(episode_id ~ '^[A-Za-z0-9_-]{11}$' and length(episode_title)>0 and (episode->>'source') in ('streams','videos'),false) then continue;end if;
   begin published:=(episode->>'published')::timestamptz; exception when others then continue;end;
   if published is null or published>now()+interval '15 minutes' then continue;end if;
   insert into oasis_private.connect_video_seen(id) values(episode_id) on conflict do nothing;
   was_new:=found;
   if was_new and initialized and published>=now()-interval '48 hours' and not coalesce((episode->>'live')::boolean,false) and episode_id is distinct from active_live->>'id' then
    perform oasis_private.connect_notice('video:'||episode_id||':'||a.user_id,a.user_id,null,'sermon','New video sermon or service',episode_title,false) from oasis_private.portal_accounts a where a.state<>'declined';
   end if;
   current_videos:=(select coalesce(jsonb_agg(v),'[]'::jsonb) from jsonb_array_elements(current_videos) v where v->>'videoId'<>episode_id) ||
    jsonb_build_array(jsonb_build_object('videoId',episode_id,'title',episode_title,'published',published,'source','youtube-live','channelSource',episode->>'source','age',left(coalesce(episode->>'age',''),60)));
  end loop;
  if active_live->>'status'='live' and coalesce(active_live->>'id' ~ '^[A-Za-z0-9_-]{11}$' and length(trim(active_live->>'title'))>0,false) then
   episode_id:=active_live->>'id';episode_title:=left(trim(active_live->>'title'),220);
   insert into oasis_private.connect_video_seen(id,live_notified) values(episode_id,true) on conflict(id) do update set live_notified=true where not oasis_private.connect_video_seen.live_notified;
   if found then
    perform oasis_private.connect_notice('live-video:'||episode_id||':'||a.user_id,a.user_id,null,'sermon','Oasis is live!',episode_title,false) from oasis_private.portal_accounts a where a.state<>'declined';
   end if;
   live_state:=jsonb_build_object('status','live','videoId',episode_id,'title',episode_title,'embeddable',coalesce((active_live->>'embeddable')::boolean,true),'checked_at',now());
  elsif active_live->>'status'='offline' then
   live_state:=jsonb_build_object('status','offline','checked_at',now());
  end if;
  update public.oasis_media_status set videos=(select coalesce(jsonb_agg(v order by (v->>'published')::timestamptz desc),'[]'::jsonb) from (select v from jsonb_array_elements(current_videos) v order by (v->>'published')::timestamptz desc limit 150) t),live=live_state,attempt_at=now(),streams_ok=coalesce((p->>'streams_ok')::boolean,false),uploads_ok=coalesce((p->>'uploads_ok')::boolean,false),video_checked_at=case when coalesce((p->>'streams_ok')::boolean,false) or coalesce((p->>'uploads_ok')::boolean,false) then now() else video_checked_at end where id;
  if coalesce((p->>'streams_ok')::boolean,false) or coalesce((p->>'uploads_ok')::boolean,false) then update oasis_private.connect_video_state set last_success=now(),baseline_ready=true where id;end if;
  return '{"ok":true}';
 elsif a='video_ingest' then
  if jsonb_typeof(p->'episodes') is distinct from 'array' or jsonb_array_length(p->'episodes') not between 1 and 50 then raise exception 'Invalid video feed';end if;
  select baseline_ready into initialized from oasis_private.connect_video_state where id for update;
  for episode in select value from jsonb_array_elements(p->'episodes') loop
   episode_id:=episode->>'id';episode_title:=left(trim(episode->>'title'),160);
   if not coalesce(episode_id ~ '^[A-Za-z0-9_-]{11}$' and length(episode_title)>0,false) then continue;end if;
   insert into oasis_private.connect_video_seen(id) values(episode_id) on conflict do nothing;
   if found and initialized then
    perform oasis_private.connect_notice('video:'||episode_id||':'||a.user_id,a.user_id,null,'sermon','New video sermon or service',episode_title,false)
    from oasis_private.portal_accounts a where a.state<>'declined' and exists(select 1 from oasis_private.connect_push_devices d where d.user_id=a.user_id and d.enabled);
   end if;
  end loop;
  update oasis_private.connect_video_state set baseline_ready=true,last_success=now() where id;
  return '{"ok":true}';
 elsif a='claim' then
  update oasis_private.connect_push_queue q set state='skipped' where q.state in ('queued','sending') and (q.created_at<now()-interval '24 hours' or not exists(select 1 from oasis_private.connect_push_devices d join oasis_private.portal_accounts a on a.user_id=d.user_id and a.state<>'declined' join oasis_private.connect_notices n on n.id=q.notice_id where d.id=q.device_id and d.enabled and n.push_enabled and (n.kind<>'manual' or oasis_private.manual_recipient_ok(n.user_id,n.manual_member_id)) and (n.kind<>'sermon' or d.sermon_alerts) and (n.kind<>'unit' or oasis_private.unit_notice_recipient_ok(n.user_id,n.key)) and
    (not oasis_private.push_is_reminder(n.kind,n.key) or d.reminders or oasis_private.push_email_reminder_allowed(n.user_id,n.kind))));
  update oasis_private.connect_push_queue set state=case when tries>=3 then 'failed' else 'queued' end where state='sending' and last_attempt_at<now()-interval '15 minutes';
  with picked as (select q.id,d.endpoint,d.p256dh,d.auth_secret,
   case when d.previews and n.kind='unit' then n.title when d.previews and (n.kind in ('birthday','programme','registration','sermon','welcome') or (n.kind='manual' and n.manual_preview) or (n.kind='test' and n.key like 'push-test:%') or (n.kind='bbc' and n.key like 'bbc-reminder:%')) then n.title else null end as title,
   case when d.previews and n.kind='unit' then 'Open My Oasis to read the department update.' when d.previews and (n.kind in ('birthday','programme','registration','sermon','welcome') or (n.kind='manual' and n.manual_preview) or (n.kind='test' and n.key like 'push-test:%') or (n.kind='bbc' and n.key like 'bbc-reminder:%')) then n.body else null end as body,
   case when n.kind='sermon' then 'media' else 'notifications' end as destination
   from oasis_private.connect_push_queue q join oasis_private.connect_push_devices d on d.id=q.device_id join oasis_private.connect_notices n on n.id=q.notice_id
   where q.state='queued' and n.due_at<=now() and q.tries<3 and d.enabled and (n.kind<>'unit' or oasis_private.unit_notice_recipient_ok(n.user_id,n.key)) and (q.last_attempt_at is null or q.last_attempt_at<now()-interval '15 minutes') order by q.created_at limit 12 for update of q skip locked),
  claimed as (update oasis_private.connect_push_queue q set state='sending',tries=q.tries+1,last_attempt_at=now() from picked p where q.id=p.id returning q.id,q.tries,p.endpoint,p.p256dh,p.auth_secret,p.title,p.body,p.destination)
  select coalesce(jsonb_agg(to_jsonb(c)),'[]') into outbox from claimed c;return outbox;
 elsif a='finish' then
  id_value:=(p->>'id')::uuid;state_value:=p->>'state';
  if state_value not in ('sent','gone','retry','failed') then raise exception 'Invalid delivery result';end if;
  update oasis_private.connect_push_queue set delivery_mode=case when p->>'mode' in ('preview','private','missing_keys','encryption_failed') then p->>'mode' else delivery_mode end,state=case when state_value='sent' then 'sent' when state_value='retry' and tries<3 then 'queued' else 'failed' end
  where id=id_value and state='sending' and tries=(p->>'attempt')::int returning device_id into d_id;
  if state_value='gone' and d_id is not null then update oasis_private.connect_push_devices set enabled=false,p256dh=null,auth_secret=null,previews=false,sermon_alerts=false,reminders=false where id=d_id;end if;
  return '{"ok":true}';
 end if;raise exception 'Worker action unavailable';
end $function$
;
notify pgrst,'reload schema';