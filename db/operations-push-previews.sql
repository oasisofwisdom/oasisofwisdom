-- Rich, encrypted push previews; private notices stay generic. Existing devices default to private.
begin;
alter table oasis_private.connect_push_devices add column p256dh text check(p256dh is null or p256dh ~ '^B[A-Za-z0-9_-]{86}$'), add column auth_secret text check(auth_secret is null or auth_secret ~ '^[A-Za-z0-9_-]{22}$'), add column previews boolean not null default false, add column sermon_alerts boolean not null default false;
alter table oasis_private.connect_notices drop constraint connect_notices_kind_check;
alter table oasis_private.connect_notices add constraint connect_notices_kind_check check(kind in ('account','profile','welcome','registration','programme','birthday','bbc','unit','test','sermon'));
create table oasis_private.connect_sermon_state(id boolean primary key default true check(id),last_poll timestamptz,baseline_ready boolean not null default false);
insert into oasis_private.connect_sermon_state(id) values(true);
create table oasis_private.connect_sermon_seen(id text primary key check(id ~ '^[0-9a-f]{64}$'),published timestamptz not null);
alter table oasis_private.connect_sermon_state enable row level security;
alter table oasis_private.connect_sermon_seen enable row level security;
revoke all on oasis_private.connect_sermon_state,oasis_private.connect_sermon_seen from public,anon,authenticated;
create or replace function oasis_private.push_portal(a text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); ep text:=p->>'endpoint'; pub text:=p->>'p256dh'; secret text:=p->>'auth';
begin
 if u is null or not oasis_private.mfa_ok() or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null) or not exists(select 1 from oasis_private.portal_accounts where user_id=u and state<>'declined') then raise exception 'Verified portal account required' using errcode='42501';end if;
 if a='config' then return jsonb_build_object('public_key',(select public_key from oasis_private.connect_push_keys),'enabled',exists(select 1 from oasis_private.connect_push_devices where user_id=u and endpoint=ep and enabled),'previews',coalesce((select previews from oasis_private.connect_push_devices where user_id=u and endpoint=ep and enabled),false),'sermons',coalesce((select sermon_alerts from oasis_private.connect_push_devices where user_id=u and endpoint=ep and enabled),false));
 elsif a='subscribe' then
  if not coalesce(oasis_private.push_endpoint_ok(ep),false) then raise exception 'This push provider is not supported';end if;
  if not exists(select 1 from oasis_private.connect_push_keys) then raise exception 'Device notifications are not ready. Try again later.';end if;
  if exists(select 1 from oasis_private.connect_push_devices where endpoint=ep and user_id<>u) then raise exception 'Unsubscribe this device from its previous account first';end if;
  if (select count(*) from oasis_private.connect_push_devices where user_id=u and enabled)>=5 and not exists(select 1 from oasis_private.connect_push_devices where endpoint=ep and user_id=u and enabled) then raise exception 'Maximum five active devices';end if;
  if (pub is not null or secret is not null) and not coalesce(pub ~ '^B[A-Za-z0-9_-]{86}$' and secret ~ '^[A-Za-z0-9_-]{22}$',false) then raise exception 'Invalid device security keys';end if;
  insert into oasis_private.connect_push_devices(user_id,endpoint,p256dh,auth_secret) values(u,ep,pub,secret) on conflict(endpoint) do update set enabled=true,p256dh=coalesce(excluded.p256dh,connect_push_devices.p256dh),auth_secret=coalesce(excluded.auth_secret,connect_push_devices.auth_secret) where connect_push_devices.user_id=u;
  return '{"ok":true}';
 elsif a='preferences' then
  if not coalesce(pub ~ '^B[A-Za-z0-9_-]{86}$' and secret ~ '^[A-Za-z0-9_-]{22}$',false) then raise exception 'Invalid device security keys';end if;
  update oasis_private.connect_push_devices set p256dh=pub,auth_secret=secret,previews=coalesce((p->>'previews')::boolean,previews),sermon_alerts=coalesce((p->>'sermons')::boolean,sermon_alerts) where user_id=u and endpoint=ep and enabled;
  if not found then raise exception 'Enable device notifications first';end if;
  return '{"ok":true}';
 elsif a='unsubscribe' then
  update oasis_private.connect_push_devices set enabled=false,previews=false,sermon_alerts=false,p256dh=null,auth_secret=null where user_id=u and endpoint=ep;return '{"ok":true}';
 elsif a='test' then
  if not exists(select 1 from oasis_private.connect_push_devices where user_id=u and endpoint=ep and enabled) then raise exception 'Enable device notifications first';end if;
  if exists(select 1 from oasis_private.connect_notices where user_id=u and key like 'push-test:%' and created_at>now()-interval '5 minutes') then raise exception 'Wait five minutes between tests';end if;
  perform oasis_private.connect_notice('push-test:'||gen_random_uuid(),u,null,'test','Device notification test','Your My Oasis device notifications are working. God bless you!',false);
  return '{"ok":true}';
 end if;raise exception 'Action unavailable' using errcode='42501';
