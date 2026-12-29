-- Oasis Daily Devotional: approved dated entries, personal progress and idempotent notifications.
create table if not exists oasis_private.devotionals (
 id uuid primary key default gen_random_uuid(),
 title text not null check(length(title) between 1 and 180),
 scripture_ref text not null default '' check(length(scripture_ref)<=300),
 scripture_text text not null default '' check(length(scripture_text)<=7000),
 message text not null default '' check(length(message)<=30000),
 prayer text not null default '' check(length(prayer)<=7000),
 declaration text not null default '' check(length(declaration)<=4000),
 further_reading text not null default '' check(length(further_reading)<=1000),
 source_book text not null default '' check(length(source_book)<=220),
 source_author text not null default '' check(length(source_author)<=180),
 source_point integer check(source_point between 1 and 100000),
 publish_day date,
 state text not null default 'draft' check(state in ('draft','approved','archived')),
 notified_at timestamptz,
 notice_count integer not null default 0 check(notice_count>=0),
 created_by uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
 check(state<>'approved' or (publish_day is not null and length(trim(scripture_ref))>0 and length(trim(message))>0 and length(trim(prayer))>0))
);
create unique index if not exists devotionals_day_active on oasis_private.devotionals(publish_day) where state='approved';
create unique index if not exists devotionals_source_unique on oasis_private.devotionals(lower(source_book),source_point) where source_point is not null and source_book<>'';
create index if not exists devotionals_state_day on oasis_private.devotionals(state,publish_day desc);
create table if not exists oasis_private.devotional_reading (
 user_id uuid not null references auth.users(id) on delete cascade,
 devotional_id uuid not null references oasis_private.devotionals(id) on delete cascade,
 saved_at timestamptz, read_at timestamptz,
 primary key(user_id,devotional_id)
);
create index if not exists devotional_reading_item on oasis_private.devotional_reading(devotional_id);
create table if not exists oasis_private.devotional_preferences (
 user_id uuid primary key references auth.users(id) on delete cascade,
 enabled boolean not null default true
);
create table if not exists oasis_private.devotional_settings (
 id boolean primary key default true check(id),
 notifications_enabled boolean not null default true
);
insert into oasis_private.devotional_settings(id) values(true) on conflict do nothing;
create table if not exists oasis_private.devotional_activity (
 day date not null, devotional_id uuid not null references oasis_private.devotionals(id) on delete cascade,
 opens bigint not null default 0 check(opens>=0), shares bigint not null default 0 check(shares>=0),
 primary key(day,devotional_id)
);
alter table oasis_private.devotionals enable row level security;
alter table oasis_private.devotional_reading enable row level security;
alter table oasis_private.devotional_preferences enable row level security;
alter table oasis_private.devotional_settings enable row level security;
alter table oasis_private.devotional_activity enable row level security;
revoke all on oasis_private.devotionals,oasis_private.devotional_reading,oasis_private.devotional_preferences,oasis_private.devotional_settings,oasis_private.devotional_activity from public,anon,authenticated;
-- Date gate is server-side and uses Lagos time, not a visitor's clock.
create or replace function oasis_private.devotional_available(d date,st text) returns boolean
language sql stable set search_path='' as $$
select st='approved' and d is not null and (d+time '05:00') at time zone 'Africa/Lagos'<=now()
$$;
create or replace function oasis_private.devotional_catalog(p_day date default null,p_before date default null,p_query text default '') returns jsonb
language sql stable security definer set search_path='' as $$
 with visible as (
 select id,title,scripture_ref,scripture_text,message,prayer,declaration,further_reading,source_book,source_author,source_point,publish_day from oasis_private.devotionals where oasis_private.devotional_available(publish_day,state)
 ), archive as (
 select id,title,scripture_ref,publish_day,source_author from visible
 where (p_before is null or publish_day<p_before) and (trim(coalesce(p_query,''))='' or concat_ws(' ',title,scripture_ref,source_author,source_book) ilike '%'||left(trim(p_query),100)||'%')
 order by publish_day desc limit 31
 )
 select jsonb_build_object(
 'today',(now() at time zone 'Africa/Lagos')::date,
 'current',(select to_jsonb(v) from visible v where publish_day=(now() at time zone 'Africa/Lagos')::date),
 'selected',(select to_jsonb(v) from visible v where publish_day=coalesce(p_day,(select max(publish_day) from visible))),
 'archive',coalesce((select jsonb_agg(to_jsonb(a) order by publish_day desc) from (select * from archive order by publish_day desc limit 30) a),'[]'::jsonb),
 'more',(select count(*)>30 from archive))
