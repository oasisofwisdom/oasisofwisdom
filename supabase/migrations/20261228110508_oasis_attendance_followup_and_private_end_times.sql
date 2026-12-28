create or replace function oasis_private.attendance_candidates(lo date,hi date)
returns table(slug text,event_date date,title text,kind text,starts_at timestamptz,ends_at timestamptz,unit_slug text,confirmed boolean,managed boolean)
language sql stable security definer set search_path='' as $$
 with dated as (
 select d.slug,d.event_date,d.title,d.kind,
 case when d.slug='weekly-0' then coalesce((select case when w.payload->>'time'~'^([01][0-9]|2[0-3]):[0-5][0-9]$' then (w.payload->>'time')::time end from public.content w where w.kind='weekly' and w.slug='weekly-0' and w.published),d.start_time)
 else coalesce(case when c.payload->'start_times'->>d.event_date::text~'^([01][0-9]|2[0-3]):[0-5][0-9]$' then (c.payload->'start_times'->>d.event_date::text)::time end,
 case when d.event_date::text=c.payload->>'start' and c.payload->>'time'~'^([01][0-9]|2[0-3]):[0-5][0-9]$' then (c.payload->>'time')::time end,d.start_time) end as st,
 d.end_time as et,d.unit_slug,true as confirmed,true as managed
 from oasis_private.attendance_diary d join public.content c on c.kind='event' and c.slug=d.source and c.published
 where d.event_date between lo and hi and d.event_date::text between c.payload->>'start' and coalesce(nullif(c.payload->>'end',''),c.payload->>'start')
 ), weekly as (
 select w.slug,g.d::date event_date,case when w.slug='weekly-0' then 'Sunday Worship Service' else w.title end,w.kind,(c.payload->>'time')::time st,w.end_time et,w.unit_slug,true confirmed,true managed
 from oasis_private.attendance_weekly w join public.content c on c.kind='weekly' and c.slug=w.source and c.published
 cross join generate_series(lo::timestamp,hi::timestamp,interval '1 day') g(d)
 where extract(dow from g.d)=w.weekday and c.payload->>'time'~'^([01][0-9]|2[0-3]):[0-5][0-9]$'
 and not exists(select 1 from dated x where x.slug=w.slug and x.event_date=g.d::date)
 ), manual as (
 select c.slug,g.d::date event_date,c.title,'event'::text kind,case when coalesce(c.payload->'start_times'->>g.d::date::text,case when g.d::date::text=c.payload->>'start' then c.payload->>'time' end)~'^([01][0-9]|2[0-3]):[0-5][0-9]$' then coalesce(c.payload->'start_times'->>g.d::date::text,case when g.d::date::text=c.payload->>'start' then c.payload->>'time' end)::time else time '00:00' end st,null::time et,null::text unit_slug,coalesce(coalesce(c.payload->'start_times'->>g.d::date::text,case when g.d::date::text=c.payload->>'start' then c.payload->>'time' end)~'^([01][0-9]|2[0-3]):[0-5][0-9]$',false) confirmed,false managed
 from public.content c cross join generate_series(lo::timestamp,hi::timestamp,interval '1 day') g(d)
 where c.kind='event' and c.published and g.d::date::text between c.payload->>'start' and coalesce(nullif(c.payload->>'end',''),c.payload->>'start')
 and not exists(select 1 from oasis_private.attendance_calendar_exclusions x where x.slug=c.slug)
 )
 select x.slug,x.event_date,x.title,x.kind,(x.event_date+x.st) at time zone 'Africa/Lagos',
 case when x.et is not null then ((x.event_date+case when x.et<=x.st then 1 else 0 end)+x.et) at time zone 'Africa/Lagos' end,
 x.unit_slug,x.confirmed,x.managed from (select * from dated union all select * from weekly union all select * from manual) x
