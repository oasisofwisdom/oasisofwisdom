-- Owner-controlled manual SMS recipients, with no member creation and no change to existing batches.
alter table oasis_private.sms_settings add column manual_roles text[] not null default array['owner']::text[] check(manual_roles <@ array['owner','records','communications']::text[] and 'owner'=any(manual_roles));
alter table oasis_private.sms_batches add column manual_phones text[] not null default '{}'::text[] check(cardinality(manual_phones)<=200);
-- Manual contact numbers are validated separately from imported member data.
create function oasis_private.sms_manual_phones(v jsonb) returns text[] language plpgsql immutable set search_path='' as $$
declare item jsonb; raw text; normalized text; phones text[]:='{}'::text[];
begin
 if v is null then return phones;end if;
 if jsonb_typeof(v) is distinct from 'array' or jsonb_array_length(v)>200 then raise exception 'Enter up to 200 manual phone numbers';end if;
 for item in select value from jsonb_array_elements(v) loop
  if jsonb_typeof(item) is distinct from 'string' then raise exception 'Invalid manual phone number';end if;
  raw:=btrim(item#>>'{}');
  if length(raw) not between 10 and 25 or raw !~ '^\+?[0-9(][0-9 ()-]*$' then raise exception 'Invalid manual phone number; use Nigerian mobile numbers only';end if;
  normalized:=oasis_private.sms_phone(raw);
  if normalized is null then raise exception 'Invalid manual phone number; use Nigerian mobile numbers only';end if;
  phones:=array_append(phones,normalized);
 end loop;
 return array(select distinct n from unnest(phones) n order by n);
end $$;
revoke all on function oasis_private.sms_manual_phones(jsonb) from public,anon,authenticated;

-- Union selected contacts and manual numbers, preferring the known member record for duplicates.
create function oasis_private.sms_resolve_with_manual(r text,k text,ids uuid[],pg uuid,phones text[]) returns jsonb language sql stable set search_path='' as $$
 select coalesce(jsonb_agg(merged.entry order by merged.phone),'[]'::jsonb) from (
  select distinct on(c.phone) c.phone,c.entry from (
   select x->>'phone' as phone,x as entry,0 as priority from jsonb_array_elements(oasis_private.sms_resolve(r,k,ids,pg)) x
   union all
   select n,jsonb_build_object('id',null,'name','Manual recipient','phone',n),1 from unnest(coalesce(phones,'{}'::text[])) n
  ) c order by c.phone,c.priority
 ) merged
$$;
revoke all on function oasis_private.sms_resolve_with_manual(text,text,uuid[],uuid,text[]) from public,anon,authenticated;

-- Communications/records staff must not use manual entry to bypass their existing member access restrictions.
create function oasis_private.sms_manual_allowed_for_members(r text,phones text[]) returns boolean language sql stable set search_path='' as $$
 select r='owner' or not exists(
  select 1 from public.members m
  where oasis_private.sms_phone(m.phone)=any(coalesce(phones,'{}'::text[]))
  and not exists(select 1 from oasis_private.sms_candidates(r,'members',array[m.id],null))
 )
$$;
revoke all on function oasis_private.sms_manual_allowed_for_members(text,text[]) from public,anon,authenticated;

create or replace function oasis_private.sms_admin(a text,p jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); r text:=oasis_private.my_role(); cfg oasis_private.sms_settings%rowtype; s oasis_private.sms_senders%rowtype;
 k text; ids uuid[]; pg uuid; rec jsonb; m jsonb; b text; un boolean; num int; pages int; price numeric; est numeric; due timestamptz; ident uuid; fingerprint text; send_id text; used_pages int; used_cost numeric; jb oasis_private.sms_batches%rowtype; requested_roles text[]; entered_phones text[]:='{}'::text[]; raw_count int:=0; manual_count int:=0;
begin
 if u is null or coalesce(r,'') not in ('owner','communications','records','membership','events','forms') or not oasis_private.mfa_ok() then raise exception 'SMS staff access required' using errcode='42501';end if;
 if p is null or jsonb_typeof(p)<>'object' or octet_length(p::text)>40000 then raise exception 'Invalid SMS request';end if;
 select * into cfg from oasis_private.sms_settings where id=true;
 if a='config' then
  return jsonb_build_object('owner',r='owner','role',r,'enabled',cfg.enabled,'provider_status',cfg.provider_status,'balance',cfg.balance,'balance_at',cfg.balance_at,'checked_at',cfg.checked_at,'unit_price',cfg.unit_price,'max_pages',cfg.max_pages,'max_recipients',cfg.max_recipients,'manual_allowed',r=any(cfg.manual_roles),'manual_roles',case when r='owner' then to_jsonb(cfg.manual_roles) else '[]'::jsonb end,'daily_pages',cfg.daily_pages,'daily_budget',cfg.daily_budget,
  'senders',coalesce((select jsonb_agg(jsonb_build_object('id',sender_id,'label',label,'roles',roles,'active',active,'approved',approved) order by label) from oasis_private.sms_senders where r='owner' or (active and approved and r=any(roles))),'[]'::jsonb));
 elsif a='settings' then
  if r<>'owner' then raise exception 'Only full-access admin can configure SMS' using errcode='42501';end if;
  if coalesce((p->>'enabled')::boolean,false) and (cfg.provider_status<>'v2_ready' or nullif(p->>'unit_price','') is null or not exists(select 1 from oasis_private.sms_senders where active and approved)) then raise exception 'Verify provider connection, enter the page price, and approve a sender before enabling';end if;
  requested_roles:=cfg.manual_roles;
  if p ? 'manual_roles' then
   if jsonb_typeof(p->'manual_roles') is distinct from 'array' then raise exception 'Invalid manual SMS roles';end if;
   requested_roles:=array(select distinct x from jsonb_array_elements_text(p->'manual_roles') x where x<>'owner')||array['owner'];
   if not requested_roles <@ array['owner','records','communications']::text[] then raise exception 'Invalid manual SMS roles';end if;
  end if;
  update oasis_private.sms_settings set manual_roles=requested_roles,enabled=coalesce((p->>'enabled')::boolean,false),unit_price=nullif(p->>'unit_price','')::numeric,max_pages=(p->>'max_pages')::int,max_recipients=(p->>'max_recipients')::int,daily_pages=(p->>'daily_pages')::int,daily_budget=(p->>'daily_budget')::numeric,updated_at=now() where id=true;
  return '{"ok":true}';
 elsif a='sender_save' then
  if r<>'owner' then raise exception 'Only full-access admin can configure sender IDs' using errcode='42501';end if;
  send_id:=trim(p->>'sender_id');
  if send_id !~ '^[A-Za-z][A-Za-z0-9]{0,10}$' or jsonb_typeof(p->'roles') is distinct from 'array' then raise exception 'Sender ID must be 1–11 letters/numbers, beginning with a letter';end if;
  select array_agg(distinct x) into requested_roles from jsonb_array_elements_text(p->'roles') x;
  requested_roles:=coalesce(requested_roles,'{}'::text[])||array['owner'];
  insert into oasis_private.sms_senders(sender_id,label,roles,active,approved) values(send_id,trim(p->>'label'),requested_roles,coalesce((p->>'active')::boolean,false),coalesce((p->>'approved')::boolean,false))
  on conflict(sender_id) do update set label=excluded.label,roles=excluded.roles,active=excluded.active,approved=excluded.approved,updated_at=now();
  return '{"ok":true}';
 elsif a='recipients' then
  if r not in ('owner','records','communications') then raise exception 'Member messaging access required';end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id',x.recipient_id,'name',x.display_name,'last4',right(x.phone,4)) order by x.display_name) from
   (select * from oasis_private.sms_candidates(r,'members',null,null) c where length(coalesce(p->>'search',''))<=100 and (coalesce(p->>'search','')='' or position(lower(p->>'search') in lower(c.display_name))>0) order by c.display_name,c.recipient_id limit 200) x),'[]'::jsonb);
 elsif a='history' then
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from
    (select b.id,b.sender_id,b.state,b.created_at,b.due_at,b.recipient_count,(select count(*) from jsonb_array_elements(b.recipients) z where z->>'id' is null) manual_count,b.pages,b.estimate,b.provider_cost,b.provider_pages,b.provider_recipients,b.provider_code,b.provider_id,b.delivery,b.delivery_checked_at,b.actor_role,case when r='owner' then coalesce(au.email,'Removed staff') else 'You' end actor,
       left(b.body,160) message
     from oasis_private.sms_batches b left join auth.users au on au.id=b.actor where r='owner' or b.actor=u order by b.created_at desc limit 100) x),'[]'::jsonb);
 elsif a='resolve_uncertain' then
  if r<>'owner' then raise exception 'Only full-access admin can reconcile an uncertain send';end if;
  if p->>'outcome' not in ('accepted','rejected') or length(trim(coalesce(p->>'evidence',''))) not between 3 and 200 then raise exception 'Confirm provider outcome and enter a reconciliation note';end if;
  if p->>'outcome'='accepted' and (length(trim(coalesce(p->>'provider_id','')))<1 or nullif(p->>'cost','') is null) then raise exception 'Provide the actual provider reference and cost';end if;
  update oasis_private.sms_batches set state=p->>'outcome',provider_id=left(nullif(p->>'provider_id',''),100),provider_cost=nullif(p->>'cost','')::numeric,provider_code='owner_reconciled: '||left(p->>'evidence',60),finished_at=now() where id=(p->>'id')::uuid and state='uncertain';
  if not found then raise exception 'Uncertain message unavailable';end if;return '{"ok":true}';
 elsif a='cancel' then
  update oasis_private.sms_batches set state='cancelled',finished_at=now() where id=(p->>'id')::uuid and state='queued' and (actor=u or r='owner');
  if not found then raise exception 'Only queued messages can be cancelled';end if;return '{"ok":true}';
 elsif a='report_job' then
  select * into jb from oasis_private.sms_batches where id=(p->>'id')::uuid and (actor=u or r='owner') and state='accepted';
  if not found then raise exception 'Message unavailable';end if;
  return jsonb_build_object('id',jb.id,'provider_id',jb.provider_id);
 end if;
 if a not in ('preview','queue') then raise exception 'Unknown SMS action';end if;
 k:=p->>'source';b:=btrim(coalesce(p->>'body',''));un:=coalesce((p->>'unicode')::boolean,false);send_id:=p->>'sender_id';
 if k not in ('members','submissions','programme') or k is null then raise exception 'Invalid recipient type';end if;
 entered_phones:=oasis_private.sms_manual_phones(p->'manual_numbers');
 raw_count:=coalesce(jsonb_array_length(p->'manual_numbers'),0);
 if cardinality(entered_phones)>0 then
  if k<>'members' or not(r=any(cfg.manual_roles)) then raise exception 'Manual recipient access denied' using errcode='42501';end if;
  if p->'manual_consent' is distinct from 'true'::jsonb then raise exception 'Confirm permission to contact the manual phone numbers';end if;
  if not oasis_private.sms_manual_allowed_for_members(r,entered_phones) then raise exception 'One or more manually entered numbers is not eligible for this workspace' using errcode='42501';end if;
 end if;
 if k='programme' then pg:=(p->>'programme_id')::uuid;if pg is null then raise exception 'Select programme';end if;ids:='{}'::uuid[];
 else
  if jsonb_typeof(p->'ids') is distinct from 'array' or jsonb_array_length(p->'ids')>200 or (jsonb_array_length(p->'ids')=0 and cardinality(entered_phones)=0) then raise exception 'Select contacts or enter phone numbers (up to 200 each)';end if;
  select coalesce(array_agg(distinct x::uuid order by x::uuid),'{}'::uuid[]) into ids from jsonb_array_elements_text(p->'ids') x;
 end if;
 if k='members' and r not in ('owner','records','communications') or k='programme' and r not in ('owner','events') then raise exception 'Recipient access denied' using errcode='42501';end if;
 select * into s from oasis_private.sms_senders where sender_id=send_id and active and approved and (r='owner' or r=any(roles));
 if not found then raise exception 'Select an approved sender ID';end if;
 m:=oasis_private.sms_meter(b,un);pages:=(m->>'pages')::int;
 if not (m->>'valid')::boolean or pages=0 then raise exception 'Enter a valid SMS; enable Unicode if required';end if;
 rec:=oasis_private.sms_resolve_with_manual(r,k,ids,pg,entered_phones);num:=jsonb_array_length(rec);
 select count(*) into manual_count from jsonb_array_elements(rec) z where z->>'id' is null;
 if num=0 then raise exception 'No eligible recipients with valid Nigerian mobile numbers';end if;
 if num>cfg.max_recipients or pages>cfg.max_pages then raise exception 'Message exceeds the admin-configured page or recipient limit';end if;
 price:=cfg.unit_price;est:=num*pages*price;
 due:=coalesce(nullif(p->>'due_at','')::timestamptz,now());
 if p->>'due_at' is not null and p->>'due_at'<>'' and (due<=now() or due>now()+interval '30 days') then raise exception 'Schedule a future date within 30 days';end if;
 fingerprint:=md5((jsonb_build_object('sender',send_id,'body',b,'unicode',un,'recipients',rec,'price',price,'pages',pages,'due',nullif(p->>'due_at',''),'source',k,'ids',ids,'programme',pg)
  ||case when cardinality(entered_phones)>0 then jsonb_build_object('manual_phones',entered_phones) else '{}'::jsonb end)::text);
 if a='preview' then
  return jsonb_build_object('fingerprint',fingerprint,'recipients',num,'pages',pages,'units',m->'units','estimate',est,'price',price,'balance',cfg.balance,'enabled',cfg.enabled and cfg.provider_status='v2_ready' and price is not null,'names',(select jsonb_agg(jsonb_build_object('name',x->>'name','last4',right(x->>'phone',4))) from jsonb_array_elements(rec)x),'manual_count',manual_count,'skipped_or_duplicate',case when k='programme' then null else greatest(cardinality(ids)+raw_count-num,0) end);
 end if;
 ident:=(p->>'id')::uuid;
 if ident is null or p->>'fingerprint' is distinct from fingerprint then raise exception 'Preview the current message and recipients again';end if;
 -- Apply budget reservations serially, including scheduled messages and uncertain deliveries.
 perform pg_advisory_xact_lock(hashtextextended('oasis_sms_budget',0));
 select * into cfg from oasis_private.sms_settings where id=true for update;
 if not cfg.enabled or cfg.provider_status<>'v2_ready' or cfg.unit_price is null or cfg.unit_price is distinct from price or pages>cfg.max_pages or num>cfg.max_recipients then raise exception 'SMS sending is disabled or limits changed';end if;
 if cardinality(entered_phones)>0 and (not(r=any(cfg.manual_roles)) or not oasis_private.sms_manual_allowed_for_members(r,entered_phones)) then raise exception 'Manual recipient access changed' using errcode='42501';end if;
 if exists(select 1 from oasis_private.sms_batches where id=ident and actor=u) then return jsonb_build_object('ok',true,'id',ident,'already_queued',true);end if;
 if (select count(*) from oasis_private.sms_batches where actor=u and created_at>now()-interval '1 hour')>=10 then raise exception 'Hourly request limit reached';end if;
 select coalesce(sum(sb.pages*sb.recipient_count),0),coalesce(sum(greatest(sb.estimate,coalesce(sb.provider_cost,0))),0) into used_pages,used_cost
 from oasis_private.sms_batches sb where sb.state in ('queued','processing','accepted','uncertain') and (sb.due_at at time zone 'Africa/Lagos')::date=(due at time zone 'Africa/Lagos')::date;
 if used_pages+pages*num>cfg.daily_pages or used_cost+est>cfg.daily_budget then raise exception 'Daily page or estimated spending limit reached';end if;
 insert into oasis_private.sms_batches(id,actor,actor_role,sender_id,source,source_ids,programme_id,manual_phones,recipients,body,unicode,pages,recipient_count,estimate,unit_price,due_at)
 values(ident,u,r,send_id,k,ids,pg,entered_phones,rec,b,un,pages,num,est,price,due);
 return jsonb_build_object('ok',true,'id',ident,'queued',true,'scheduled',due>now());
end $$;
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
  select * into cfg from oasis_private.sms_settings where id=true;
  if not cfg.enabled or cfg.provider_status<>'v2_ready' then return 'null'::jsonb;end if;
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
   or (cardinality(job.manual_phones)>0 and (job.source<>'members' or not(job.actor_role=any(cfg.manual_roles)) or not oasis_private.sms_manual_allowed_for_members(job.actor_role,job.manual_phones)))
   or job.recipients is distinct from oasis_private.sms_resolve_with_manual(job.actor_role,job.source,job.source_ids,job.programme_id,job.manual_phones) then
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