$$;
create or replace function public.oasis_devotional_catalog(p_day date default null,p_before date default null,p_query text default '') returns jsonb
language sql stable security invoker set search_path='' as $$select oasis_private.devotional_catalog(p_day,p_before,p_query)$$;
revoke all on function oasis_private.devotional_available(date,text),oasis_private.devotional_catalog(date,date,text),public.oasis_devotional_catalog(date,date,text) from public,anon,authenticated;
grant execute on function oasis_private.devotional_catalog(date,date,text),public.oasis_devotional_catalog(date,date,text) to anon,authenticated;

create or replace function oasis_private.devotional_event(p_id uuid,p_kind text) returns void
language plpgsql security definer set search_path='' as $$
begin
 if p_kind not in ('open','share') or not exists(select 1 from oasis_private.devotionals where id=p_id and oasis_private.devotional_available(publish_day,state)) then return;end if;
 insert into oasis_private.devotional_activity(day,devotional_id,opens,shares)
 values((now() at time zone 'Africa/Lagos')::date,p_id,(p_kind='open')::int,(p_kind='share')::int)
 on conflict(day,devotional_id) do update set opens=least(1000000,devotional_activity.opens+excluded.opens),shares=least(1000000,devotional_activity.shares+excluded.shares);
end $$;
create or replace function public.oasis_devotional_event(p_id uuid,p_kind text) returns void
language sql security invoker set search_path='' as $$select oasis_private.devotional_event(p_id,p_kind)$$;
revoke all on function oasis_private.devotional_event(uuid,text),public.oasis_devotional_event(uuid,text) from public,anon,authenticated;
grant execute on function oasis_private.devotional_event(uuid,text),public.oasis_devotional_event(uuid,text) to anon,authenticated;

create or replace function oasis_private.devotional_report(p_from date,p_to date) returns jsonb
language sql stable security definer set search_path='' as $$
 with activity as (select devotional_id,sum(opens) opens,sum(shares) shares from oasis_private.devotional_activity where day between p_from and p_to group by devotional_id),
 reads as (select devotional_id,count(*) filter(where (read_at at time zone 'Africa/Lagos')::date between p_from and p_to) reads,count(*) filter(where (saved_at at time zone 'Africa/Lagos')::date between p_from and p_to) saves from oasis_private.devotional_reading group by devotional_id),
 rank as (select d.id,d.title,d.publish_day,coalesce(a.opens,0) opens,coalesce(a.shares,0) shares,coalesce(r.reads,0) reads,coalesce(r.saves,0) saves from oasis_private.devotionals d left join activity a on d.id=a.devotional_id left join reads r on d.id=r.devotional_id where d.state='approved' and (coalesce(a.opens,0)+coalesce(a.shares,0)+coalesce(r.reads,0)+coalesce(r.saves,0)>0 or d.publish_day between p_from and p_to) order by reads desc,opens desc,d.publish_day desc limit 100),
 days as (select g::date as day from generate_series(p_from::timestamp,p_to::timestamp,interval '1 day') g)
 select jsonb_build_object(
 'opens',coalesce((select sum(opens) from activity),0),'shares',coalesce((select sum(shares) from activity),0),
 'reads',coalesce((select sum(reads) from reads),0),'saves',coalesce((select sum(saves) from reads),0),
 'active_readers',(select count(distinct user_id) from oasis_private.devotional_reading where (read_at at time zone 'Africa/Lagos')::date between p_from and p_to),
 'repeat_readers',(select count(*) from (select user_id from oasis_private.devotional_reading where (read_at at time zone 'Africa/Lagos')::date between p_from and p_to group by user_id having count(distinct (read_at at time zone 'Africa/Lagos')::date)>1) q),
 'top',coalesce((select jsonb_agg(to_jsonb(r) order by reads desc,opens desc,publish_day desc) from rank r),'[]'::jsonb),
 'daily',coalesce((select jsonb_agg(jsonb_build_object('day',d.day,'opens',coalesce((select sum(a.opens) from oasis_private.devotional_activity a where a.day=d.day),0),'reads',(select count(*) from oasis_private.devotional_reading r where (r.read_at at time zone 'Africa/Lagos')::date=d.day)) order by d.day) from days d),'[]'::jsonb))
