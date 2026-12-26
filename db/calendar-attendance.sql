-- Preserve existing programme rows and participants. Calendar sessions are uniquely keyed per day.
alter table oasis_private.ops_programmes add column if not exists calendar_event_slug text;
alter table oasis_private.ops_programmes add column if not exists calendar_event_date date;
alter table oasis_private.ops_programmes add column if not exists start_time_confirmed boolean not null default true;
alter table oasis_private.ops_programmes add column if not exists calendar_sync_locked boolean not null default false;
alter table oasis_private.ops_programmes add column if not exists attendance_test boolean not null default false;
create unique index if not exists ops_programme_calendar_day_unique on oasis_private.ops_programmes(calendar_event_slug,calendar_event_date) where calendar_event_slug is not null;
create unique index if not exists ops_programme_test_day_unique on oasis_private.ops_programmes(calendar_event_date) where attendance_test;

create or replace function oasis_private.sync_calendar_attendance() returns integer language plpgsql security definer set search_path='' as $$
declare ev record; first_day date; last_day date; d date; t time; when_start timestamptz; confirmed boolean; local_today date:=(now() at time zone 'Africa/Lagos')::date; made int:=0; affected int;
begin
 perform pg_advisory_xact_lock(hashtextextended('oasis_calendar_attendance',0));
 -- Close past trial sessions without altering the participants or counting them as completed services.
 update oasis_private.ops_programmes set checkin_open=false,archived=true where attendance_test and not archived and calendar_event_date<local_today;
 for ev in select slug,title,description,payload from public.content where kind='event' and published and coalesce(payload->>'start','')~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$' loop
  begin
   first_day:=(ev.payload->>'start')::date;
   last_day:=coalesce(nullif(ev.payload->>'end','')::date,first_day);
   if last_day<first_day or first_day>local_today+30 or last_day<local_today then continue;end if;
   for d in select day::date from generate_series(greatest(first_day,local_today)::timestamp,least(last_day,local_today+30)::timestamp,interval '1 day') day loop
    -- A start time applies to the first date only; never guess the start of subsequent days.
    confirmed:=d=first_day and coalesce(ev.payload->>'time','')~'^([01][0-9]|2[0-3]):[0-5][0-9](:[0-5][0-9])?$';
    t:=case when confirmed then (ev.payload->>'time')::time else time '00:00' end;
    when_start:=(d+t) at time zone 'Africa/Lagos';
    -- Don't duplicate an existing independently created attendance session with the same title/date.
    if not exists(select 1 from oasis_private.ops_programmes e where not e.attendance_test and lower(trim(e.title))=lower(trim(ev.title)) and (e.starts_at at time zone 'Africa/Lagos')::date=d and e.calendar_event_slug is null) then
     insert into oasis_private.ops_programmes(title,kind,starts_at,description,published,registration_open,checkin_open,fee_copy,calendar_event_slug,calendar_event_date,start_time_confirmed)
     values(left(ev.title,200),'event',when_start,left(coalesce(ev.description,''),3000),confirmed,false,confirmed,'',ev.slug,d,confirmed)
     on conflict(calendar_event_slug,calendar_event_date) where calendar_event_slug is not null do nothing;
     get diagnostics affected=row_count;made:=made+affected;
    end if;
    -- Only unstarted, unmodified calendar sessions without participants follow scheduling changes.
    update oasis_private.ops_programmes e set title=left(ev.title,200),description=left(coalesce(ev.description,''),3000),starts_at=when_start,start_time_confirmed=confirmed,
       published=case when e.start_time_confirmed is distinct from confirmed then confirmed else e.published end,
       checkin_open=case when not confirmed then false when not e.start_time_confirmed then true else e.checkin_open end
    where e.calendar_event_slug=ev.slug and e.calendar_event_date=d and not e.attendance_test and not e.archived and not e.calendar_sync_locked and not e.attendance_complete
      and (e.starts_at>now() or not e.start_time_confirmed)
      and not exists(select 1 from oasis_private.ops_participants p where p.programme_id=e.id)
      and (e.title is distinct from left(ev.title,200) or e.description is distinct from left(coalesce(ev.description,''),3000) or e.starts_at is distinct from when_start or e.start_time_confirmed is distinct from confirmed);
   end loop;
  exception when invalid_datetime_format or datetime_field_overflow then
   -- Invalid calendar dates are not converted into invented sessions.
   continue;
  end;
 end loop;
 -- If a future published calendar date disappears, close only unused automatic rows; keep manual and attendance history.
 update oasis_private.ops_programmes e set checkin_open=false,archived=true,published=false where e.calendar_event_slug is not null and e.calendar_event_date>=local_today and not e.attendance_test and not e.archived and not e.calendar_sync_locked and not e.attendance_complete
 and not exists(select 1 from oasis_private.ops_participants p where p.programme_id=e.id)
 and not exists(select 1 from public.content c where c.kind='event' and c.slug=e.calendar_event_slug and c.published and (e.calendar_event_date::text between coalesce(c.payload->>'start','') and coalesce(nullif(c.payload->>'end',''),c.payload->>'start','')));
 return made;
