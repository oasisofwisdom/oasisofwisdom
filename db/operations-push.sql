-- Optional, payload-free Web Push. Only a signed-in member can opt in a device.
begin;
create table oasis_private.connect_push_keys(
 id boolean primary key default true check(id), public_key text not null check(length(public_key)=87),
 private_jwk jsonb not null check(jsonb_typeof(private_jwk)='object')
);
create table oasis_private.connect_push_devices(
 id uuid primary key default gen_random_uuid(), user_id uuid not null references auth.users(id) on delete cascade,
 endpoint text not null unique check(length(endpoint) between 30 and 3000), enabled boolean not null default true,
 created_at timestamptz not null default now()
);
create index connect_push_user on oasis_private.connect_push_devices(user_id) where enabled;
create table oasis_private.connect_push_queue(
 id uuid primary key default gen_random_uuid(), notice_id uuid not null references oasis_private.connect_notices(id) on delete cascade,
 device_id uuid not null references oasis_private.connect_push_devices(id) on delete cascade,
 state text not null default 'queued' check(state in ('queued','sending','sent','failed','skipped')),
 tries int not null default 0, last_attempt_at timestamptz,created_at timestamptz not null default now(), unique(notice_id,device_id)
);
create index connect_push_pending on oasis_private.connect_push_queue(created_at) where state in ('queued','sending');
do $$ declare t text;
begin
 foreach t in array array['connect_push_keys','connect_push_devices','connect_push_queue'] loop
  execute format('alter table oasis_private.%I enable row level security',t);
  execute format('revoke all on table oasis_private.%I from public,anon,authenticated',t);
  execute format('create policy "No direct client access" on oasis_private.%I for all to anon,authenticated using (false) with check (false)',t);
 end loop;
end $$;
create function oasis_private.push_endpoint_ok(v text) returns boolean language sql immutable set search_path='' as $$
 select length(v) between 30 and 3000 and v ~ '^https://(fcm\.googleapis\.com|([a-z0-9-]+\.)*push\.services\.mozilla\.com|([a-z0-9-]+\.)*push\.apple\.com|([a-z0-9-]+\.)*notify\.windows\.com|([a-z0-9-]+\.)*wns\.windows\.com)/[^[:space:]#]+$'
$$;
revoke all on function oasis_private.push_endpoint_ok(text) from public,anon,authenticated;
create function oasis_private.push_enqueue() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.user_id is not null then
  insert into oasis_private.connect_push_queue(notice_id,device_id)
   select new.id,d.id from oasis_private.connect_push_devices d where d.user_id=new.user_id and d.enabled on conflict do nothing;
 end if;return new;
end $$;
revoke all on function oasis_private.push_enqueue() from public,anon,authenticated;
create trigger connect_push_enqueue after insert on oasis_private.connect_notices for each row execute function oasis_private.push_enqueue();

create function oasis_private.push_portal(a text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); ep text:=p->>'endpoint';
begin
 if u is null or not oasis_private.mfa_ok() or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null) or not exists(select 1 from oasis_private.portal_accounts where user_id=u and state<>'declined') then raise exception 'Verified portal account required' using errcode='42501';end if;
 if a='config' then return jsonb_build_object('public_key',(select public_key from oasis_private.connect_push_keys),'enabled',exists(select 1 from oasis_private.connect_push_devices where user_id=u and endpoint=ep and enabled));
 elsif a='subscribe' then
  if not coalesce(oasis_private.push_endpoint_ok(ep),false) then raise exception 'This push provider is not supported';end if;
  if not exists(select 1 from oasis_private.connect_push_keys) then raise exception 'Device notifications are not ready. Try again later.';end if;
  if exists(select 1 from oasis_private.connect_push_devices where endpoint=ep and user_id<>u) then raise exception 'Unsubscribe this device from its previous account first';end if;
  if (select count(*) from oasis_private.connect_push_devices where user_id=u and enabled)>=5 and not exists(select 1 from oasis_private.connect_push_devices where endpoint=ep and user_id=u and enabled) then raise exception 'Maximum five active devices';end if;
  insert into oasis_private.connect_push_devices(user_id,endpoint) values(u,ep) on conflict(endpoint) do update set enabled=true where connect_push_devices.user_id=u;
  return '{"ok":true}';
 elsif a='unsubscribe' then
  update oasis_private.connect_push_devices set enabled=false where user_id=u and endpoint=ep;return '{"ok":true}';
 elsif a='test' then
  if not exists(select 1 from oasis_private.connect_push_devices where user_id=u and endpoint=ep and enabled) then raise exception 'Enable device notifications first';end if;
  if exists(select 1 from oasis_private.connect_notices where user_id=u and key like 'push-test:%' and created_at>now()-interval '5 minutes') then raise exception 'Wait five minutes between tests';end if;
  perform oasis_private.connect_notice('push-test:'||gen_random_uuid(),u,null,'test','Device notification test','This is a generic test notification from My Oasis.',false);
  return '{"ok":true}';
 end if;raise exception 'Action unavailable' using errcode='42501';
