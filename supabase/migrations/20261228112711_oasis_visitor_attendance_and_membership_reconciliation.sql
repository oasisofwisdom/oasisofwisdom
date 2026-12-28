-- Use the existing visitor registration sequence and form inbox; guest contact details are not exposed to anonymous readers.
alter table public.submissions add column if not exists attendance_identity_id uuid references public.submissions(id) on delete set null;
alter table public.submissions drop constraint registration_number_valid;
alter table public.submissions add constraint registration_number_valid check (registration_number is null or (registration_number>0 and ((category='membership' and form_slug in ('member-update','youth-update')) or (category='visitor' and form_slug in ('first-timer','attendance-visitor')))));
alter table oasis_private.ops_participants add column if not exists guest_submission_id uuid references public.submissions(id) on delete set null,
 add column if not exists attendance_superseded_by uuid references oasis_private.ops_participants(id) on delete set null,
 add column if not exists original_guest_attended_at timestamptz;
create unique index if not exists ops_participants_guest_session_unique on oasis_private.ops_participants(programme_id,guest_submission_id) where guest_submission_id is not null;
create index if not exists ops_participants_guest_submission_idx on oasis_private.ops_participants(guest_submission_id) where guest_submission_id is not null;
create index if not exists submissions_attendance_identity_idx on public.submissions(attendance_identity_id) where attendance_identity_id is not null;
insert into public.forms(slug,title,description,category,fields,active,version)
values('attendance-visitor','Attendance visitor details','Brief attendance details for members without an ID, first-timers and visitors.','visitor',
'[{"key":"full_name","label":"Full name","type":"text","required":true},{"key":"phone","label":"Phone number","type":"tel","required":true},{"key":"email","label":"Email address (if available)","type":"email","required":false},{"key":"attendance_category","label":"Visitor type","type":"select","required":true,"options":["Member without number","First-timer","Visitor"]}]'::jsonb,true,1)
on conflict(slug) do nothing;

create or replace function oasis_private.find_guest_identity(n text,ph text,em text,exclude_id uuid default null) returns uuid
language sql stable security definer set search_path='' as $$
 select s.id from public.submissions s where s.category='visitor' and s.form_slug in ('first-timer','attendance-visitor')
 and s.attendance_identity_id is null and s.id is distinct from exclude_id
 and oasis_private.member_name_key(s.data->>'full_name')=oasis_private.member_name_key(n)
 and public.normalize_phone(s.data->>'phone')=public.normalize_phone(ph)
 and lower(trim(coalesce(s.data->>'email','')))=lower(trim(coalesce(em,'')))
 and length(public.normalize_phone(ph))>=7 and oasis_private.member_name_key(n)<>''
 order by (s.registration_number is not null) desc,s.created_at,s.id limit 1
$$;
create or replace function oasis_private.visitor_code(n bigint) returns text language sql immutable strict set search_path='' as $$
 select 'OWBC-V-'||lpad(n::text,greatest(3,length(n::text)),'0')
$$;
create or replace function oasis_private.unique_attendance_member(n text,ph text,em text) returns uuid
language sql stable security definer set search_path='' as $$
 select case when count(*)=1 then (array_agg(m.id))[1] end from public.members m
 where length(public.normalize_phone(ph))>=7 and trim(coalesce(em,''))<>''
 and m.normalized_phone=public.normalize_phone(ph)
 and oasis_private.member_name_key(m.full_name)=oasis_private.member_name_key(n)
 and lower(trim(coalesce(m.email,'')))=lower(trim(em))