end $$;
revoke all on function oasis_private.sync_calendar_attendance() from public,anon,authenticated;
CREATE OR REPLACE FUNCTION oasis_private.attendance_dispatch(a text, p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); r text; staff boolean; acct oasis_private.portal_accounts%rowtype; prog oasis_private.ops_programmes%rowtype; part oasis_private.ops_participants%rowtype; m public.members%rowtype; mid uuid; pid uuid; q text; n int; before_mark boolean; selected jsonb; x jsonb; allowed uuid[]:='{}'; results jsonb:='[]'; target_ids uuid[]:='{}'; target_user uuid; is_staff_action boolean; 
begin
 if u is null or not oasis_private.mfa_ok() or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null and not coalesce(is_anonymous,false)) then raise exception 'Sign in with your verified account' using errcode='42501';end if;
 if jsonb_typeof(p) is distinct from 'object' or octet_length(p::text)>10000 then raise exception 'Invalid attendance request';end if;
 r:=oasis_private.my_role();staff:=coalesce(r in ('owner','events','usher'),false);
 select * into acct from oasis_private.portal_accounts where user_id=u;
 if a in ('staff_sessions','staff_search','staff_checkin','staff_guest','staff_card','staff_stats','staff_start_now','staff_create','staff_close_test') and not staff then raise exception 'Attendance staff access required' using errcode='42501';end if;
 if a='staff_sessions' then
  perform oasis_private.sync_calendar_attendance();
  return coalesce((select jsonb_agg(to_jsonb(z) order by z.starts_at,z.title) from (select e.id,e.title,e.kind,e.starts_at,e.published,e.checkin_open,e.attendance_complete,e.checkin_code,e.attendance_test,e.start_time_confirmed,e.calendar_event_slug,(e.start_time_confirmed and e.checkin_open and not e.attendance_complete and now() between e.starts_at-interval '1 hour' and e.starts_at+interval '6 hours') as active,(select count(*) from oasis_private.ops_participants t where t.programme_id=e.id and t.attended_at is not null) as attended from oasis_private.ops_programmes e where not e.archived and (not e.attendance_test or r in ('owner','events')) and e.starts_at between now()-interval '90 days' and now()+interval '60 days' order by e.starts_at,e.title limit 250) z),'[]');
 elsif a='staff_start_now' then
  if r not in ('owner','events') then raise exception 'Only an owner or programme administrator may open an untimed programme' using errcode='42501';end if;
  update oasis_private.ops_programmes e set starts_at=now(),start_time_confirmed=true,calendar_sync_locked=true,published=true,checkin_open=true where id=(p->>'programme_id')::uuid and not archived and not attendance_complete and not attendance_test and not start_time_confirmed and (starts_at at time zone 'Africa/Lagos')::date=(now() at time zone 'Africa/Lagos')::date returning * into prog;
  if not found then raise exception 'Only today’s untimed programmes can be opened now';end if;
  return jsonb_build_object('id',prog.id);
 elsif a='staff_create' then
  if r not in ('owner','events') then raise exception 'Only an owner or programme administrator may create a programme' using errcode='42501';end if;
  q:=trim(coalesce(p->>'title',''));if length(q) not between 2 and 200 then raise exception 'Enter a programme title';end if;
  perform pg_advisory_xact_lock(hashtextextended('oasis_calendar_attendance',0));
  if exists(select 1 from oasis_private.ops_programmes e where not archived and not attendance_test and lower(trim(e.title))=lower(q) and (e.starts_at at time zone 'Africa/Lagos')::date=(now() at time zone 'Africa/Lagos')::date) then raise exception 'This programme already exists today; choose it from the list';end if;
  insert into oasis_private.ops_programmes(title,kind,starts_at,description,published,registration_open,checkin_open,fee_copy) values(q,'event',now(),'Impromptu programme',true,false,true,'') returning * into prog;
  return jsonb_build_object('id',prog.id);
 elsif a='staff_close_test' then
  if r not in ('owner','events') then raise exception 'Only authorised programme administrators may close the trial' using errcode='42501';end if;
  update oasis_private.ops_programmes set checkin_open=false,archived=true where id=(p->>'programme_id')::uuid and attendance_test;
  if not found then raise exception 'Trial session not found';end if;return '{"ok":true}';
 elsif a='staff_search' then
  q:=trim(coalesce(p->>'query',''));if length(q) not between 3 and 100 then return '[]';end if;
  return coalesce((select jsonb_agg(to_jsonb(z)) from (select n.full_name,oasis_private.membership_code(n.id) as code,n.details->>'member_group' as member_group from public.members n where upper(q)=oasis_private.membership_code(n.id) or strpos(lower(n.full_name),lower(q))>0 or (length(regexp_replace(q,'[^0-9]','','g'))>=7 and public.normalize_phone(q)=n.normalized_phone) order by n.full_name limit 12) z),'[]');
 elsif a='staff_card' then
  if r not in ('owner','events') then raise exception 'Only owner or programmes administrators can issue cards';end if;
  select * into m from public.members n where oasis_private.membership_code(n.id)=upper(trim(p->>'code'));if not found then raise exception 'Member not found';end if;
  return jsonb_build_object('name',m.full_name,'code',oasis_private.membership_code(m.id));
 elsif a='portal_card' then
  if acct.state is distinct from 'approved' or acct.member_id is null then return jsonb_build_object('card',null,'dependants','[]'::jsonb);end if;
  select * into m from public.members where id=acct.member_id;
  return jsonb_build_object('card',jsonb_build_object('name',m.full_name,'code',oasis_private.membership_code(m.id)),'dependants',coalesce((select jsonb_agg(jsonb_build_object('id',n.id,'name',n.full_name,'code',oasis_private.membership_code(n.id)) order by n.full_name) from public.members n where n.details->>'member_group' in ('Child','Teenager') and coalesce(n.details->>'guardian_verified_at','')<>'' and (n.details->>'guardian_member_id'=acct.member_id::text or n.details->'guardian_links' @> jsonb_build_array(jsonb_build_object('member_id',acct.member_id::text)))),'[]'));
 elsif a='portal_sessions' then
  if acct.user_id is null or acct.state='declined' then return '[]';end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id',e.id,'title',e.title,'starts_at',e.starts_at,'code',e.checkin_code) order by e.starts_at) from oasis_private.ops_programmes e where (e.published or (e.attendance_test and r in ('owner','events'))) and (not e.attendance_test or (r in ('owner','events') and (e.starts_at at time zone 'Africa/Lagos')::date=(now() at time zone 'Africa/Lagos')::date)) and e.start_time_confirmed and not e.archived and e.checkin_open and not e.attendance_complete and now() between e.starts_at-interval '1 hour' and e.starts_at+interval '6 hours'),'[]');
 elsif a='portal_session_info' then
  if acct.user_id is null or acct.state='declined' then raise exception 'Request your My Oasis account first';end if;
  select * into prog from oasis_private.ops_programmes e where e.checkin_code=(p->>'code')::uuid and (e.published or (e.attendance_test and r in ('owner','events'))) and (not e.attendance_test or r in ('owner','events')) and not e.archived;
  if not found then return jsonb_build_object('message','This attendance QR is not available.');end if;
  return jsonb_build_object('message',case when not prog.start_time_confirmed then 'The start time has not been confirmed. Ask an usher.' when prog.attendance_complete or not prog.checkin_open then 'Attendance is closed for '||prog.title||'.' when now()<prog.starts_at-interval '1 hour' then 'Check-in for '||prog.title||' opens '||to_char((prog.starts_at-interval '1 hour') at time zone 'Africa/Lagos','FMDD Mon YYYY, HH12:MI AM')||' WAT.' when now()>prog.starts_at+interval '6 hours' then 'Self check-in has ended for '||prog.title||'. Ask an usher.' else 'Check-in is open.' end);
 elsif a='staff_stats' then
  pid:=(p->>'programme_id')::uuid;
  if not exists(select 1 from oasis_private.ops_programmes e where e.id=pid and (not e.attendance_test or r in ('owner','events'))) then raise exception 'Session not available' using errcode='42501';end if;
  return jsonb_build_object('registered',(select count(*) from oasis_private.ops_participants where programme_id=pid),'attended',(select count(*) from oasis_private.ops_participants where programme_id=pid and attended_at is not null),'members',(select count(*) from oasis_private.ops_participants where programme_id=pid and attended_at is not null and member_id is not null),'unlinked',(select count(*) from oasis_private.ops_participants where programme_id=pid and attended_at is not null and member_id is null),'groups',coalesce((select jsonb_object_agg(g,c) from (select coalesce(nullif(n.details->>'member_group',''),'Unclassified') g,count(*) c from oasis_private.ops_participants t join public.members n on n.id=t.member_id where t.programme_id=pid and t.attended_at is not null group by 1) z),'{}'));
 elsif a not in ('staff_checkin','staff_guest','portal_checkin') then raise exception 'Unknown attendance action';end if;
 is_staff_action:=a<>'portal_checkin';
 if is_staff_action then
  select * into prog from oasis_private.ops_programmes e where e.id=(p->>'programme_id')::uuid and not e.archived for update;
 else
  if acct.user_id is null or acct.state='declined' then raise exception 'Request your My Oasis account first';end if;
  select * into prog from oasis_private.ops_programmes e where e.checkin_code=(p->>'code')::uuid and (e.published or (e.attendance_test and r in ('owner','events'))) and not e.archived for update;
 end if;
 if prog.id is null or (prog.attendance_test and not coalesce(r in ('owner','events'),false)) then raise exception 'Attendance session not available';end if;
 if prog.attendance_test and (prog.starts_at at time zone 'Africa/Lagos')::date<>(now() at time zone 'Africa/Lagos')::date then raise exception 'Today’s attendance trial has ended';end if;
 if not prog.start_time_confirmed then raise exception 'Start time not confirmed. Ask a programme administrator to open attendance.';end if;
 if prog.attendance_complete or not prog.checkin_open then raise exception 'Attendance has been closed for %. Ask a programme administrator.',prog.title;end if;
 if now()<prog.starts_at-interval '1 hour' then raise exception 'Check-in for % opens % WAT.',prog.title,to_char((prog.starts_at-interval '1 hour') at time zone 'Africa/Lagos','FMDD Mon YYYY, HH12:MI AM');end if;
 if now()>prog.starts_at+(case when is_staff_action then interval '24 hours' else interval '6 hours' end) then raise exception 'Check-in for % has ended. Ask a programme administrator.',prog.title;end if;
 perform pg_advisory_xact_lock(hashtextextended(prog.id::text,0));
 if a='staff_guest' then
  q:=trim(coalesce(p->>'name',''));if length(q) not between 2 and 200 then raise exception 'Enter guest full name';end if;
  if exists(select 1 from oasis_private.ops_participants t where t.programme_id=prog.id and lower(trim(t.display_name))=lower(q)) then raise exception 'A matching name exists for this session. Ask programme staff to review it.';end if;
  insert into oasis_private.ops_participants(programme_id,display_name,attended_at,attendance_method,payment_status) values(prog.id,q,now(),'staff',case when prog.fee_copy='' then 'not required' else 'pending' end);
  return jsonb_build_object('name',q,'already',false);
 elsif a='staff_checkin' then
  q:=upper(trim(coalesce(p->>'code','')));
  if q~'^OOW-[0-9A-F]{12}$' then
   select id into mid from public.members n where oasis_private.membership_code(n.id)=q;if not found then raise exception 'Membership ID not recognised';end if;
   target_ids:=array[mid];
  elsif q~'^[0-9A-F-]{36}$' then
   select * into part from oasis_private.ops_participants t where t.programme_id=prog.id and t.pass_code=q::uuid;
   if not found then raise exception 'Pass does not belong to this session';end if;
   before_mark:=part.attended_at is not null;
   update oasis_private.ops_participants set attended_at=coalesce(attended_at,now()),attendance_method=case when attended_at is null then 'staff' else attendance_method end where id=part.id;
   return jsonb_build_object('name',part.display_name,'already',before_mark);
  else raise exception 'Enter a valid membership ID or event pass';end if;
 else
  if acct.state='approved' and acct.member_id is not null then
   allowed:=array[acct.member_id]||coalesce((select array_agg(n.id) from public.members n where n.details->>'member_group' in ('Child','Teenager') and coalesce(n.details->>'guardian_verified_at','')<>'' and (n.details->>'guardian_member_id'=acct.member_id::text or n.details->'guardian_links' @> jsonb_build_array(jsonb_build_object('member_id',acct.member_id::text)))),'{}'::uuid[]);
   selected:=p->'members';
   if jsonb_typeof(selected) is distinct from 'array' or jsonb_array_length(selected) not between 1 and 20 then raise exception 'Choose family members present';end if;
   for x in select value from jsonb_array_elements(selected) loop
    mid:=(x#>>'{}')::uuid;if not(mid=any(allowed)) then raise exception 'You can only check in yourself and verified dependants' using errcode='42501';end if;
    if not(mid=any(target_ids)) then target_ids:=array_append(target_ids,mid);end if;
   end loop;
  else
   select * into part from oasis_private.ops_participants t where t.programme_id=prog.id and t.user_id=u;
   if not found then insert into oasis_private.ops_participants(programme_id,user_id,display_name,payment_status) values(prog.id,u,acct.display_name,case when prog.fee_copy='' then 'not required' else 'pending' end) returning * into part;end if;
   before_mark:=part.attended_at is not null;update oasis_private.ops_participants set attended_at=coalesce(attended_at,now()),attendance_method=case when attended_at is null then 'self QR' else attendance_method end where id=part.id;
   return jsonb_build_object('title',prog.title,'people',jsonb_build_array(jsonb_build_object('name',part.display_name,'already',before_mark)));
  end if;
 end if;
 foreach mid in array target_ids loop
  select * into m from public.members where id=mid;
  if not found then raise exception 'Member not found';end if;
  select user_id into target_user from oasis_private.portal_accounts where member_id=mid and state='approved';
  select count(*) into n from oasis_private.ops_participants t where t.programme_id=prog.id and (t.member_id=mid or (target_user is not null and t.user_id=target_user));
  if n>1 then raise exception 'Conflicting prior registrations. Ask programme administrators to reconcile them.';end if;
  select * into part from oasis_private.ops_participants t where t.programme_id=prog.id and (t.member_id=mid or (target_user is not null and t.user_id=target_user));
  if not found then
   insert into oasis_private.ops_participants(programme_id,member_id,user_id,display_name,payment_status) values(prog.id,mid,target_user,m.full_name,case when prog.fee_copy='' then 'not required' else 'pending' end) returning * into part;
  elsif part.member_id is not null and part.member_id<>mid then raise exception 'Existing registration belongs to another member';end if;
  before_mark:=part.attended_at is not null;
  update oasis_private.ops_participants set member_id=coalesce(member_id,mid),user_id=coalesce(user_id,target_user),attended_at=coalesce(attended_at,now()),attendance_method=case when attended_at is null then case when is_staff_action then 'staff' else 'self QR' end else attendance_method end where id=part.id;
  results:=results||jsonb_build_array(jsonb_build_object('name',m.full_name,'already',before_mark));
 end loop;
 return case when is_staff_action then results->0 else jsonb_build_object('title',prog.title,'people',results) end;
end $function$
;
-- Keep the trial out of the existing programme, member history, reports and registration flows.
do $$ declare d text; x text;begin
 select pg_get_functiondef('oasis_private.ops_dispatch(text,jsonb)'::regprocedure) into d;
 x:=replace(d,'where published and not archived and starts_at>=now()-interval ''1 day''','where published and not archived and start_time_confirmed and not attendance_test and starts_at>=now()-interval ''1 day''');
 x:=replace(x,'where t.user_id=u or (account.state=''approved'' and account.member_id is not null and t.member_id=account.member_id) order by e.starts_at','where not e.attendance_test and (t.user_id=u or (account.state=''approved'' and account.member_id is not null and t.member_id=account.member_id)) order by e.starts_at');
 x:=replace(x,'from oasis_private.ops_programmes e order by e.starts_at desc limit 250','from oasis_private.ops_programmes e where not e.attendance_test order by e.starts_at desc limit 250');
 x:=replace(x,'and published and not archived and registration_open and starts_at','and published and not archived and not attendance_test and start_time_confirmed and registration_open and starts_at');
 x:=replace(x,'and published and not archived and checkin_open and not attendance_complete and starts_at','and published and not archived and not attendance_test and start_time_confirmed and checkin_open and not attendance_complete and starts_at');
 x:=replace(x,'fee_copy=coalesce(p->>''fee_copy'','''') where e.id=target_id','fee_copy=coalesce(p->>''fee_copy'',''''),start_time_confirmed=true,calendar_sync_locked=true where e.id=target_id and not e.attendance_test');
 x:=replace(x,'where e.id=(p->>''id'')::uuid and p->>''operation'' in (''open'',''close'',''complete'',''archive'',''restore'');','where e.id=(p->>''id'')::uuid and not e.attendance_test and (p->>''operation''<>''open'' or e.start_time_confirmed) and p->>''operation'' in (''open'',''close'',''complete'',''archive'',''restore'');');
 if x=d or strpos(x,'not e.attendance_test')=0 then raise exception 'Programme filter patch failed';end if;
 execute x;
end $$;

-- One separate, unpublished trial for today's authorised administrators only.
insert into oasis_private.ops_programmes(title,kind,starts_at,description,published,registration_open,checkin_open,fee_copy,attendance_test,calendar_event_date)
values('TEST ONLY — Attendance trial','event',now(),'Temporary trial only. Excluded from real service reports and member attendance history.',false,false,true,'',true,(now() at time zone 'Africa/Lagos')::date)
on conflict(calendar_event_date) where attendance_test do nothing;
select oasis_private.sync_calendar_attendance();
-- Reuse existing scheduler; hourly calendar refresh handles published changes, with no external service.
select cron.schedule('oasis-sunday-attendance','5 * * * *','select oasis_private.ensure_sunday_attendance(); select oasis_private.sync_calendar_attendance()');
