-- Separate Android device registry. No browser endpoint or VAPID settings are changed.
create table if not exists oasis_private.native_push_devices (
 token text primary key check(length(token) between 30 and 4096),
 user_id uuid not null references auth.users(id) on delete cascade,
 enabled boolean not null default true, previews boolean not null default false,
 registered_at timestamptz not null default now(), last_seen_at timestamptz not null default now()
);
create index if not exists native_push_device_user on oasis_private.native_push_devices(user_id,enabled);
create table if not exists oasis_private.native_push_queue (
 id uuid primary key default gen_random_uuid(),
 notice_id uuid not null references oasis_private.connect_notices(id) on delete cascade,
 token text not null references oasis_private.native_push_devices(token) on delete cascade,
 recipient uuid not null references auth.users(id) on delete cascade,
 state text not null default 'queued' check(state in ('queued','sending','sent','failed','skipped')),
 tries integer not null default 0, attempted_at timestamptz,
 created_at timestamptz not null default now(), unique(notice_id,token)
);
create index if not exists native_push_queue_state on oasis_private.native_push_queue(state,created_at);
create table if not exists oasis_private.native_push_health (
 id boolean primary key default true check(id), ready_at timestamptz
);
alter table oasis_private.native_push_devices enable row level security;
alter table oasis_private.native_push_queue enable row level security;
alter table oasis_private.native_push_health enable row level security;
revoke all on oasis_private.native_push_devices,oasis_private.native_push_queue,oasis_private.native_push_health from public,anon,authenticated;
create or replace function oasis_private.native_push_portal(a text,p jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); t text:=p->>'token';
begin
 if u is null or not oasis_private.mfa_ok() or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null and not coalesce(is_anonymous,false)) or not exists(select 1 from oasis_private.portal_accounts where user_id=u and state<>'declined') then raise exception 'Verified portal account required' using errcode='42501';end if;
 if t is null or length(t) not between 30 and 4096 or t !~ '^[A-Za-z0-9_:.-]+$' then raise exception 'Invalid device token';end if;
 if a='subscribe' then
  if (select count(*) from oasis_private.native_push_devices where user_id=u and enabled and last_seen_at>now()-interval '90 days')>=10 and not exists(select 1 from oasis_private.native_push_devices where user_id=u and enabled and token=t) then raise exception 'Maximum ten active mobile devices';end if;
  insert into oasis_private.native_push_devices(token,user_id,previews) values(t,u,coalesce((p->>'previews')::boolean,false))
   on conflict(token) do update set user_id=u,enabled=true,previews=excluded.previews,last_seen_at=now(),registered_at=case when native_push_devices.user_id<>u or not native_push_devices.enabled then now() else native_push_devices.registered_at end;
 elsif a='unsubscribe' then
  update oasis_private.native_push_devices set enabled=false,previews=false where token=t and user_id=u;
 else raise exception 'Unsupported action';end if;
 return jsonb_build_object('ok',true,'delivery_ready',exists(select 1 from oasis_private.native_push_health where id and ready_at>now()-interval '5 minutes'));
end $$;
revoke all on function oasis_private.native_push_portal(text,jsonb) from public,anon;
grant execute on function oasis_private.native_push_portal(text,jsonb) to authenticated;
create or replace function public.oasis_native_push(action text,payload jsonb default '{}'::jsonb)
returns jsonb language sql set search_path='' as $$select oasis_private.native_push_portal(action,payload)$$;
revoke all on function public.oasis_native_push(text,jsonb) from public,anon;
grant execute on function public.oasis_native_push(text,jsonb) to authenticated;

create or replace function oasis_private.native_push_eligible(n oasis_private.connect_notices,d oasis_private.native_push_devices)
returns boolean language sql stable set search_path='' as $$
 select n.user_id=d.user_id and d.enabled and d.last_seen_at>now()-interval '90 days'
 and n.push_enabled and n.due_at<=now() and n.due_at>=d.registered_at and n.due_at>now()-interval '24 hours'
 and n.manual_cancelled_at is null and (n.kind<>'test' or n.key like 'push-test:%')
 and exists(select 1 from oasis_private.portal_accounts a where a.user_id=d.user_id and a.state<>'declined')
 and (n.kind<>'manual' or oasis_private.manual_recipient_ok(n.user_id,n.manual_member_id))
 and (n.kind<>'unit' or oasis_private.unit_notice_recipient_ok(n.user_id,n.key))
 and (n.key not like 'live-video:%' or (n.due_at>now()-interval '5 minutes' and exists(select 1 from public.oasis_media_status m where m.id and m.live->>'status'='live' and m.live->>'videoId'=split_part(n.key,':',2) and (m.live->>'checked_at')::timestamptz>now()-interval '5 minutes')))
