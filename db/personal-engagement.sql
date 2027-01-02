-- Private, opt-in engagement and server-authoritative Lagos-day check-ins.
create table if not exists oasis_private.engagement_days (
 user_id uuid not null references auth.users(id) on delete cascade,
 day date not null,
 restored boolean not null default false,
 created_at timestamptz not null default now(),
 primary key(user_id,day)
);
create table if not exists oasis_private.engagement_preferences (
 user_id uuid primary key references auth.users(id) on delete cascade,
 wrapped_enabled boolean not null default false
);
create table if not exists oasis_private.engagement_events (
 user_id uuid not null references auth.users(id) on delete cascade,
 day date not null,
 kind text not null check(kind in ('audio','video','bible')),
 item text not null check(length(item) between 1 and 180),
 primary key(user_id,day,kind,item)
);
alter table oasis_private.engagement_days enable row level security;
alter table oasis_private.engagement_preferences enable row level security;
alter table oasis_private.engagement_events enable row level security;
revoke all on oasis_private.engagement_days,oasis_private.engagement_preferences,oasis_private.engagement_events from public,anon,authenticated;
create or replace function oasis_private.engagement_dispatch(a text,p jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 u uuid:=auth.uid(); d date:=(clock_timestamp() at time zone 'Africa/Lagos')::date;
 y integer:=extract(year from d)::integer; target_year integer;
 start_day date; end_day date; last_day date; cursor_day date; streak integer:=0; max_streak integer:=0;
 restored_count integer; checked boolean; enabled boolean; member_key uuid; k text; item_key text;
begin
 if u is null or not oasis_private.mfa_ok() or not exists(select 1 from auth.users au join oasis_private.portal_accounts pa on pa.user_id=au.id where au.id=u and au.email_confirmed_at is not null and not coalesce(au.is_anonymous,false) and pa.state<>'declined') then raise exception 'Verified My Oasis account required' using errcode='42501'; end if;
 if jsonb_typeof(p) is distinct from 'object' or octet_length(p::text)>2000 then raise exception 'Invalid request';end if;
 perform pg_advisory_xact_lock(hashtextextended(u::text,20270102));
 select coalesce((select wrapped_enabled from oasis_private.engagement_preferences where user_id=u),false) into enabled;
 if a='preference' then
  enabled:=coalesce((p->>'enabled')::boolean,false);
  insert into oasis_private.engagement_preferences(user_id,wrapped_enabled) values(u,enabled) on conflict(user_id) do update set wrapped_enabled=excluded.wrapped_enabled;
  if not enabled then delete from oasis_private.engagement_events where user_id=u;end if;
 elsif a='record' then
  k:=p->>'kind';item_key:=p->>'item';
  if k not in ('audio','video','bible') or item_key is null or length(item_key) not between 1 and 180 then raise exception 'Invalid engagement event';end if;
  if enabled then
   if (select count(*) from oasis_private.engagement_events where user_id=u and day=d)<250 then insert into oasis_private.engagement_events(user_id,day,kind,item) values(u,d,k,item_key) on conflict do nothing;end if;
  end if;
  return jsonb_build_object('ok',true,'enabled',enabled);
 elsif a='checkin' then
  insert into oasis_private.engagement_days(user_id,day) values(u,d) on conflict do nothing;
 elsif a='restore' then
  -- One missed calendar day; the next day's check-in has to be present. 3 restorations per missed day's year.
  if not exists(select 1 from oasis_private.engagement_days where user_id=u and day=d and not restored)
    or not exists(select 1 from oasis_private.engagement_days where user_id=u and day=d-2)
    or exists(select 1 from oasis_private.engagement_days where user_id=u and day=d-1)
    or (select count(*) from oasis_private.engagement_days where user_id=u and restored and extract(year from day)=extract(year from d-1))>=3
  then raise exception 'No eligible missed day to restore';end if;
  insert into oasis_private.engagement_days(user_id,day,restored) values(u,d-1,true);
 elsif a='wrapped' then
  target_year:=coalesce((p->>'year')::integer,y);
  if target_year<2027 or target_year>y then raise exception 'Choose an available year';end if;
  if not enabled then return jsonb_build_object('enabled',false);end if;
  start_day:=make_date(target_year,1,1);end_day:=make_date(target_year+1,1,1);
  select member_id into member_key from oasis_private.portal_accounts where user_id=u and state='approved';
  select coalesce(max(n),0) into max_streak from (select count(*)::integer n from (select day, day-(row_number() over(order by day))::integer as grp from oasis_private.engagement_days where user_id=u and day>=start_day and day<end_day) q group by grp) x;
  return jsonb_build_object('enabled',true,'year',target_year,'checkins',(select count(*) from oasis_private.engagement_days where user_id=u and day>=start_day and day<end_day and not restored),'longest_streak',max_streak,
   'restorations',(select count(*) from oasis_private.engagement_days where user_id=u and day>=start_day and day<end_day and restored),
   'audio_sermons',(select count(distinct item) from oasis_private.engagement_events where user_id=u and day>=start_day and day<end_day and kind='audio'),
   'video_sermons',(select count(distinct item) from oasis_private.engagement_events where user_id=u and day>=start_day and day<end_day and kind='video'),
   'bible_chapters',(select count(distinct item) from oasis_private.engagement_events where user_id=u and day>=start_day and day<end_day and kind='bible'),
   'devotionals',(select count(*) from oasis_private.devotional_reading where user_id=u and (read_at at time zone 'Africa/Lagos')::date>=start_day and (read_at at time zone 'Africa/Lagos')::date<end_day),
   'notes',(select count(*) from oasis_private.personal_journal where user_id=u and kind='note' and (created_at at time zone 'Africa/Lagos')::date>=start_day and (created_at at time zone 'Africa/Lagos')::date<end_day),
   'reading_plan_days',(select count(*) from oasis_private.ops_reading where user_id=u and plan_year=target_year),
   'services',(select count(distinct t.programme_id) from oasis_private.ops_participants t join oasis_private.ops_programmes pr on pr.id=t.programme_id where (t.user_id=u or (member_key is not null and t.member_id=member_key)) and t.attended_at is not null and t.attendance_superseded_by is null and not pr.attendance_test and (t.attended_at at time zone 'Africa/Lagos')::date>=start_day and (t.attended_at at time zone 'Africa/Lagos')::date<end_day));
 elsif a<>'status' then raise exception 'Unknown engagement action';end if;
 select max(day) into last_day from oasis_private.engagement_days where user_id=u and day<=d;
 checked:=last_day is not distinct from d;
 if last_day>=d-1 then cursor_day:=last_day;while exists(select 1 from oasis_private.engagement_days where user_id=u and day=cursor_day) loop streak:=streak+1;cursor_day:=cursor_day-1;end loop;end if;
 select count(*)::integer into restored_count from oasis_private.engagement_days where user_id=u and restored and extract(year from day)=y;
 return jsonb_build_object('day',d,'checked_in',checked,'streak',streak,'wrapped_enabled',enabled,'restorations_left',greatest(0,3-restored_count),'can_restore',checked and exists(select 1 from oasis_private.engagement_days where user_id=u and day=d-2) and not exists(select 1 from oasis_private.engagement_days where user_id=u and day=d-1) and (select count(*) from oasis_private.engagement_days where user_id=u and restored and extract(year from day)=extract(year from d-1))<3);
end $$;
revoke all on function oasis_private.engagement_dispatch(text,jsonb) from public,anon,authenticated;
grant execute on function oasis_private.engagement_dispatch(text,jsonb) to authenticated;
create or replace function public.oasis_engagement(action text,payload jsonb default '{}'::jsonb)
returns jsonb language sql security invoker set search_path='' as $$select oasis_private.engagement_dispatch(action,payload)$$;
revoke all on function public.oasis_engagement(text,jsonb) from public,anon,authenticated;
grant execute on function public.oasis_engagement(text,jsonb) to authenticated;
