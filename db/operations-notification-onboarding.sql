-- Independent phone reminder consent: device opt-in never implicitly enables optional email.
begin;
alter table oasis_private.connect_push_devices add column reminders boolean not null default false;
create function oasis_private.push_is_reminder(kind text,key text) returns boolean language sql immutable set search_path='' as $$
 select kind in ('birthday','programme') or (kind='bbc' and key like 'bbc-reminder:%')
$$;
create function oasis_private.push_email_reminder_allowed(uid uuid,kind text) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from oasis_private.portal_accounts a join oasis_private.connect_preferences f on f.user_id=a.user_id where a.user_id=uid and a.state<>'declined' and a.contact_opt_in and case kind when 'birthday' then f.birthdays when 'programme' then f.programmes when 'bbc' then f.bbc else false end)
$$;
create function oasis_private.push_device_reminder_allowed(uid uuid) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from oasis_private.connect_push_devices d where d.user_id=uid and d.enabled and d.reminders)
$$;
revoke all on function oasis_private.push_is_reminder(text,text),oasis_private.push_email_reminder_allowed(uuid,text),oasis_private.push_device_reminder_allowed(uuid) from public,anon,authenticated;
create or replace function oasis_private.push_portal(a text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); ep text:=p->>'endpoint'; pub text:=p->>'p256dh'; secret text:=p->>'auth';
begin
 if u is null or not oasis_private.mfa_ok() or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null) or not exists(select 1 from oasis_private.portal_accounts where user_id=u and state<>'declined') then raise exception 'Verified portal account required' using errcode='42501';end if;
 if a='config' then return jsonb_build_object('public_key',(select public_key from oasis_private.connect_push_keys),'enabled',exists(select 1 from oasis_private.connect_push_devices where user_id=u and endpoint=ep and enabled),'previews',coalesce((select previews from oasis_private.connect_push_devices where user_id=u and endpoint=ep and enabled),false),'sermons',coalesce((select sermon_alerts from oasis_private.connect_push_devices where user_id=u and endpoint=ep and enabled),false),'reminders',coalesce((select reminders from oasis_private.connect_push_devices where user_id=u and endpoint=ep and enabled),false));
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
  update oasis_private.connect_push_devices set p256dh=pub,auth_secret=secret,previews=coalesce((p->>'previews')::boolean,previews),sermon_alerts=coalesce((p->>'sermons')::boolean,sermon_alerts),reminders=coalesce((p->>'reminders')::boolean,reminders) where user_id=u and endpoint=ep and enabled;
  if not found then raise exception 'Enable device notifications first';end if;
  return '{"ok":true}';
 elsif a='unsubscribe' then
  update oasis_private.connect_push_devices set enabled=false,previews=false,sermon_alerts=false,reminders=false,p256dh=null,auth_secret=null where user_id=u and endpoint=ep;return '{"ok":true}';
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
  update oasis_private.connect_push_queue q set state='skipped' where q.state in ('queued','sending') and (q.created_at<now()-interval '24 hours' or not exists(select 1 from oasis_private.connect_push_devices d join oasis_private.portal_accounts a on a.user_id=d.user_id and a.state<>'declined' join oasis_private.connect_notices n on n.id=q.notice_id where d.id=q.device_id and d.enabled and (n.kind<>'sermon' or d.sermon_alerts) and
    (not oasis_private.push_is_reminder(n.kind,n.key) or d.reminders or oasis_private.push_email_reminder_allowed(n.user_id,n.kind))));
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
  if state_value='gone' and d_id is not null then update oasis_private.connect_push_devices set enabled=false,p256dh=null,auth_secret=null,previews=false,sermon_alerts=false,reminders=false where id=d_id;end if;
  return '{"ok":true}';
 end if;raise exception 'Worker action unavailable';
end $$;
create or replace function oasis_private.push_enqueue() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.user_id is not null and (new.kind<>'test' or new.key like 'push-test:%') then
  insert into oasis_private.connect_push_queue(notice_id,device_id)
   select new.id,d.id from oasis_private.connect_push_devices d where d.user_id=new.user_id and d.enabled and (new.kind<>'sermon' or d.sermon_alerts) and (not oasis_private.push_is_reminder(new.kind,new.key) or d.reminders or oasis_private.push_email_reminder_allowed(new.user_id,new.kind)) on conflict do nothing;
 end if;return new;
end $$;
create or replace function oasis_private.connect_prepare() returns void language plpgsql security definer set search_path='' as $$
declare today date:=(now() at time zone 'Africa/Lagos')::date;
begin
 insert into oasis_private.connect_member_snapshots(day,total) select today,count(*) from public.members on conflict(day) do update set total=excluded.total;
 perform oasis_private.connect_notice('birthday:'||a.user_id||':'||today,a.user_id,null,'birthday','Happy birthday from Oasis!','Happy birthday! May the Lord bless and strengthen you in this new year of your life.',oasis_private.push_email_reminder_allowed(a.user_id,'birthday'))
 from oasis_private.portal_accounts a join public.members m on m.id=a.member_id
 where a.state='approved' and m.details->>'birthday_month_day'=to_char(today,'MM-DD') and (oasis_private.push_email_reminder_allowed(a.user_id,'birthday') or oasis_private.push_device_reminder_allowed(a.user_id));
 perform oasis_private.connect_notice('programme:'||e.id||':'||a.user_id,a.user_id,null,'programme','An upcoming church programme',left(e.title||' begins '||to_char(e.starts_at at time zone 'Africa/Lagos','Dy, DD Mon YYYY, HH12:MI AM')||'. Open My Oasis for your programme details.',1400),oasis_private.push_email_reminder_allowed(a.user_id,'programme'))
 from oasis_private.ops_participants t join oasis_private.ops_programmes e on e.id=t.programme_id join oasis_private.portal_accounts a on (a.user_id=t.user_id or (a.state='approved' and a.member_id=t.member_id))
 where a.state<>'declined' and e.published and not e.archived and e.starts_at between now() and now()+interval '24 hours' and (oasis_private.push_email_reminder_allowed(a.user_id,'programme') or oasis_private.push_device_reminder_allowed(a.user_id));
 perform oasis_private.connect_notice('bbc-reminder:'||e.id||':'||a.user_id,a.user_id,null,'bbc','An upcoming Bible Challenge','A published Bible Challenge examination opens soon. Sign in to My Oasis or visit the BBC page for details.',oasis_private.push_email_reminder_allowed(a.user_id,'bbc'))
 from public.exams e cross join oasis_private.portal_accounts a
 where a.state='approved' and e.published and e.opens_at between now() and now()+interval '24 hours' and (oasis_private.push_email_reminder_allowed(a.user_id,'bbc') or oasis_private.push_device_reminder_allowed(a.user_id));
 update oasis_private.connect_notices set email_state='skipped' where email_state in ('queued','sending') and created_at<now()-interval '48 hours';
end $$;
commit;