$$;
-- Keep all historical rows. If a guest and member entry were made for the same programme,
-- retain the duplicate's original timestamp and link to the canonical attendance record.
create or replace function oasis_private.reconcile_guest_attendance(mid uuid) returns integer language plpgsql security definer set search_path='' as $$
declare m public.members%rowtype; g record; dest oasis_private.ops_participants%rowtype; target_user uuid; n integer:=0; other_count int;
begin
 select * into m from public.members where id=mid;if not found then return 0;end if;
 perform pg_advisory_xact_lock(hashtextextended('attendance-member:'||mid::text,0));
 select a.user_id into target_user from oasis_private.portal_accounts a where a.member_id=mid and a.state='approved' order by a.user_id limit 1;
 for g in
  select t.* from oasis_private.ops_participants t join public.submissions s on s.id=t.guest_submission_id
  where t.member_id is null and t.attendance_superseded_by is null and t.attended_at is not null and t.user_id is null
  and (s.member_id is null or s.member_id=mid)
  and not exists(select 1 from public.submissions other where other.attendance_identity_id=s.id and other.member_id is not null and other.member_id<>mid and other.status in ('reviewed','merged'))
  and (s.member_id=mid and s.status in ('reviewed','merged') or
    (s.member_id is null or s.member_id=mid) and oasis_private.unique_attendance_member(s.data->>'full_name',s.data->>'phone',s.data->>'email')=mid
    or exists(select 1 from public.submissions f where f.attendance_identity_id=s.id and f.member_id=mid and f.status in ('reviewed','merged')))
  order by t.programme_id,t.id for update of t
 loop
  select count(*) into other_count from oasis_private.ops_participants t where t.programme_id=g.programme_id and t.attendance_superseded_by is null and (t.member_id=mid or (target_user is not null and t.user_id=target_user));
  if other_count>1 then continue;end if;
  select * into dest from oasis_private.ops_participants t where t.programme_id=g.programme_id and t.attendance_superseded_by is null and (t.member_id=mid or (target_user is not null and t.user_id=target_user)) for update;
  if not found then
   update oasis_private.ops_participants set member_id=mid where id=g.id;
  elsif dest.member_id is not null and dest.member_id<>mid then continue;
  else
   update oasis_private.ops_participants set member_id=coalesce(member_id,mid),attended_at=case when attended_at is null then g.attended_at else least(attended_at,g.attended_at) end,
    attendance_method=case when attended_at is null then g.attendance_method else attendance_method end,
    attendance_entry_source=case when attended_at is null then g.attendance_entry_source else attendance_entry_source end where id=dest.id;
   update oasis_private.ops_participants set original_guest_attended_at=attended_at,attended_at=null,attendance_superseded_by=dest.id where id=g.id;
  end if;
  n:=n+1;
 end loop;
 return n;
end $$;
create or replace function oasis_private.reconcile_attendance_member_trigger() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if tg_op='UPDATE' then
  if new.full_name is not distinct from old.full_name and new.normalized_phone is not distinct from old.normalized_phone and new.email is not distinct from old.email then return new;end if;
 end if;
 perform oasis_private.reconcile_guest_attendance(new.id);return new;
end $$;
create or replace function oasis_private.reconcile_attendance_submission_trigger() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.member_id is not null and new.status in ('reviewed','merged') and (new.member_id is distinct from old.member_id or new.status is distinct from old.status) then
  perform oasis_private.reconcile_guest_attendance(new.member_id);
 end if;return new;
end $$;
create or replace function oasis_private.reconcile_attendance_participant_trigger() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if pg_trigger_depth()=1 and new.member_id is not null and new.attended_at is not null and new.attendance_superseded_by is null then
  perform oasis_private.reconcile_guest_attendance(new.member_id);
 end if;return new;
end $$;
create trigger attendance_link_member after insert or update of full_name,phone,email on public.members for each row execute function oasis_private.reconcile_attendance_member_trigger();
create trigger attendance_link_review after update of member_id,status on public.submissions for each row execute function oasis_private.reconcile_attendance_submission_trigger();
create trigger attendance_link_checkin after insert or update of member_id,attended_at on oasis_private.ops_participants for each row execute function oasis_private.reconcile_attendance_participant_trigger();