$$;
revoke all on function oasis_private.native_push_eligible(oasis_private.connect_notices,oasis_private.native_push_devices) from public,anon,authenticated;
create or replace function oasis_private.native_push_worker(worker text,a text,p jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb; qid uuid; st text;
begin
 if worker is null or not exists(select 1 from oasis_private.connect_settings where worker_token=worker) then raise exception 'Worker denied' using errcode='42501';end if;
 if a='ready' then insert into oasis_private.native_push_health(id,ready_at) values(true,now()) on conflict(id) do update set ready_at=excluded.ready_at;return '{"ok":true}';
 elsif a='claim' then
  insert into oasis_private.native_push_queue(notice_id,token,recipient)
   select n.id,d.token,n.user_id from oasis_private.connect_notices n join oasis_private.native_push_devices d on d.user_id=n.user_id
   where n.due_at>now()-interval '24 hours' and n.push_enabled and d.enabled and oasis_private.native_push_eligible(n,d) on conflict do nothing;
  update oasis_private.native_push_queue q set state='skipped' where q.state in ('queued','sending') and (q.created_at<now()-interval '24 hours' or not exists(select 1 from oasis_private.connect_notices n join oasis_private.native_push_devices d on d.token=q.token and d.user_id=q.recipient where n.id=q.notice_id and oasis_private.native_push_eligible(n,d)));
  update oasis_private.native_push_queue set state=case when tries>=3 then 'failed' else 'queued' end where state='sending' and attempted_at<now()-interval '5 minutes';
  with selected as (
   select q.id,q.token,q.notice_id,n.kind,n.due_at,n.key like 'live-video:%' as live,
    case when d.previews and n.kind in ('sermon','devotional','programme') then left(n.title,180) else 'My Oasis' end as title,
    case when d.previews and n.kind in ('sermon','devotional','programme') then left(n.body,250) else 'You have a new church notification. Open My Oasis to read it.' end as body
   from oasis_private.native_push_queue q join oasis_private.connect_notices n on n.id=q.notice_id join oasis_private.native_push_devices d on d.token=q.token and d.user_id=q.recipient
   where q.state='queued' and q.tries<3 and (q.attempted_at is null or q.attempted_at<now()-interval '1 minute') and oasis_private.native_push_eligible(n,d)
   order by (n.key like 'live-video:%') desc,q.created_at limit 40 for update of q skip locked
  ), claimed as (
   update oasis_private.native_push_queue q set state='sending',attempted_at=now(),tries=q.tries+1 from selected s where q.id=s.id returning q.id,q.tries,s.token,s.notice_id,s.kind,s.due_at,s.live,s.title,s.body
  ) select coalesce(jsonb_agg(to_jsonb(c)),'[]') into result from claimed c;
  return result;
 elsif a='finish' then
  qid:=(p->>'id')::uuid;st:=p->>'state';
  if st not in ('sent','gone','retry','failed') then raise exception 'Invalid result';end if;
  if st='gone' then update oasis_private.native_push_devices d set enabled=false,previews=false from oasis_private.native_push_queue q where q.id=qid and q.token=d.token and q.recipient=d.user_id and q.state='sending' and q.tries=(p->>'attempt')::int;end if;
  update oasis_private.native_push_queue set state=case when st='sent' then 'sent' when st='retry' and tries<3 then 'queued' else 'failed' end where id=qid and state='sending' and tries=(p->>'attempt')::int;
  return '{"ok":true}';
 end if;raise exception 'Unsupported action';
end $$;
revoke all on function oasis_private.native_push_worker(text,text,jsonb) from public,anon,authenticated;
grant execute on function oasis_private.native_push_worker(text,text,jsonb) to service_role;
create or replace function public.oasis_native_push_worker(worker text,action text,payload jsonb default '{}'::jsonb)
returns jsonb language sql set search_path='' as $$select oasis_private.native_push_worker(worker,action,payload)$$;
revoke all on function public.oasis_native_push_worker(text,text,jsonb) from public,anon,authenticated;
grant execute on function public.oasis_native_push_worker(text,text,jsonb) to service_role;
