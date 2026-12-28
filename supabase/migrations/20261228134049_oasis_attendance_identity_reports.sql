CREATE OR REPLACE FUNCTION oasis_private.diary_reports(a text, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); r text:=oasis_private.my_role(); dep text:=left(coalesce(p->>'unit',''),100); pid uuid; ctype text:=coalesce(p->>'type','programme'); reason text:=trim(coalesce(p->>'reason','')); dfrom date; dto date; target_code text; sid uuid; canonical uuid; review_s public.submissions%rowtype; target_s public.submissions%rowtype; entry oasis_private.ops_participants%rowtype; dest oasis_private.ops_participants%rowtype; linked uuid; new_number bigint;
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
 if a='staff_summary' then
  if r not in ('owner','events') then raise exception 'Programme administrator required' using errcode='42501';end if;
  dfrom:=(p->>'from')::date;dto:=(p->>'to')::date;
  if dfrom is null or dto is null or dto<dfrom or dto-dfrom>365 or dto>(now() at time zone 'Africa/Lagos')::date then raise exception 'Choose a period of up to 366 days ending today or earlier';end if;
  return coalesce((with actual as (
   select t.id,t.programme_id,t.member_id,t.guest_submission_id,t.attended_at,t.attendance_entry_source,
    coalesce(s.attendance_identity_id,s.id) identity_id,
    coalesce(s.data->>'attendance_category',case when s.form_slug='first-timer' then 'First-timer' when s.id is not null then 'Visitor' end) guest_kind,
    s.match_type='ambiguous' and s.duplicate_submission and s.status='new' as pending
   from oasis_private.ops_participants t join oasis_private.ops_programmes e on e.id=t.programme_id
   left join public.submissions s on s.id=t.guest_submission_id
   where t.attended_at is not null and t.attendance_superseded_by is null and not e.attendance_test and e.published and not e.archived
  ), first_seen as (
   select coalesce(s.attendance_identity_id,s.id) identity_id,
    min(coalesce(t.attended_at,t.original_guest_attended_at)) first_at,
    max(coalesce(t.attended_at,t.original_guest_attended_at)) last_at,count(distinct t.programme_id) visits,
    bool_or(t.member_id is not null or d.member_id is not null or oasis_private.attendance_verified_member(coalesce(s.attendance_identity_id,s.id)) is not null) converted
   from oasis_private.ops_participants t join oasis_private.ops_programmes e on e.id=t.programme_id
   join public.submissions s on s.id=t.guest_submission_id
   left join oasis_private.ops_participants d on d.id=t.attendance_superseded_by
   where not e.attendance_test and e.published and not e.archived and coalesce(t.attended_at,t.original_guest_attended_at) is not null
    and not (s.match_type='ambiguous' and s.duplicate_submission and s.status='new') group by 1
  ), sessions as (
   select e.id,(e.starts_at at time zone 'Africa/Lagos')::date as day,e.title,e.kind,e.attendance_complete complete,
    count(t.id) total,count(t.id) filter(where t.member_id is not null) members,
    count(t.id) filter(where t.member_id is null and t.guest_kind='Member without number') unregistered,
    count(t.id) filter(where t.member_id is null and t.guest_kind='First-timer') first_timers,
    count(t.id) filter(where t.member_id is null and t.guest_kind='Visitor') visitors,
    count(t.id) filter(where t.member_id is null and t.guest_kind is null) other,
    count(t.id) filter(where t.pending) review_pending,
    count(t.id) filter(where t.identity_id is not null and t.member_id is null and f.first_at<t.attended_at) as returning_visitors
   from oasis_private.ops_programmes e left join actual t on t.programme_id=e.id left join first_seen f on f.identity_id=t.identity_id
   where e.published and not e.archived and not e.attendance_test and e.start_time_confirmed and e.starts_at<=now()
    and (e.starts_at at time zone 'Africa/Lagos')::date between dfrom and dto
   group by e.id,e.starts_at,e.title,e.kind,e.attendance_complete
  ), cohort as (
   select f.*,coalesce(s.data->>'attendance_category',case when s.form_slug='first-timer' then 'First-timer' else 'Visitor' end) kind
   from first_seen f join public.submissions s on s.id=f.identity_id
   where (f.first_at at time zone 'Africa/Lagos')::date between dfrom and dto
  )
  select jsonb_build_object('sessions',coalesce((select jsonb_agg(to_jsonb(x) order by day,title) from sessions x),'[]'),
   'cohort',jsonb_build_object('new_visitors',(select count(*) from cohort where kind='Visitor'),'new_first_timers',(select count(*) from cohort where kind='First-timer'),
   'visitor_conversions',(select count(*) from cohort where kind='Visitor' and converted),'first_timer_conversions',(select count(*) from cohort where kind='First-timer' and converted),
   'not_returned_30_days',(select count(*) from cohort where kind in ('Visitor','First-timer') and visits=1 and not converted and last_at<now()-interval '30 days')))
  ),'{}');
 elsif a='staff_identity_history' then
  if r<>'owner' then raise exception 'Full-access administrator required' using errcode='42501';end if;
  target_code:=upper(trim(coalesce(p->>'code','')));
  if target_code~'^OWBC-V-[0-9]{1,18}$' then
   select coalesce(s.attendance_identity_id,s.id) into sid from public.submissions s where s.category='visitor' and s.registration_number=substring(target_code from 8)::bigint;
   linked:=oasis_private.attendance_verified_member(sid);
  elsif target_code~'^OWBC-[0-9]{1,18}$' then
   select m.id into linked from public.members m where m.membership_number=substring(target_code from 6)::bigint;
  else raise exception 'Enter a complete OWBC membership or visitor number';end if;
  if sid is null and linked is null then return '{"found":false}';end if;
  return jsonb_build_object('found',true,'name',coalesce((select m.full_name from public.members m where m.id=linked),(select s.data->>'full_name' from public.submissions s where s.id=sid)),
   'member_code',(select oasis_private.membership_code(m.id) from public.members m where m.id=linked),
   'visitor_code',(select oasis_private.visitor_code(s.registration_number) from public.submissions s where s.id=sid),
   'history',coalesce((select jsonb_agg(to_jsonb(x) order by x.starts_at desc,x.title) from (
    select distinct e.title,e.starts_at,e.attendance_complete complete,coalesce(t.attendance_entry_source,t.attendance_method) method
    from oasis_private.ops_participants t join oasis_private.ops_programmes e on e.id=t.programme_id
    left join public.submissions s on s.id=t.guest_submission_id
    where not e.attendance_test and not e.archived and t.attended_at is not null and t.attendance_superseded_by is null
     and ((linked is not null and t.member_id=linked) or (sid is not null and coalesce(s.attendance_identity_id,s.id)=sid))
   ) x),'[]'));
 elsif a='staff_identity_queue' then
  if r<>'owner' then raise exception 'Full-access administrator required' using errcode='42501';end if;
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (
   select s.id,s.data->>'full_name' name,s.data->>'phone' phone,s.data->>'email' email,s.data->>'attendance_category' kind,s.created_at,
   (select count(*) from oasis_private.ops_participants t where t.guest_submission_id=s.id and t.attended_at is not null) visits
   from public.submissions s where s.form_slug='attendance-visitor' and s.status='new' and s.match_type='ambiguous' and s.duplicate_submission order by s.created_at desc limit 200
  ) x),'[]');
 elsif a='staff_identity_resolve' then
  if r<>'owner' then raise exception 'Full-access administrator required' using errcode='42501';end if;
  if length(reason) not between 3 and 250 then raise exception 'Enter how identity was verified';end if;
  sid:=(p->>'submission_id')::uuid;
  select * into review_s from public.submissions s where s.id=sid and s.form_slug='attendance-visitor' and s.status='new' and s.match_type='ambiguous' and s.duplicate_submission;
  if not found then raise exception 'This identity review is no longer pending';end if;
  perform pg_advisory_xact_lock(hashtextextended('attendance-guest:'||oasis_private.member_name_key(review_s.data->>'full_name')||'|'||public.normalize_phone(review_s.data->>'phone'),0));
  select * into review_s from public.submissions s where s.id=sid and s.status='new' and s.match_type='ambiguous' and s.duplicate_submission for update;
  if not found then raise exception 'This identity review is no longer pending';end if;
  target_code:=upper(trim(coalesce(p->>'code','')));
  if target_code='' and p->>'decision'='distinct' then
   new_number:=nextval('oasis_private.visitor_registration_seq'::regclass);
   update public.submissions set registration_number=new_number,status='reviewed',reviewed_at=now(),match_type='new' where id=sid;
  elsif target_code~'^OWBC-V-[0-9]{1,18}$' and p->>'decision'='link' then
   select * into target_s from public.submissions s where s.category='visitor' and s.registration_number=substring(target_code from 8)::bigint and s.attendance_identity_id is null and s.status<>'archived' for update;
   if not found or target_s.id=sid then raise exception 'Existing visitor number not found';end if;
   canonical:=target_s.id; new_number:=target_s.registration_number;
   for entry in select t.* from oasis_private.ops_participants t where t.guest_submission_id=sid and t.attendance_superseded_by is null order by t.programme_id,t.id for update loop
    select * into dest from oasis_private.ops_participants t where t.programme_id=entry.programme_id and t.guest_submission_id=canonical for update;
    if found then
     update oasis_private.ops_participants set attended_at=case when attended_at is null then entry.attended_at when entry.attended_at is null then attended_at else least(attended_at,entry.attended_at) end where id=dest.id;
     update oasis_private.ops_participants set original_guest_attended_at=attended_at,attended_at=null,attendance_superseded_by=dest.id where id=entry.id;
    else
     update oasis_private.ops_participants set guest_submission_id=canonical where id=entry.id;
    end if;
   end loop;
   update public.submissions set attendance_identity_id=canonical,status='reviewed',reviewed_at=now(),match_type='repeat' where id=sid;
   linked:=oasis_private.attendance_verified_member(canonical);
   if linked is not null then perform oasis_private.reconcile_guest_attendance(linked);end if;
  elsif target_code~'^OWBC-[0-9]{1,18}$' and p->>'decision'='link' then
   select m.id into linked from public.members m where m.membership_number=substring(target_code from 6)::bigint;
   if linked is null then raise exception 'Existing membership number not found';end if;
   update public.submissions set member_id=linked,status='reviewed',reviewed_at=now(),match_type='contact_name' where id=sid;
   perform oasis_private.reconcile_guest_attendance(linked);
  else raise exception 'Choose a verified existing number or approve a distinct visitor';end if;
  insert into oasis_private.ops_audit(actor,object_type,row_key,action) values(u,'attendance',sid::text,left('Identity review: '||(p->>'decision')||' — '||reason,500));
  return jsonb_build_object('ok',true,'visitor_code',oasis_private.visitor_code(new_number));
 end if;
 pid:=(p->>'programme_id')::uuid;
 if a='staff_roster' then
  if not exists(select 1 from oasis_private.ops_programmes e where e.id=pid and not e.archived and (not e.attendance_test or r in ('owner','events'))) then raise exception 'Session not available' using errcode='42501';end if;
  return coalesce((select jsonb_agg(jsonb_build_object('name',t.display_name,'attended_at',t.attended_at,'method',coalesce(t.attendance_entry_source,t.attendance_method),'code',case when m.membership_number is not null then 'OWBC-'||lpad(m.membership_number::text,greatest(2,length(m.membership_number::text)),'0') when s.registration_number is not null then oasis_private.visitor_code(s.registration_number) end,'guest_kind',case when s.status='new' and s.match_type='ambiguous' and s.duplicate_submission then 'Identity review pending' when t.member_id is null then coalesce(s.data->>'attendance_category',case when s.form_slug='first-timer' then 'First-timer' else 'Visitor' end) end) order by t.display_name) from oasis_private.ops_participants t left join public.members m on m.id=t.member_id left join public.submissions s on s.id=t.guest_submission_id where t.programme_id=pid and t.attended_at is not null and t.attendance_superseded_by is null),'[]');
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
end $function$;