end $$;
create or replace function oasis_private.push_worker(worker text,a text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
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
  update oasis_private.connect_push_queue q set state='skipped' where q.state in ('queued','sending') and (q.created_at<now()-interval '24 hours' or not exists(select 1 from oasis_private.connect_push_devices d join oasis_private.portal_accounts a on a.user_id=d.user_id and a.state<>'declined' join oasis_private.connect_notices n on n.id=q.notice_id where d.id=q.device_id and d.enabled and (n.kind<>'sermon' or d.sermon_alerts)));
  update oasis_private.connect_push_queue set state=case when tries>=3 then 'failed' else 'queued' end where state='sending' and last_attempt_at<now()-interval '15 minutes';
  with picked as (select q.id,d.endpoint,d.p256dh,d.auth_secret,
   case when d.previews and (n.kind in ('birthday','programme','registration','sermon','welcome') or (n.kind='test' and n.key like 'push-test:%') or (n.kind='bbc' and n.key like 'bbc-reminder:%')) then n.title else null end as title,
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
  if state_value='gone' and d_id is not null then update oasis_private.connect_push_devices set enabled=false,p256dh=null,auth_secret=null,previews=false,sermon_alerts=false where id=d_id;end if;
  return '{"ok":true}';
 end if;raise exception 'Worker action unavailable';
end $$;
create or replace function oasis_private.push_enqueue() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.user_id is not null and (new.kind<>'test' or new.key like 'push-test:%') then
  insert into oasis_private.connect_push_queue(notice_id,device_id)
   select new.id,d.id from oasis_private.connect_push_devices d where d.user_id=new.user_id and d.enabled and (new.kind<>'sermon' or d.sermon_alerts) on conflict do nothing;
 end if;return new;
end $$;
create or replace function oasis_private.connect_tick() returns void language plpgsql security definer set search_path='' as $$
declare cfg oasis_private.connect_settings%rowtype;
begin
 perform oasis_private.connect_prepare();
 select * into cfg from oasis_private.connect_settings;
 if exists(select 1 from oasis_private.connect_notices n where n.email_state in ('queued','sending') and n.due_at<=now() and n.created_at>=now()-interval '48 hours' and (cfg.email_enabled or n.kind='test')) then
  perform net.http_post(url:='https://tltsqzyrznlbeblruxno.supabase.co/functions/v1/oasis-notifications',headers:=jsonb_build_object('Content-Type','application/json','x-oasis-worker',cfg.worker_token),body:='{}'::jsonb,timeout_milliseconds:=10000);
 end if;
 if not exists(select 1 from oasis_private.connect_push_keys) or exists(select 1 from oasis_private.connect_push_queue where state in ('queued','sending') and created_at>=now()-interval '24 hours') or exists(select 1 from oasis_private.connect_sermon_state where last_poll is null or last_poll<now()-interval '55 minutes') then
  perform net.http_post(url:='https://tltsqzyrznlbeblruxno.supabase.co/functions/v1/oasis-device-push',headers:=jsonb_build_object('Content-Type','application/json','x-oasis-worker',cfg.worker_token),body:='{}'::jsonb,timeout_milliseconds:=10000);
 end if;
end $$;
commit;