$$;
revoke all on function oasis_private.devotional_report(date,date) from public,anon,authenticated;

create or replace function oasis_private.devotional_save_item(p jsonb,u uuid,force_draft boolean default false) returns uuid
language plpgsql security definer set search_path='' as $$
declare mid uuid:=nullif(p->>'id','')::uuid; old_row oasis_private.devotionals%rowtype; st text:=case when force_draft then 'draft' else coalesce(p->>'state','draft') end; d date:=nullif(p->>'publish_day','')::date;
begin
 if st not in ('draft','approved') then raise exception 'Invalid status';end if;
 if st='approved' and p->>'confirmed' is distinct from 'true' then raise exception 'Confirm that this devotional has been reviewed and approved';end if;
 if mid is not null then
  select * into old_row from oasis_private.devotionals where id=mid for update;
  if not found then raise exception 'Devotional not found';end if;
  if old_row.updated_at is distinct from nullif(p->>'expected_updated_at','')::timestamptz then raise exception 'This devotional changed. Refresh to edit.';end if;
  if old_row.notified_at is not null and old_row.publish_day is distinct from d then raise exception 'The date cannot be changed after a notification was sent';end if;
 end if;
 if mid is null then
  insert into oasis_private.devotionals(title,scripture_ref,scripture_text,message,prayer,declaration,further_reading,source_book,source_author,source_point,publish_day,state,created_by)
  values(trim(coalesce(p->>'title','')),trim(coalesce(p->>'scripture_ref','')),trim(coalesce(p->>'scripture_text','')),trim(coalesce(p->>'message','')),trim(coalesce(p->>'prayer','')),trim(coalesce(p->>'declaration','')),trim(coalesce(p->>'further_reading','')),trim(coalesce(p->>'source_book','')),trim(coalesce(p->>'source_author','')),nullif(p->>'source_point','')::int,d,st,u) returning id into mid;
 else
  update oasis_private.devotionals set title=trim(coalesce(p->>'title','')),scripture_ref=trim(coalesce(p->>'scripture_ref','')),scripture_text=trim(coalesce(p->>'scripture_text','')),message=trim(coalesce(p->>'message','')),prayer=trim(coalesce(p->>'prayer','')),declaration=trim(coalesce(p->>'declaration','')),further_reading=trim(coalesce(p->>'further_reading','')),source_book=trim(coalesce(p->>'source_book','')),source_author=trim(coalesce(p->>'source_author','')),source_point=nullif(p->>'source_point','')::int,publish_day=d,state=st,updated_at=now() where id=mid;
 end if;
 return mid;
end $$;
revoke all on function oasis_private.devotional_save_item(jsonb,uuid,boolean) from public,anon,authenticated;

