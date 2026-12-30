-- Remove unused row variable and uniquely alias the sender table in the claim authorization query.
create or replace function oasis_private.sms_worker(worker text,a text,p jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare cfg oasis_private.sms_settings%rowtype; job oasis_private.sms_batches%rowtype; st text; cost numeric;
begin
 select * into cfg from oasis_private.sms_settings where id=true;
 if worker is null or worker is distinct from cfg.worker_token then raise exception 'Worker access denied' using errcode='42501';end if;
 if a='auth' then return '{"ok":true}';end if;
 if a='connection' then
  st:=p->>'status';if st not in ('v2_ready','v3_balance_only','unavailable') then raise exception 'Invalid provider status';end if;
  update oasis_private.sms_settings set provider_status=st,balance=nullif(p->>'balance','')::numeric,balance_at=case when p->>'balance' is not null then now() end,checked_at=now(),enabled=enabled and st='v2_ready' where id=true;
  return '{"ok":true}';
 elsif a='claim' then
  if not cfg.enabled or cfg.provider_status<>'v2_ready' then return 'null'::jsonb;end if;
  perform pg_advisory_xact_lock(hashtextextended('oasis_sms_budget',0));
  -- Never retry an ambiguous or timed-out send automatically.
  update oasis_private.sms_batches set state='uncertain',provider_code='worker_timeout',finished_at=now() where state='processing' and claimed_at<now()-interval '5 minutes';
  if exists(select 1 from oasis_private.sms_batches where state='uncertain') then update oasis_private.sms_settings set enabled=false where id=true;return 'null'::jsonb;end if;
  if exists(select 1 from oasis_private.sms_batches where state='processing') then return 'null'::jsonb;end if;
  update oasis_private.sms_batches set state='cancelled',provider_code='send_window_expired',finished_at=now() where state='queued' and due_at<now()-interval '15 minutes';
  select * into job from oasis_private.sms_batches where state='queued' and due_at<=now() order by due_at,created_at limit 1 for update skip locked;
  if not found then return 'null'::jsonb;end if;
  -- A deleted/revoked staff role, changed sender/price, changed recipient or programme stops a scheduled send.
  if not exists(select 1 from public.admin_roles ar join auth.users u on u.id=ar.user_id where ar.user_id=job.actor and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false) and job.actor_role=any(coalesce(ar.assigned_roles,array[ar.role])))
   or not exists(select 1 from oasis_private.sms_senders ss where ss.sender_id=job.sender_id and ss.active and ss.approved and (job.actor_role='owner' or job.actor_role=any(ss.roles)))
   or (select coalesce(sum(b.pages*b.recipient_count),0) from oasis_private.sms_batches b where b.state in ('queued','processing','accepted','uncertain') and (b.due_at at time zone 'Africa/Lagos')::date=(job.due_at at time zone 'Africa/Lagos')::date)>cfg.daily_pages
   or (select coalesce(sum(greatest(b.estimate,coalesce(b.provider_cost,0))),0) from oasis_private.sms_batches b where b.state in ('queued','processing','accepted','uncertain') and (b.due_at at time zone 'Africa/Lagos')::date=(job.due_at at time zone 'Africa/Lagos')::date)>cfg.daily_budget
   or job.unit_price is distinct from cfg.unit_price or job.pages>cfg.max_pages or job.recipient_count>cfg.max_recipients
   or job.recipients is distinct from oasis_private.sms_resolve(job.actor_role,job.source,job.source_ids,job.programme_id) then
    update oasis_private.sms_batches set state='cancelled',provider_code='authorization_or_recipient_changed',finished_at=now() where id=job.id;return 'null'::jsonb;
  end if;
  update oasis_private.sms_batches set state='processing',claimed_at=now() where id=job.id;
  return jsonb_build_object('id',job.id,'sender_id',job.sender_id,'body',job.body,'unicode',job.unicode,'recipients',(select jsonb_agg(x->>'phone') from jsonb_array_elements(job.recipients)x),'estimate',job.estimate,'pages',job.pages,'count',job.recipient_count);
 elsif a='finish' then
  st:=p->>'state';if st not in ('accepted','rejected','uncertain') then raise exception 'Invalid outcome';end if;
  select * into job from oasis_private.sms_batches where id=(p->>'id')::uuid and state='processing' for update;
  if not found then raise exception 'Job no longer in progress';end if;
  cost:=nullif(p->>'cost','')::numeric;
  update oasis_private.sms_batches set state=st,provider_id=left(p->>'provider_id',100),provider_cost=cost,provider_pages=nullif(p->>'provider_pages','')::int,provider_recipients=nullif(p->>'provider_recipients','')::int,provider_code=left(p->>'code',80),finished_at=now() where id=job.id;
  if st='uncertain' or (st='accepted' and (cost is null or cost>job.estimate)) then update oasis_private.sms_settings set enabled=false where id=true;end if;
  return '{"ok":true}';
 elsif a='delivery' then
  update oasis_private.sms_batches set delivery=p->'summary',delivery_checked_at=now() where id=(p->>'id')::uuid and state='accepted' and provider_id=p->>'provider_id';
  return '{"ok":true}';
 end if;
 raise exception 'Unknown SMS worker operation';
end $$;