create or replace function oasis_private.record_guest_attendance(pid uuid,p jsonb,by_code boolean) returns jsonb
language plpgsql security definer set search_path='' as $$
declare prog oasis_private.ops_programmes%rowtype; s public.submissions%rowtype; existing public.submissions%rowtype; sid uuid; full_name text; phone text; email text; kind text; n bigint; mid uuid; mnum bigint; part oasis_private.ops_participants%rowtype; before_mark boolean; result jsonb; f_version int;
begin
 select * into prog from oasis_private.ops_programmes where id=pid and published and not archived and not attendance_test for update;
 if not found or not oasis_private.attendance_is_open(prog) then return '{"ok":false,"message":"This attendance session is not available."}';end if;
 perform pg_advisory_xact_lock(hashtextextended(pid::text,0));
 if by_code then
  phone:=trim(coalesce(p->>'phone',''));
  if coalesce(p->>'visitor_code','')!~* '^OWBC-V-[0-9]{1,18}$' or phone!~'^[+0-9 ()-]{7,25}$' or length(public.normalize_phone(phone))<7 then return '{"ok":false,"message":"Check your visitor number and phone number, or ask an usher."}';end if;
  n:=regexp_replace(upper(p->>'visitor_code'),'^OWBC-V-','')::bigint;
  select * into s from public.submissions where category='visitor' and registration_number=n and public.normalize_phone(data->>'phone')=public.normalize_phone(phone);
  if not found then return '{"ok":false,"message":"Check your visitor number and phone number, or ask an usher."}';end if;
  full_name:=s.data->>'full_name';phone:=s.data->>'phone';email:=coalesce(s.data->>'email','');
  sid:=coalesce(s.attendance_identity_id,oasis_private.find_guest_identity(full_name,phone,email),s.id);
 else
  full_name:=trim(coalesce(p->>'full_name',''));phone:=trim(coalesce(p->>'phone',''));email:=lower(trim(coalesce(p->>'email','')));kind:=coalesce(p->>'kind','');
  if p->'consent' is distinct from 'true'::jsonb or coalesce(p->>'website','')<>'' or length(full_name) not between 2 and 150 or length(oasis_private.member_name_key(full_name))<2 or phone!~'^[+0-9 ()-]{7,25}$' or length(public.normalize_phone(phone))<7 or length(email)>254 or (email<>'' and email!~'^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$') or kind not in ('Member without number','First-timer','Visitor') then return '{"ok":false,"message":"Please enter your name, a valid phone number and email if available, and confirm the attendance notice."}';end if;
  perform pg_advisory_xact_lock(hashtextextended('attendance-guest:'||oasis_private.member_name_key(full_name)||'|'||public.normalize_phone(phone)||'|'||email,0));
  sid:=oasis_private.find_guest_identity(full_name,phone,email);
 end if;
 mid:=oasis_private.unique_attendance_member(full_name,phone,email);
 if sid is not null then
  select * into existing from public.submissions where id=sid;
  if existing.member_id is not null and existing.status in ('reviewed','merged') then mid:=existing.member_id;end if;
 end if;
 if mid is not null then
  select membership_number into mnum from public.members where id=mid;
  if mnum is not null then
   perform oasis_private.reconcile_guest_attendance(mid);
   result:=oasis_private.record_diary_member(pid,mnum::text,'permanent QR');
   -- Never expose the matched member's name, membership number, or account to public callers.
   return result;
  end if;
 end if;
 if sid is null then
  select version into f_version from public.forms where slug='attendance-visitor' and active;
  if f_version is null then return '{"ok":false,"message":"Visitor check-in is unavailable. Please ask an usher."}';end if;
  sid:=oasis_private.submit_form('attendance-visitor',f_version,jsonb_build_object('full_name',full_name,'phone',phone,'email',email,'attendance_category',kind),'',true);
 end if;
 select * into s from public.submissions where id=sid for update;
 if s.registration_number is null then
  n:=nextval('oasis_private.visitor_registration_seq'::regclass);
  update public.submissions set registration_number=n where id=sid;
 else n:=s.registration_number;end if;
 select * into part from oasis_private.ops_participants where programme_id=pid and guest_submission_id=sid;
 if found then
  if part.attendance_superseded_by is not null or part.attended_at is not null then return jsonb_build_object('ok',true,'already',true,'message','Attendance was already recorded.','visitor_code',oasis_private.visitor_code(n));end if;
  update oasis_private.ops_participants set attended_at=now(),attendance_method='self QR',attendance_entry_source='Visitor QR' where id=part.id;
 else
  insert into oasis_private.ops_participants(programme_id,guest_submission_id,display_name,attended_at,attendance_method,attendance_entry_source,payment_status)
  values(pid,sid,full_name,now(),'self QR','Visitor QR',case when prog.fee_copy='' then 'not required' else 'pending' end);
 end if;
 return jsonb_build_object('ok',true,'already',false,'message','Attendance recorded. Thank you!','visitor_code',oasis_private.visitor_code(n));
end $$;

-- Preserve the existing form-to-My-Oasis registration flow; a full first-timer form
-- uses the same visitor number if the contact identity already has a short attendance card.
create or replace function oasis_private.submit_registration(p_slug text,p_version integer,p_data jsonb,p_honeypot text default '',p_consent boolean default false) returns jsonb
language plpgsql security definer set search_path='' as $$
declare receipt_id uuid; canonical uuid; n bigint; cat text; code text; parent public.submissions%rowtype;
begin
 if p_slug not in ('member-update','youth-update','first-timer') or p_slug is null then raise exception 'Invalid registration form';end if;
 if jsonb_typeof(p_data)='object' then
  perform pg_advisory_xact_lock(hashtextextended('attendance-guest:'||oasis_private.member_name_key(p_data->>'full_name')||'|'||public.normalize_phone(p_data->>'phone')||'|'||lower(trim(coalesce(p_data->>'email',''))),0));
 end if;
 receipt_id:=oasis_private.submit_form(p_slug,p_version,p_data,p_honeypot,p_consent);
 select category into cat from public.submissions s where s.id=receipt_id;
 canonical:=oasis_private.find_guest_identity(p_data->>'full_name',p_data->>'phone',p_data->>'email',receipt_id);
 if cat='visitor' and p_slug='first-timer' then
  if canonical is not null then
   select * into parent from public.submissions where id=canonical for update;
   if parent.registration_number is null then
    n:=nextval('oasis_private.visitor_registration_seq'::regclass);
    update public.submissions set registration_number=n where id=canonical;
   else n:=parent.registration_number;end if;
   update public.submissions set attendance_identity_id=canonical,registration_claimed_by=parent.registration_claimed_by where id=receipt_id;
   receipt_id:=canonical;
  else
   n:=nextval('oasis_private.visitor_registration_seq'::regclass);
   update public.submissions set registration_number=n where id=receipt_id;
  end if;
  code:=oasis_private.visitor_code(n);
 elsif cat='membership' and p_slug in ('member-update','youth-update') then
  perform pg_advisory_xact_lock(hashtextextended('oasis_member_number',0));n:=nextval('oasis_private.member_number_seq'::regclass);
  code:=oasis_private.display_member_number(n);
  update public.submissions set registration_number=n,attendance_identity_id=canonical where id=receipt_id;
 else raise exception 'Registration form configuration changed';end if;
 return jsonb_build_object('receipt',receipt_id,'code',code,'kind',cat);