create or replace function oasis_private.devotional_dispatch(a text,p jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); mid uuid; item jsonb; n int:=0; dt date:=(now() at time zone 'Africa/Lagos')::date; f date; t date;
begin
 if u is null or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null and not coalesce(is_anonymous,false)) or not oasis_private.mfa_ok() then raise exception 'Sign in and complete verification' using errcode='42501';end if;
 if a in ('member','read','save','unsave','preferences') then
  if not exists(select 1 from oasis_private.portal_accounts where user_id=u and state='approved') then raise exception 'Your My Oasis account must be approved' using errcode='42501';end if;
  if a='member' then
   return jsonb_build_object('enabled',coalesce((select enabled from oasis_private.devotional_preferences where user_id=u),true),
    'items',coalesce((select jsonb_agg(to_jsonb(r) order by r.publish_day desc) from (select d.id,d.title,d.scripture_ref,d.publish_day,s.saved_at,s.read_at from oasis_private.devotional_reading s join oasis_private.devotionals d on d.id=s.devotional_id where s.user_id=u and oasis_private.devotional_available(d.publish_day,d.state) and (s.saved_at is not null or s.read_at is not null) order by d.publish_day desc limit 2000) r),'[]'::jsonb));
  elsif a='preferences' then
   insert into oasis_private.devotional_preferences(user_id,enabled) values(u,coalesce((p->>'enabled')::boolean,false)) on conflict(user_id) do update set enabled=excluded.enabled;
   if not coalesce((p->>'enabled')::boolean,false) then update oasis_private.connect_notices set push_enabled=false where user_id=u and kind='devotional' and due_at>=now()-interval '24 hours';end if;
   return '{"ok":true}';
  end if;
  mid:=nullif(p->>'id','')::uuid;
  if not exists(select 1 from oasis_private.devotionals where id=mid and oasis_private.devotional_available(publish_day,state)) then raise exception 'Devotional is not available';end if;
  if a='read' then insert into oasis_private.devotional_reading(user_id,devotional_id,read_at) values(u,mid,now()) on conflict(user_id,devotional_id) do update set read_at=coalesce(devotional_reading.read_at,excluded.read_at);
  elsif a='save' then insert into oasis_private.devotional_reading(user_id,devotional_id,saved_at) values(u,mid,now()) on conflict(user_id,devotional_id) do update set saved_at=coalesce(devotional_reading.saved_at,excluded.saved_at);
  else update oasis_private.devotional_reading set saved_at=null where user_id=u and devotional_id=mid;end if;
  return '{"ok":true}';
 end if;
 if oasis_private.my_role() not in ('owner','editor') or oasis_private.my_role() is null then raise exception 'Authorised content administrator required' using errcode='42501';end if;
 if a='admin_list' then
  return jsonb_build_object('today',dt,'notifications_enabled',(select notifications_enabled from oasis_private.devotional_settings where id),
   'items',coalesce((select jsonb_agg(to_jsonb(r)-'created_by' order by r.publish_day nulls last,r.source_point nulls last,r.created_at desc) from (select * from oasis_private.devotionals order by publish_day nulls last,source_point nulls last,created_at desc limit 2000) r),'[]'::jsonb));
 elsif a='admin_save' then mid:=oasis_private.devotional_save_item(p,u,false);return jsonb_build_object('id',mid);
 elsif a='import' then
  if jsonb_typeof(p->'items') is distinct from 'array' or jsonb_array_length(p->'items') not between 1 and 100 then raise exception 'Import 1–100 entries at a time';end if;
  for item in select value from jsonb_array_elements(p->'items') loop
   if jsonb_typeof(item) is distinct from 'object' or item?'id' then raise exception 'Imports must be new entries';end if;
   if nullif(item->>'source_point','') is not null and trim(coalesce(item->>'source_book',''))<>'' and exists(select 1 from oasis_private.devotionals where lower(source_book)=lower(trim(item->>'source_book')) and source_point=(item->>'source_point')::int) then continue;end if;
   perform oasis_private.devotional_save_item(item,u,true);n:=n+1;
  end loop;return jsonb_build_object('imported',n);
 elsif a='schedule_batch' then
  if p->>'confirmed' is distinct from 'true' or jsonb_typeof(p->'ids') is distinct from 'array' or jsonb_array_length(p->'ids') not between 1 and 100 then raise exception 'Approve 1–100 reviewed drafts';end if;
  f:=nullif(p->>'start_day','')::date;if f is null or f<dt then raise exception 'Choose today or a future starting date';end if;
  for item in select value from jsonb_array_elements(p->'ids') loop
   mid:=trim(both '"' from item::text)::uuid;
   update oasis_private.devotionals set state='approved',publish_day=f+n,updated_at=now() where id=mid and state='draft' and notified_at is null;
   if not found then raise exception 'Only current drafts can be batch scheduled';end if;n:=n+1;
  end loop;return jsonb_build_object('scheduled',n);
 elsif a='archive' then
  mid:=nullif(p->>'id','')::uuid;update oasis_private.devotionals set state='archived',updated_at=now() where id=mid;
  if not found then raise exception 'Devotional not found';end if;return '{"ok":true}';
 elsif a='configure' then
  if oasis_private.my_role() is distinct from 'owner' then raise exception 'Owner access required' using errcode='42501';end if;
  update oasis_private.devotional_settings set notifications_enabled=coalesce((p->>'enabled')::boolean,false) where id;return '{"ok":true}';
 elsif a='analytics' then
  f:=nullif(p->>'from','')::date;t:=nullif(p->>'to','')::date;
  if f is null or t is null or f>t or t>dt or t-f>365 then raise exception 'Choose up to 366 past days';end if;
  return oasis_private.devotional_report(f,t);
 end if;raise exception 'Unsupported devotional action';