$$;
create or replace function oasis_private.diary_reports(a text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); r text:=oasis_private.my_role(); dep text:=left(coalesce(p->>'unit',''),100); pid uuid; ctype text:=coalesce(p->>'type','programme'); reason text:=trim(coalesce(p->>'reason',''));
begin
 if u is null or not oasis_private.mfa_ok() or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null and not coalesce(is_anonymous,false)) then raise exception 'Verified account required' using errcode='42501';end if;
 if jsonb_typeof(p) is distinct from 'object' or octet_length(p::text)>3000 then raise exception 'Invalid request';end if;
 if a in ('unit_sessions','unit_roster') then
  if dep='' or not oasis_private.connect_unit_access(dep,true) then raise exception 'Department leader access required' using errcode='42501';end if;
  if a='unit_sessions' then
   return coalesce((select jsonb_agg(to_jsonb(x) order by x.starts_at desc,x.title) from (select e.id,e.title,e.starts_at,'programme'::text type from oasis_private.ops_programmes e where not e.archived and not e.attendance_test and e.start_time_confirmed and e.starts_at between now()-interval '365 days' and now() and (e.kind='service' or e.attendance_unit_slug=dep or (e.attendance_unit_slug is null and e.published)) union all select e.id,e.title,e.starts_at,'unit'::text type from oasis_private.connect_unit_events e where e.unit_slug=dep and e.starts_at between now()-interval '365 days' and now()) x),'[]');
  end if;
  pid:=(p->>'programme_id')::uuid;
  if ctype='unit' then
   if not exists(select 1 from oasis_private.connect_unit_events e where e.id=pid and e.unit_slug=dep and e.starts_at<=now()) then raise exception 'Session not available' using errcode='42501';end if;
   return coalesce((select jsonb_agg(jsonb_build_object('name',m.full_name,'attended_at',t.recorded_at) order by m.full_name) from oasis_private.ops_units d join public.members m on m.id=d.member_id left join oasis_private.connect_unit_attendance t on t.member_id=m.id and t.event_id=pid where d.unit_slug=dep and d.status='active'),'[]');
  end if;
  if not exists(select 1 from oasis_private.ops_programmes e where e.id=pid and not e.archived and not e.attendance_test and e.start_time_confirmed and e.starts_at<=now() and (e.kind='service' or e.attendance_unit_slug=dep or (e.attendance_unit_slug is null and e.published))) then raise exception 'Session not available' using errcode='42501';end if;
  return coalesce((select jsonb_agg(jsonb_build_object('name',m.full_name,'attended_at',t.attended_at) order by m.full_name) from oasis_private.ops_units d join public.members m on m.id=d.member_id left join oasis_private.ops_participants t on t.member_id=m.id and t.programme_id=pid where d.unit_slug=dep and d.status='active'),'[]');
 end if;
 if not coalesce(r in ('owner','events','usher'),false) then raise exception 'Attendance staff access required' using errcode='42501';end if;
 pid:=(p->>'programme_id')::uuid;
 if a='staff_roster' then
  if not exists(select 1 from oasis_private.ops_programmes e where e.id=pid and not e.archived and (not e.attendance_test or r in ('owner','events'))) then raise exception 'Session not available' using errcode='42501';end if;
  return coalesce((select jsonb_agg(jsonb_build_object('name',t.display_name,'attended_at',t.attended_at,'method',coalesce(t.attendance_entry_source,t.attendance_method),'code',case when m.membership_number is not null then 'OWBC-'||lpad(m.membership_number::text,greatest(2,length(m.membership_number::text)),'0') end) order by t.display_name) from oasis_private.ops_participants t left join public.members m on m.id=t.member_id where t.programme_id=pid and t.attended_at is not null),'[]');
 elsif a='staff_late' then
  if r not in ('owner','events') then raise exception 'Programme administrator required' using errcode='42501';end if;
  if length(reason) not between 3 and 250 then raise exception 'Enter the reason for this late entry';end if;
  return oasis_private.record_diary_member(pid,p->>'membership_number','late staff',reason);
 elsif a='staff_set_end' then
  if r not in ('owner','events') then raise exception 'Programme administrator required' using errcode='42501';end if;
  if coalesce(p->>'ends_at','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}[+]01:00$' then raise exception 'Enter the scheduled ending date and time (WAT)';end if;
  update oasis_private.ops_programmes set ends_at=(p->>'ends_at')::timestamptz,calendar_sync_locked=true where id=pid and not archived and not attendance_test and start_time_confirmed and not attendance_complete and (p->>'ends_at')::timestamptz>starts_at and (p->>'ends_at')::timestamptz<=starts_at+interval '48 hours';
  if not found then raise exception 'Enter an end time within 48 hours of the programme start';end if;
  insert into oasis_private.ops_audit(actor,object_type,row_key,action) values(u,'attendance',pid::text,'Confirmed scheduled end time');
  return '{"ok":true}';
 elsif a='staff_close' then
  if r not in ('owner','events') then raise exception 'Programme administrator required' using errcode='42501';end if;
  update oasis_private.ops_programmes set checkin_open=false,attendance_complete=true,calendar_sync_locked=true where id=pid and not archived and not attendance_test and starts_at<=now();
  if not found then raise exception 'Session not available';end if;
  insert into oasis_private.ops_audit(actor,object_type,row_key,action) values(u,'attendance',pid::text,'Closed attendance');
  return '{"ok":true}';
 end if;
 raise exception 'Unknown report action';
end $$;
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
  return coalesce((select jsonb_agg(to_jsonb(z) order by z.starts_at,z.title) from (select e.id,e.title,e.kind,e.starts_at,e.published,e.checkin_open,e.attendance_complete,e.checkin_code,e.attendance_test,e.start_time_confirmed,e.calendar_event_slug,e.ends_at,e.attendance_unit_slug,oasis_private.attendance_deadline(e) as checkin_deadline,(oasis_private.attendance_is_open(e)) as active,(select count(*) from oasis_private.ops_participants t where t.programme_id=e.id and t.attended_at is not null) as attended from oasis_private.ops_programmes e where not e.archived and (not e.attendance_test or r in ('owner','events')) and e.starts_at between now()-interval '365 days' and now()+interval '60 days' order by e.starts_at,e.title limit 2000) z),'[]');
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
  return coalesce((select jsonb_agg(jsonb_build_object('id',e.id,'title',e.title,'starts_at',e.starts_at,'code',e.checkin_code) order by e.starts_at) from oasis_private.ops_programmes e where (e.published or (e.attendance_test and r in ('owner','events'))) and (not e.attendance_test or (r in ('owner','events') and (e.starts_at at time zone 'Africa/Lagos')::date=(now() at time zone 'Africa/Lagos')::date)) and oasis_private.attendance_is_open(e)),'[]');
 elsif a='portal_session_info' then
  if acct.user_id is null or acct.state='declined' then raise exception 'Request your My Oasis account first';end if;
  select * into prog from oasis_private.ops_programmes e where e.checkin_code=(p->>'code')::uuid and (e.published or (e.attendance_test and r in ('owner','events'))) and (not e.attendance_test or r in ('owner','events')) and not e.archived;
  if not found then return jsonb_build_object('message','This attendance QR is not available.');end if;
  return jsonb_build_object('message',case when not prog.start_time_confirmed then 'The start time has not been confirmed. Ask an usher.' when prog.attendance_complete or not prog.checkin_open then 'Attendance is closed for '||prog.title||'.' when now()<prog.starts_at-interval '1 hour' then 'Check-in for '||prog.title||' opens '||to_char((prog.starts_at-interval '1 hour') at time zone 'Africa/Lagos','FMDD Mon YYYY, HH12:MI AM')||' WAT.' when now()>oasis_private.attendance_deadline(prog) then 'Self check-in has ended for '||prog.title||'. Ask an usher.' else 'Check-in is open.' end);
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
 if now()>(case when is_staff_action and not prog.attendance_schedule_managed then prog.starts_at+interval '24 hours' else oasis_private.attendance_deadline(prog) end) then raise exception 'Check-in for % has ended. Ask a programme administrator.',prog.title;end if;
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

select oasis_private.sync_calendar_attendance();