end $$;
revoke all on function oasis_private.find_guest_identity(text,text,text,uuid),oasis_private.visitor_code(bigint),oasis_private.unique_attendance_member(text,text,text),oasis_private.reconcile_guest_attendance(uuid),oasis_private.reconcile_attendance_member_trigger(),oasis_private.reconcile_attendance_submission_trigger(),oasis_private.reconcile_attendance_participant_trigger(),oasis_private.record_guest_attendance(uuid,jsonb,boolean) from public,anon,authenticated;
CREATE OR REPLACE FUNCTION oasis_private.public_attendance_dispatch(a text, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare b timestamptz:=date_trunc('minute',now()); k text; n int; headers jsonb; pid uuid;
begin
 if jsonb_typeof(p) is distinct from 'object' or octet_length(p::text)>2048 then return '{"ok":false,"message":"Invalid request."}';end if;
 if a='sessions' then
  return coalesce((select jsonb_agg(jsonb_build_object('id',e.id,'title',e.title,'starts_at',e.starts_at) order by e.starts_at,e.title) from oasis_private.ops_programmes e where e.published and not e.attendance_test and oasis_private.attendance_is_open(e)),'[]');
 elsif a in ('checkin','guest_checkin','visitor_checkin') then
  if coalesce(p->>'programme_id','') !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' then return '{"ok":false,"message":"Select a service."}';end if;
  pid:=(p->>'programme_id')::uuid;
  headers:=coalesce(nullif(current_setting('request.headers',true),'')::jsonb,'{}');
  -- No raw IP or personal identifier persisted. A global ceiling limits enumeration even if headers vary.
  k:=md5((now() at time zone 'Africa/Lagos')::date::text||'|'||left(coalesce(headers->>'cf-connecting-ip',split_part(headers->>'x-forwarded-for',',',1),'unknown'),100));
  insert into oasis_private.attendance_attempts values(b,'global',1) on conflict(bucket,rate_key) do update set hits=oasis_private.attendance_attempts.hits+1 returning hits into n;
  if n>400 then return '{"ok":false,"message":"Please wait a minute and try again."}';end if;
  insert into oasis_private.attendance_attempts values(b,k,1) on conflict(bucket,rate_key) do update set hits=oasis_private.attendance_attempts.hits+1 returning hits into n;
  if n>30 then return '{"ok":false,"message":"Please wait a minute and try again."}';end if;
  if a='guest_checkin' then return oasis_private.record_guest_attendance(pid,p,false);
  elsif a='visitor_checkin' then return oasis_private.record_guest_attendance(pid,p,true);
  end if;
  return oasis_private.record_diary_member(pid,left(coalesce(p->>'membership_number',''),30),'permanent QR');
 end if;
 return '{"ok":false,"message":"Invalid request."}';
end $function$
;
CREATE OR REPLACE FUNCTION oasis_private.diary_reports(a text, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  return coalesce((select jsonb_agg(jsonb_build_object('name',t.display_name,'attended_at',t.attended_at,'method',coalesce(t.attendance_entry_source,t.attendance_method),'code',case when m.membership_number is not null then 'OWBC-'||lpad(m.membership_number::text,greatest(2,length(m.membership_number::text)),'0') when s.registration_number is not null then oasis_private.visitor_code(s.registration_number) end,'guest_kind',case when t.member_id is null then coalesce(s.data->>'attendance_category',case when s.form_slug='first-timer' then 'First-timer' else 'Visitor' end) end) order by t.display_name) from oasis_private.ops_participants t left join public.members m on m.id=t.member_id left join public.submissions s on s.id=t.guest_submission_id where t.programme_id=pid and t.attended_at is not null and t.attendance_superseded_by is null),'[]');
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
end $function$
;