end $$;
create or replace function public.oasis_devotional(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb
language sql security invoker set search_path='' as $$select oasis_private.devotional_dispatch(p_action,p_data)$$;
revoke all on function oasis_private.devotional_dispatch(text,jsonb),public.oasis_devotional(text,jsonb) from public,anon,authenticated;
grant execute on function oasis_private.devotional_dispatch(text,jsonb),public.oasis_devotional(text,jsonb) to authenticated;

-- Add the devotional message kind without changing the existing message types.
alter table oasis_private.connect_notices drop constraint connect_notices_kind_check;
alter table oasis_private.connect_notices add constraint connect_notices_kind_check check(kind in ('account','profile','welcome','registration','programme','birthday','bbc','unit','test','sermon','manual','devotional'));
-- Public devotional summaries can be included only for users who enabled push previews.
do $patch$ declare def text; patched text; begin
 select pg_get_functiondef('oasis_private.push_worker(text,text,jsonb)'::regprocedure) into def;
 patched:=replace(def,'''birthday'',''programme'',''registration'',''sermon'',''welcome''','''birthday'',''programme'',''registration'',''sermon'',''welcome'',''devotional''');
 if patched=def then raise exception 'Push preview allowlist changed; review migration';end if;
 execute patched;
end $patch$;
create or replace function oasis_private.devotional_release() returns int
language plpgsql security definer set search_path='' as $$
declare d oasis_private.devotionals%rowtype; local_now timestamp:=now() at time zone 'Africa/Lagos'; n int;
begin
 if local_now::time<time '05:00' or local_now::time>=time '06:00' or not exists(select 1 from oasis_private.devotional_settings where id and notifications_enabled) then return 0;end if;
 select * into d from oasis_private.devotionals where publish_day=local_now::date and state='approved' and notified_at is null for update;
 if not found then return 0;end if;
 insert into oasis_private.connect_notices(key,user_id,kind,title,body,email_state)
 select 'devotional:'||d.id||':'||a.user_id,a.user_id,'devotional',left('Daily devotional: '||d.title,220),left(d.scripture_ref||' — Read today’s devotional in My Oasis.',450),'not_requested'
 from oasis_private.portal_accounts a join auth.users u on u.id=a.user_id and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)
 left join oasis_private.devotional_preferences p on p.user_id=a.user_id
 where a.state='approved' and coalesce(p.enabled,true)
 on conflict(key) do nothing;
 get diagnostics n=row_count;
 update oasis_private.devotionals set notified_at=now(),notice_count=n where id=d.id;return n;
end $$;
revoke all on function oasis_private.devotional_release() from public,anon,authenticated;
-- Existing worker processes the queue; retries run only during the 05:00–05:59 WAT hour.
select cron.schedule('oasis-daily-devotional','*/5 4 * * *',$cron$select oasis_private.devotional_release();$cron$);
notify pgrst,'reload schema';
