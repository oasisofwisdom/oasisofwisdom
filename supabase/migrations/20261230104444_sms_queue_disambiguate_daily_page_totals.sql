-- Qualify SMS batch columns to distinguish them from PL/pgSQL message values.
create or replace function oasis_private.sms_admin(a text,p jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); r text:=oasis_private.my_role(); cfg oasis_private.sms_settings%rowtype; s oasis_private.sms_senders%rowtype;
 k text; ids uuid[]; pg uuid; rec jsonb; m jsonb; b text; un boolean; num int; pages int; price numeric; est numeric; due timestamptz; ident uuid; fingerprint text; send_id text; used_pages int; used_cost numeric; jb oasis_private.sms_batches%rowtype; requested_roles text[];
begin
 if u is null or coalesce(r,'') not in ('owner','communications','records','membership','events','forms') or not oasis_private.mfa_ok() then raise exception 'SMS staff access required' using errcode='42501';end if;
 if p is null or jsonb_typeof(p)<>'object' or octet_length(p::text)>40000 then raise exception 'Invalid SMS request';end if;
 select * into cfg from oasis_private.sms_settings where id=true;
 if a='config' then
  return jsonb_build_object('owner',r='owner','role',r,'enabled',cfg.enabled,'provider_status',cfg.provider_status,'balance',cfg.balance,'balance_at',cfg.balance_at,'checked_at',cfg.checked_at,'unit_price',cfg.unit_price,'max_pages',cfg.max_pages,'max_recipients',cfg.max_recipients,'daily_pages',cfg.daily_pages,'daily_budget',cfg.daily_budget,
  'senders',coalesce((select jsonb_agg(jsonb_build_object('id',sender_id,'label',label,'roles',roles,'active',active,'approved',approved) order by label) from oasis_private.sms_senders where r='owner' or (active and approved and r=any(roles))),'[]'::jsonb));
 elsif a='settings' then
  if r<>'owner' then raise exception 'Only full-access admin can configure SMS' using errcode='42501';end if;
  if coalesce((p->>'enabled')::boolean,false) and (cfg.provider_status<>'v2_ready' or nullif(p->>'unit_price','') is null or not exists(select 1 from oasis_private.sms_senders where active and approved)) then raise exception 'Verify provider connection, enter the page price, and approve a sender before enabling';end if;
  update oasis_private.sms_settings set enabled=coalesce((p->>'enabled')::boolean,false),unit_price=nullif(p->>'unit_price','')::numeric,max_pages=(p->>'max_pages')::int,max_recipients=(p->>'max_recipients')::int,daily_pages=(p->>'daily_pages')::int,daily_budget=(p->>'daily_budget')::numeric,updated_at=now() where id=true;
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
    (select b.id,b.sender_id,b.state,b.created_at,b.due_at,b.recipient_count,b.pages,b.estimate,b.provider_cost,b.provider_pages,b.provider_recipients,b.provider_code,b.provider_id,b.delivery,b.delivery_checked_at,b.actor_role,case when r='owner' then coalesce(au.email,'Removed staff') else 'You' end actor,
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
 if k='programme' then pg:=(p->>'programme_id')::uuid;if pg is null then raise exception 'Select programme';end if;ids:='{}'::uuid[];
 else
  if jsonb_typeof(p->'ids') is distinct from 'array' or jsonb_array_length(p->'ids') not between 1 and 200 then raise exception 'Select between 1 and 200 recipients';end if;
  select array_agg(distinct x::uuid order by x::uuid) into ids from jsonb_array_elements_text(p->'ids') x;
 end if;
 if k='members' and r not in ('owner','records','communications') or k='programme' and r not in ('owner','events') then raise exception 'Recipient access denied' using errcode='42501';end if;
 select * into s from oasis_private.sms_senders where sender_id=send_id and active and approved and (r='owner' or r=any(roles));
 if not found then raise exception 'Select an approved sender ID';end if;
 m:=oasis_private.sms_meter(b,un);pages:=(m->>'pages')::int;
 if not (m->>'valid')::boolean or pages=0 then raise exception 'Enter a valid SMS; enable Unicode if required';end if;
 rec:=oasis_private.sms_resolve(r,k,ids,pg);num:=jsonb_array_length(rec);
 if num=0 then raise exception 'No eligible recipients with valid Nigerian mobile numbers';end if;
 if num>cfg.max_recipients or pages>cfg.max_pages then raise exception 'Message exceeds the admin-configured page or recipient limit';end if;
 price:=cfg.unit_price;est:=num*pages*price;
 due:=coalesce(nullif(p->>'due_at','')::timestamptz,now());
 if p->>'due_at' is not null and p->>'due_at'<>'' and (due<=now() or due>now()+interval '30 days') then raise exception 'Schedule a future date within 30 days';end if;
 fingerprint:=md5(jsonb_build_object('sender',send_id,'body',b,'unicode',un,'recipients',rec,'price',price,'pages',pages,'due',nullif(p->>'due_at',''),'source',k,'ids',ids,'programme',pg)::text);
 if a='preview' then
  return jsonb_build_object('fingerprint',fingerprint,'recipients',num,'pages',pages,'units',m->'units','estimate',est,'price',price,'balance',cfg.balance,'enabled',cfg.enabled and cfg.provider_status='v2_ready' and price is not null,'names',(select jsonb_agg(jsonb_build_object('name',x->>'name','last4',right(x->>'phone',4))) from jsonb_array_elements(rec)x),'skipped_or_duplicate',case when k='programme' then null else greatest(cardinality(ids)-num,0) end);
 end if;
 ident:=(p->>'id')::uuid;
 if ident is null or p->>'fingerprint' is distinct from fingerprint then raise exception 'Preview the current message and recipients again';end if;
 -- Apply budget reservations serially, including scheduled messages and uncertain deliveries.
 perform pg_advisory_xact_lock(hashtextextended('oasis_sms_budget',0));
 select * into cfg from oasis_private.sms_settings where id=true for update;
 if not cfg.enabled or cfg.provider_status<>'v2_ready' or cfg.unit_price is null or cfg.unit_price is distinct from price or pages>cfg.max_pages or num>cfg.max_recipients then raise exception 'SMS sending is disabled or limits changed';end if;
 if exists(select 1 from oasis_private.sms_batches where id=ident and actor=u) then return jsonb_build_object('ok',true,'id',ident,'already_queued',true);end if;
 if (select count(*) from oasis_private.sms_batches where actor=u and created_at>now()-interval '1 hour')>=10 then raise exception 'Hourly request limit reached';end if;
 select coalesce(sum(sb.pages*sb.recipient_count),0),coalesce(sum(greatest(sb.estimate,coalesce(sb.provider_cost,0))),0) into used_pages,used_cost
 from oasis_private.sms_batches sb where sb.state in ('queued','processing','accepted','uncertain') and (sb.due_at at time zone 'Africa/Lagos')::date=(due at time zone 'Africa/Lagos')::date;
 if used_pages+pages*num>cfg.daily_pages or used_cost+est>cfg.daily_budget then raise exception 'Daily page or estimated spending limit reached';end if;
 insert into oasis_private.sms_batches(id,actor,actor_role,sender_id,source,source_ids,programme_id,recipients,body,unicode,pages,recipient_count,estimate,unit_price,due_at)
 values(ident,u,r,send_id,k,ids,pg,rec,b,un,pages,num,est,price,due);
 return jsonb_build_object('ok',true,'id',ident,'queued',true,'scheduled',due>now());
end $$;
