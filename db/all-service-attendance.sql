-- Preserve all existing account and event checks; count each verified programme once using its Lagos service date.
CREATE OR REPLACE FUNCTION oasis_private.engagement_dispatch(a text, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 u uuid:=auth.uid(); d date:=(clock_timestamp() at time zone 'Africa/Lagos')::date;
 y integer:=extract(year from d)::integer; target_year integer;
 start_day date; end_day date; last_day date; cursor_day date; streak integer:=0; max_streak integer:=0;
 restored_count integer; streaks jsonb; checked boolean; enabled boolean; member_key uuid; k text; item_key text; week_start date; attended_weeks date[]; annual_total integer; sunday_total integer; service_breakdown jsonb; attendance_current integer:=0; attendance_total integer:=0; attendance_best integer:=0; week_cursor date; achievements jsonb;
begin
 if u is null or not oasis_private.mfa_ok() or not exists(select 1 from auth.users au join oasis_private.portal_accounts pa on pa.user_id=au.id where au.id=u and au.email_confirmed_at is not null and not coalesce(au.is_anonymous,false) and pa.state<>'declined') then raise exception 'Verified My Oasis account required' using errcode='42501'; end if;
 if jsonb_typeof(p) is distinct from 'object' or octet_length(p::text)>2000 then raise exception 'Invalid request';end if;
 perform pg_advisory_xact_lock(hashtextextended(u::text,20270102));
 select coalesce((select wrapped_enabled from oasis_private.engagement_preferences where user_id=u),true) into enabled;
 if a='preference' then
  enabled:=coalesce((p->>'enabled')::boolean,false);
  insert into oasis_private.engagement_preferences(user_id,wrapped_enabled) values(u,enabled) on conflict(user_id) do update set wrapped_enabled=excluded.wrapped_enabled;
  if not enabled then
   insert into oasis_private.engagement_events(user_id,day,kind,item) select distinct u,day,kind,'daily' from oasis_private.engagement_events where user_id=u and kind in ('audio','video','bible') on conflict do nothing;
   delete from oasis_private.engagement_events where user_id=u and kind in ('audio','video','bible') and item<>'daily';end if;
 elsif a='record' then
  k:=p->>'kind';item_key:=p->>'item';
  if k is null or k not in ('audio','video','bible','login','verse','prophetic') or item_key is null or length(item_key) not between 1 and 180 then raise exception 'Invalid engagement event';end if;
  if k='login' then item_key:='daily';end if;
  if k='prophetic' and not exists(select 1 from public.content c where c.kind='daily-prayer' and c.slug=item_key and c.published and c.payload->>'date'<=d::text and c.payload->>'facebook_url' ~ '^https://www\.facebook\.com/reel/[0-9]{5,30}$') then raise exception 'Choose a published prayer altar session';end if;
  if k='verse' then
   if item_key<>d::text then raise exception 'Only today’s verse qualifies';end if;
   insert into oasis_private.engagement_days(user_id,day)
   select u,d where exists(select 1 from oasis_private.engagement_events where user_id=u and day=d and kind='login') on conflict do nothing;
  end if;
  if not enabled and k in ('audio','video','bible') then item_key:='daily';end if;
  if k in ('login','verse') or (select count(*) from oasis_private.engagement_events where user_id=u and day=d)<250 then insert into oasis_private.engagement_events(user_id,day,kind,item) values(u,d,k,item_key) on conflict do nothing;end if;
  if k='login' and exists(select 1 from oasis_private.engagement_events where user_id=u and day=d and kind='verse') then
   insert into oasis_private.engagement_days(user_id,day) values(u,d) on conflict do nothing;
  end if;
  return jsonb_build_object('ok',true,'enabled',enabled);
 elsif a='checkin' then
  insert into oasis_private.engagement_events(user_id,day,kind,item) values(u,d,'login','daily') on conflict do nothing;
  if exists(select 1 from oasis_private.engagement_events where user_id=u and day=d and kind='verse') then insert into oasis_private.engagement_days(user_id,day) values(u,d) on conflict do nothing;end if;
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
with attended as (
 select distinct pr.id, (pr.starts_at at time zone 'Africa/Lagos')::date service_day, case
 when pr.calendar_event_slug='weekly-0' or pr.title ilike 'Sunday%Service%' then 'Sunday worship'
 when pr.calendar_event_slug='weekly-2' or pr.title ilike 'Solution Mountain%' then 'Solution Mountain'
 when pr.calendar_event_slug='weekly-3' or pr.title ilike 'Bible Study%' then 'Bible Study'
 when pr.calendar_event_slug='weekly-4' or pr.title ilike 'Intercessory Hour%' then 'Intercessory Hour'
 when pr.calendar_event_slug like 'altar-%' or pr.title ilike 'Altar of Miracles and Blessings%' then 'Altar of Miracles and Blessings'
 when pr.calendar_event_slug like 'grace-%' or pr.title ilike 'Grace for New Beginning%' then 'Grace for New Beginning'
 when pr.calendar_event_slug like 'youth-%' or pr.title ilike 'Oasis Youth Fellowship%' then 'Youth fellowship'
 when pr.title ilike '%Crossover%' then 'Crossover service'
 when pr.title ilike '%Altar of Prayer%' then 'Altar of Prayer'
 else 'Other church programmes' end as category
 from oasis_private.ops_participants t join oasis_private.ops_programmes pr on pr.id=t.programme_id
 where (t.user_id=u or (member_key is not null and t.member_id=member_key))
 and t.attended_at is not null and t.attendance_superseded_by is null and not pr.attendance_test
 and lower(trim(pr.title)) not in ('test','test service','test attendance')
 and (pr.starts_at at time zone 'Africa/Lagos')::date<=d
 )
 select coalesce(sum(n),0)::integer,coalesce(jsonb_object_agg(category,n),'{}'::jsonb) into annual_total,service_breakdown
 from (select category,count(*) n from attended where service_day>=start_day and service_day<end_day group by category) counts;
  return jsonb_build_object('enabled',true,'year',target_year,'checkins',(select count(*) from oasis_private.engagement_days where user_id=u and day>=start_day and day<end_day and not restored),'longest_streak',max_streak,
   'restorations',(select count(*) from oasis_private.engagement_days where user_id=u and day>=start_day and day<end_day and restored),
   'prophetic_prayer_days',(select count(distinct day) from oasis_private.engagement_events where user_id=u and day>=start_day and day<end_day and kind='prophetic'), 'daily_verses',(select count(distinct day) from oasis_private.engagement_events where user_id=u and day>=start_day and day<end_day and kind='verse'), 'audio_sermons',(select count(distinct item) from oasis_private.engagement_events where user_id=u and day>=start_day and day<end_day and kind='audio'),
   'video_sermons',(select count(distinct item) from oasis_private.engagement_events where user_id=u and day>=start_day and day<end_day and kind='video'),
   'bible_chapters',(select count(distinct item) from oasis_private.engagement_events where user_id=u and day>=start_day and day<end_day and kind='bible'),
   'devotionals',(select count(*) from oasis_private.devotional_reading where user_id=u and (read_at at time zone 'Africa/Lagos')::date>=start_day and (read_at at time zone 'Africa/Lagos')::date<end_day),
   'notes',(select count(*) from oasis_private.personal_journal where user_id=u and kind='note' and (created_at at time zone 'Africa/Lagos')::date>=start_day and (created_at at time zone 'Africa/Lagos')::date<end_day),
   'reading_plan_days',(select count(*) from oasis_private.ops_reading where user_id=u and plan_year=target_year),
   'services',annual_total,'service_breakdown',service_breakdown);
 elsif a<>'status' then raise exception 'Unknown engagement action';end if;
 select max(day) into last_day from oasis_private.engagement_days where user_id=u and day<=d;
 checked:=last_day is not distinct from d;
 if last_day>=d-1 then cursor_day:=last_day;while exists(select 1 from oasis_private.engagement_days where user_id=u and day=cursor_day) loop streak:=streak+1;cursor_day:=cursor_day-1;end loop;end if;
 select count(*)::integer into restored_count from oasis_private.engagement_days where user_id=u and restored and extract(year from day)=y;
 select jsonb_object_agg(category,jsonb_build_object('current',coalesce(current_streak,0),'today',coalesce(done,false))) into streaks
 from (select k.category,(select count(*) from (
  select day,day-(row_number() over(order by day))::int as grp from (select distinct day from oasis_private.engagement_events where user_id=u and kind=k.category and day<=d) z
 ) g where grp=(select day-(row_number() over(order by day))::int from (select distinct day from oasis_private.engagement_events where user_id=u and kind=k.category and day<=d) m order by day desc limit 1) and (select max(day) from oasis_private.engagement_events where user_id=u and kind=k.category and day<=d)>=d-1) as current_streak,
 exists(select 1 from oasis_private.engagement_events where user_id=u and day=d and kind=k.category) as done
 from (values('login'),('verse'),('bible'),('audio'),('video'),('prophetic')) k(category)) s;

 -- Attendance is derived from real, non-test church attendance; no client-provided attendance event is accepted.
 select member_id into member_key from oasis_private.portal_accounts where user_id=u and state='approved';
 week_start:=d-extract(dow from d)::integer;
 with attended as (
 select distinct pr.id, (pr.starts_at at time zone 'Africa/Lagos')::date service_day, case
 when pr.calendar_event_slug='weekly-0' or pr.title ilike 'Sunday%Service%' then 'Sunday worship'
 when pr.calendar_event_slug='weekly-2' or pr.title ilike 'Solution Mountain%' then 'Solution Mountain'
 when pr.calendar_event_slug='weekly-3' or pr.title ilike 'Bible Study%' then 'Bible Study'
 when pr.calendar_event_slug='weekly-4' or pr.title ilike 'Intercessory Hour%' then 'Intercessory Hour'
 when pr.calendar_event_slug like 'altar-%' or pr.title ilike 'Altar of Miracles and Blessings%' then 'Altar of Miracles and Blessings'
 when pr.calendar_event_slug like 'grace-%' or pr.title ilike 'Grace for New Beginning%' then 'Grace for New Beginning'
 when pr.calendar_event_slug like 'youth-%' or pr.title ilike 'Oasis Youth Fellowship%' then 'Youth fellowship'
 when pr.title ilike '%Crossover%' then 'Crossover service'
 when pr.title ilike '%Altar of Prayer%' then 'Altar of Prayer'
 else 'Other church programmes' end as category
 from oasis_private.ops_participants t join oasis_private.ops_programmes pr on pr.id=t.programme_id
 where (t.user_id=u or (member_key is not null and t.member_id=member_key))
 and t.attended_at is not null and t.attendance_superseded_by is null and not pr.attendance_test
 and lower(trim(pr.title)) not in ('test','test service','test attendance')
 and (pr.starts_at at time zone 'Africa/Lagos')::date<=d
 )
 select count(*)::integer,count(*) filter(where category='Sunday worship')::integer,
 coalesce(array_agg(distinct service_day-extract(dow from service_day)::integer),array[]::date[]),
 count(*) filter(where service_day>=make_date(y,1,1))::integer
 into attendance_total,sunday_total,attended_weeks,annual_total from attended;
 with attended as (
 select distinct pr.id, (pr.starts_at at time zone 'Africa/Lagos')::date service_day, case
 when pr.calendar_event_slug='weekly-0' or pr.title ilike 'Sunday%Service%' then 'Sunday worship'
 when pr.calendar_event_slug='weekly-2' or pr.title ilike 'Solution Mountain%' then 'Solution Mountain'
 when pr.calendar_event_slug='weekly-3' or pr.title ilike 'Bible Study%' then 'Bible Study'
 when pr.calendar_event_slug='weekly-4' or pr.title ilike 'Intercessory Hour%' then 'Intercessory Hour'
 when pr.calendar_event_slug like 'altar-%' or pr.title ilike 'Altar of Miracles and Blessings%' then 'Altar of Miracles and Blessings'
 when pr.calendar_event_slug like 'grace-%' or pr.title ilike 'Grace for New Beginning%' then 'Grace for New Beginning'
 when pr.calendar_event_slug like 'youth-%' or pr.title ilike 'Oasis Youth Fellowship%' then 'Youth fellowship'
 when pr.title ilike '%Crossover%' then 'Crossover service'
 when pr.title ilike '%Altar of Prayer%' then 'Altar of Prayer'
 else 'Other church programmes' end as category
 from oasis_private.ops_participants t join oasis_private.ops_programmes pr on pr.id=t.programme_id
 where (t.user_id=u or (member_key is not null and t.member_id=member_key))
 and t.attended_at is not null and t.attendance_superseded_by is null and not pr.attendance_test
 and lower(trim(pr.title)) not in ('test','test service','test attendance')
 and (pr.starts_at at time zone 'Africa/Lagos')::date<=d
 )
 select coalesce(jsonb_object_agg(category,n),'{}'::jsonb) into service_breakdown
 from (select category,count(*) n from attended where service_day>=make_date(y,1,1) group by category) counts;
 week_cursor:=case when week_start=any(attended_weeks) then week_start else week_start-7 end;
 while week_cursor=any(attended_weeks) loop attendance_current:=attendance_current+1;week_cursor:=week_cursor-7;end loop;
 select coalesce(max(n),0) into attendance_best from (select count(*)::integer n from (select a.day,a.day-7*(row_number() over(order by a.day))::integer grp from unnest(attended_weeks) a(day)) g group by grp) q;
 streaks:=streaks||jsonb_build_object('attendance',jsonb_build_object('current',attendance_current,'best',attendance_best,'this_week',week_start=any(attended_weeks),'total',attendance_total,'this_year',annual_total,'breakdown',service_breakdown));
 -- Achievements are lifetime totals except completion of a single 365-day plan.
 select jsonb_build_object(
 'scripture_books',(select count(distinct split_part(item,':',1)) from oasis_private.engagement_events where user_id=u and kind='bible' and item ~ '^[A-Z0-9]{3}:[0-9]+$'),
 'prayer_days',(select count(distinct day) from oasis_private.engagement_events where user_id=u and kind='prophetic'),
 'audio_sermons',(select count(distinct item) from oasis_private.engagement_events where user_id=u and kind='audio' and item<>'daily'),
 'books_completed',(select count(*) from oasis_private.library_reading where user_id=u and reading_state='completed'),
 'plan_days',(select coalesce(max(n),0) from (select count(*) n from oasis_private.ops_reading where user_id=u group by plan_year) q),
 'sunday_services',sunday_total,'church_services',attendance_total) into achievements;
 return jsonb_build_object('achievements',achievements,'categories',streaks,'day',d,'checked_in',checked,'streak',streak,'wrapped_enabled',enabled,'restorations_left',greatest(0,3-restored_count),'can_restore',checked and exists(select 1 from oasis_private.engagement_days where user_id=u and day=d-2) and not exists(select 1 from oasis_private.engagement_days where user_id=u and day=d-1) and (select count(*) from oasis_private.engagement_days where user_id=u and restored and extract(year from day)=extract(year from d-1))<3);
end $function$;
