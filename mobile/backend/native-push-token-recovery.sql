-- A token that Firebase rejects must not be re-enabled until the app obtains a new token.
alter table oasis_private.native_push_devices add column if not exists invalidated_at timestamptz;
alter table oasis_private.native_push_queue add column if not exists last_result text check(last_result in ('sent','gone','retry','failed'));
-- This exact test was rejected as unregistered by the worker, which disabled the token.
update oasis_private.native_push_devices d set invalidated_at=now()
where not d.enabled and d.invalidated_at is null and exists(
 select 1 from oasis_private.native_push_queue q join oasis_private.connect_notices n on n.id=q.notice_id
 where q.token=d.token and q.recipient=d.user_id and q.state='failed' and n.key='push-test:my-oasis-firebase-20261231-0640'
);
create or replace function oasis_private.native_push_portal(a text,p jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); t text:=p->>'token';
begin
 if u is null or not oasis_private.mfa_ok() or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null and not coalesce(is_anonymous,false)) or not exists(select 1 from oasis_private.portal_accounts where user_id=u and state<>'declined') then raise exception 'Verified portal account required' using errcode='42501';end if;
 if t is null or length(t) not between 30 and 4096 or t !~ '^[A-Za-z0-9_:.-]+$' then raise exception 'Invalid device token';end if;
 if a='subscribe' then
  if exists(select 1 from oasis_private.native_push_devices where token=t and invalidated_at is not null) then return jsonb_build_object('ok',false,'refresh_required',true,'delivery_ready',false);end if;
  if (select count(*) from oasis_private.native_push_devices where user_id=u and enabled and last_seen_at>now()-interval '90 days')>=10 and not exists(select 1 from oasis_private.native_push_devices where user_id=u and enabled and token=t) then raise exception 'Maximum ten active mobile devices';end if;
  insert into oasis_private.native_push_devices(token,user_id,previews) values(t,u,coalesce((p->>'previews')::boolean,false))
   on conflict(token) do update set user_id=u,enabled=true,previews=excluded.previews,last_seen_at=now(),registered_at=case when native_push_devices.user_id<>u or not native_push_devices.enabled then now() else native_push_devices.registered_at end;
 elsif a='unsubscribe' then
  update oasis_private.native_push_devices set enabled=false,previews=false where token=t and user_id=u;
 elsif a='test' then
  if not exists(select 1 from oasis_private.native_push_devices where token=t and user_id=u and enabled and invalidated_at is null) then raise exception 'Register your device first';end if;
  if not exists(select 1 from oasis_private.native_push_health where id and ready_at>now()-interval '5 minutes') then raise exception 'Firebase is not ready. Please try again shortly.';end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext(u::text),917);
  if exists(select 1 from oasis_private.connect_notices where user_id=u and key like 'push-test:native:%' and created_at>now()-interval '3 minutes') then raise exception 'Wait three minutes before sending another test';end if;
  insert into oasis_private.connect_notices(key,user_id,kind,title,body,email_state,inbox_enabled,push_enabled)
  values('push-test:native:'||gen_random_uuid(),u,'test','My Oasis notification test','This is your My Oasis phone notification test. God bless you!','not_requested',true,true);
 else raise exception 'Unsupported action';end if;
 return jsonb_build_object('ok',true,'delivery_ready',exists(select 1 from oasis_private.native_push_health where id and ready_at>now()-interval '5 minutes'));
end $$;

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
    case when n.kind='test' and n.key like 'push-test:%' then 'My Oasis notification test' when d.previews and n.kind in ('sermon','devotional','programme') then left(n.title,180) else 'My Oasis' end as title,
    case when n.kind='test' and n.key like 'push-test:%' then 'Your church notification test has arrived.' when d.previews and n.kind in ('sermon','devotional','programme') then left(n.body,250) else 'You have a new church notification. Open My Oasis to read it.' end as body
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
  if st='gone' then update oasis_private.native_push_devices d set enabled=false,previews=false,invalidated_at=now() from oasis_private.native_push_queue q where q.id=qid and q.token=d.token and q.recipient=d.user_id and q.state='sending' and q.tries=(p->>'attempt')::int;end if;
  update oasis_private.native_push_queue set last_result=st,state=case when st='sent' then 'sent' when st='retry' and tries<3 then 'queued' else 'failed' end where id=qid and state='sending' and tries=(p->>'attempt')::int;
  return '{"ok":true}';
 end if;raise exception 'Unsupported action';
end $$;