end $$;
revoke all on function oasis_private.push_portal(text,jsonb) from public,anon,authenticated;
grant execute on function oasis_private.push_portal(text,jsonb) to authenticated;
create function public.oasis_push(action text,payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select oasis_private.push_portal(action,payload)$$;
revoke all on function public.oasis_push(text,jsonb) from public,anon,authenticated;
grant execute on function public.oasis_push(text,jsonb) to authenticated;

create function oasis_private.push_worker(worker text,a text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare outbox jsonb; id_value uuid; state_value text; d_id uuid;
begin
 if not exists(select 1 from oasis_private.connect_settings where worker_token=worker) then raise exception 'Worker denied' using errcode='42501';end if;
 if a='keys' then
  if p?'public_key' and p?'private_jwk' then insert into oasis_private.connect_push_keys(public_key,private_jwk) values(p->>'public_key',p->'private_jwk') on conflict(id) do nothing;end if;
  return coalesce((select jsonb_build_object('public_key',public_key,'private_jwk',private_jwk) from oasis_private.connect_push_keys),'null'::jsonb);
 elsif a='claim' then
  update oasis_private.connect_push_queue q set state='skipped' where q.state in ('queued','sending') and (q.created_at<now()-interval '24 hours' or not exists(select 1 from oasis_private.connect_push_devices d join oasis_private.portal_accounts a on a.user_id=d.user_id and a.state<>'declined' where d.id=q.device_id and d.enabled));
  update oasis_private.connect_push_queue set state=case when tries>=3 then 'failed' else 'queued' end where state='sending' and last_attempt_at<now()-interval '15 minutes';
  with picked as (select q.id,d.endpoint from oasis_private.connect_push_queue q join oasis_private.connect_push_devices d on d.id=q.device_id
   where q.state='queued' and q.tries<3 and d.enabled and (q.last_attempt_at is null or q.last_attempt_at<now()-interval '15 minutes') order by q.created_at limit 12 for update of q skip locked),
  claimed as (update oasis_private.connect_push_queue q set state='sending',tries=q.tries+1,last_attempt_at=now() from picked p where q.id=p.id returning q.id,q.tries,p.endpoint)
  select coalesce(jsonb_agg(to_jsonb(c)),'[]') into outbox from claimed c;return outbox;
 elsif a='finish' then
  id_value:=(p->>'id')::uuid;state_value:=p->>'state';
  if state_value not in ('sent','gone','retry','failed') then raise exception 'Invalid delivery result';end if;
  update oasis_private.connect_push_queue set state=case when state_value='sent' then 'sent' when state_value='retry' and tries<3 then 'queued' else 'failed' end
  where id=id_value and state='sending' and tries=(p->>'attempt')::int returning device_id into d_id;
  if state_value='gone' and d_id is not null then update oasis_private.connect_push_devices set enabled=false where id=d_id;end if;
  return '{"ok":true}';
 end if;raise exception 'Worker action unavailable';
end $$;
revoke all on function oasis_private.push_worker(text,text,jsonb) from public,anon,authenticated;
grant execute on function oasis_private.push_worker(text,text,jsonb) to service_role;
create function public.oasis_push_worker(worker text,action text,payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select oasis_private.push_worker(worker,action,payload)$$;
revoke all on function public.oasis_push_worker(text,text,jsonb) from public,anon,authenticated;
grant execute on function public.oasis_push_worker(text,text,jsonb) to service_role;

create or replace function oasis_private.connect_tick() returns void language plpgsql security definer set search_path='' as $$
declare cfg oasis_private.connect_settings%rowtype;
begin
 perform oasis_private.connect_prepare();
 select * into cfg from oasis_private.connect_settings;
 if exists(select 1 from oasis_private.connect_notices n where n.email_state in ('queued','sending') and n.due_at<=now() and n.created_at>=now()-interval '48 hours' and (cfg.email_enabled or n.kind='test')) then
  perform net.http_post(url:='https://tltsqzyrznlbeblruxno.supabase.co/functions/v1/oasis-notifications',headers:=jsonb_build_object('Content-Type','application/json','x-oasis-worker',cfg.worker_token),body:='{}'::jsonb,timeout_milliseconds:=10000);
 end if;
 if not exists(select 1 from oasis_private.connect_push_keys) or exists(select 1 from oasis_private.connect_push_queue where state in ('queued','sending') and created_at>=now()-interval '24 hours') then
  perform net.http_post(url:='https://tltsqzyrznlbeblruxno.supabase.co/functions/v1/oasis-device-push',headers:=jsonb_build_object('Content-Type','application/json','x-oasis-worker',cfg.worker_token),body:='{}'::jsonb,timeout_milliseconds:=10000);
 end if;
end $$;
commit;
