-- All public QR and portal pathways use this private, programme-scoped matcher.
-- A name alone never establishes identity and an ambiguous match never creates a second event participant.
create or replace function oasis_private.match_approved_event_participant(
 p_programme uuid,p_name text,p_phone text,p_email text,p_member uuid,p_user uuid,p_guest uuid
) returns uuid language plpgsql security definer set search_path='' as $$
declare event_id uuid; matches integer; prior_count integer; event_row oasis_private.ops_participants%rowtype; prior oasis_private.ops_participants%rowtype; chosen_guest uuid; chosen_user uuid; chosen_member uuid; guest_kind text;
begin
 -- Callers already hold the programme's advisory lock.
 select count(distinct t.id),(array_agg(distinct t.id))[1] into matches,event_id
 from oasis_private.ops_participants t join public.submissions s on s.event_participant_id=t.id
 where t.programme_id=p_programme and t.attendance_superseded_by is null and t.event_registration_no is not null
 and s.form_slug='event-registration' and s.category='event' and s.event_decision='approved' and s.event_programme_id=p_programme and s.status<>'archived'
 and ((p_member is not null and t.member_id=p_member)
   or (p_user is not null and (t.user_id=p_user or oasis_private.event_registration_account(s)=p_user))
   or (p_guest is not null and (t.guest_submission_id=p_guest or s.attendance_identity_id=p_guest) and coalesce(s.match_type,'')<>'ambiguous')
   or (coalesce(s.match_type,'')<>'ambiguous'
     and length(public.normalize_phone(p_phone))>=7 and (nullif(trim(p_email),'') is not null or p_guest is not null)
     and nullif(oasis_private.member_name_key(p_name),'') is not null
     and oasis_private.member_name_key(s.data->>'full_name')=oasis_private.member_name_key(p_name)
     and public.normalize_phone(s.data->>'phone')=public.normalize_phone(p_phone)
     and (nullif(trim(p_email),'') is null or lower(trim(s.data->>'email'))=lower(trim(p_email)))));
 if matches>1 then raise exception 'Multiple approved registrations match. Ask the event officer to review the records.';end if;
 if event_id is null then return null;end if;
 select * into event_row from oasis_private.ops_participants where id=event_id for update;
 if (p_member is not null and event_row.member_id is not null and event_row.member_id<>p_member) or
    (p_user is not null and event_row.user_id is not null and event_row.user_id<>p_user) then
  raise exception 'Registration identity conflicts with the existing participant. Ask the event officer.';
 end if;
 select count(*) into prior_count from oasis_private.ops_participants t
 where t.programme_id=p_programme and t.id<>event_id and t.attendance_superseded_by is null
 and ((p_member is not null and t.member_id=p_member) or (p_user is not null and t.user_id=p_user)
 or (p_guest is not null and t.guest_submission_id=p_guest));
 if prior_count>1 then raise exception 'Multiple existing check-ins match. Ask the event officer to reconcile them.';end if;
 if prior_count=1 then
  select * into prior from oasis_private.ops_participants t
   where t.programme_id=p_programme and t.id<>event_id and t.attendance_superseded_by is null
   and ((p_member is not null and t.member_id=p_member) or (p_user is not null and t.user_id=p_user)
   or (p_guest is not null and t.guest_submission_id=p_guest)) for update;
  if prior.event_registration_no is not null or
     (prior.member_id is not null and prior.member_id is distinct from coalesce(p_member,event_row.member_id)) or
     (prior.user_id is not null and prior.user_id is distinct from coalesce(p_user,event_row.user_id))
  then raise exception 'Two distinct registrations conflict. Ask the event officer to reconcile them.';end if;
 end if;
 chosen_guest:=coalesce(p_guest,prior.guest_submission_id,event_row.guest_submission_id);
 chosen_user:=coalesce(event_row.user_id,p_user,prior.user_id);
 chosen_member:=coalesce(event_row.member_id,p_member,prior.member_id);
 if event_row.guest_submission_id is not null and chosen_guest is distinct from event_row.guest_submission_id then
  select form_slug into guest_kind from public.submissions where id=event_row.guest_submission_id;
  if guest_kind is distinct from 'event-registration' and not exists(select 1 from public.submissions where id=event_row.guest_submission_id and attendance_identity_id=chosen_guest) then
   raise exception 'Existing visitor identity conflicts with the registration. Ask the event officer.';
  end if;
 end if;
 -- Preserve the approved pass, verified payment, original check-in, and historical audit.
 -- Retire any earlier duplicate without deleting it; release its unique identity columns.
 if prior.id is not null then
  update oasis_private.ops_participants set original_guest_attended_at=coalesce(original_guest_attended_at,attended_at),
   attended_at=null,member_id=null,user_id=null,guest_submission_id=null,attendance_superseded_by=event_id where id=prior.id;
  insert into oasis_private.ops_audit(actor,object_type,row_key,action) values(auth.uid(),'attendance',prior.id::text,'Duplicate check-in reconciled to approved event registration '||event_id::text);
 end if;
 update oasis_private.ops_participants t set member_id=chosen_member,user_id=chosen_user,guest_submission_id=chosen_guest,
  attended_at=case when t.attended_at is null then prior.attended_at when prior.attended_at is null then t.attended_at else least(t.attended_at,prior.attended_at) end,
  attendance_method=case when t.attended_at is null and prior.attended_at is not null then prior.attendance_method else t.attendance_method end,
  attendance_entry_source=case when t.attended_at is null and prior.attended_at is not null then prior.attendance_entry_source else t.attendance_entry_source end,
  payment_status=case when prior.payment_status='paid' then 'paid' when prior.payment_status='waived' and t.payment_status in ('pending','not required') then 'waived' else t.payment_status end,
  certificate=t.certificate or coalesce(prior.certificate,false),
  feedback=coalesce(nullif(t.feedback,''),prior.feedback,'')
 where t.id=event_id;
 return event_id;
end $$;
revoke all on function oasis_private.match_approved_event_participant(uuid,text,text,text,uuid,uuid,uuid) from public,anon,authenticated;

-- Search other programme occurrences only when the administrator asks.
create or replace function oasis_private.event_registration_programme_search(p_receipt uuid,p_query text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare term text:=lower(trim(coalesce(p_query,''))); requested text;
begin
 if auth.uid() is null or coalesce(oasis_private.my_role(),'') not in ('owner','events') then raise exception 'Programme administrator required' using errcode='42501';end if;
 select data->>'event' into requested from public.submissions where id=p_receipt and form_slug='event-registration' and category='event' and status<>'archived';
 if not found then raise exception 'Registration not found';end if;
 if length(term)<2 or length(term)>120 then return '[]'::jsonb;end if;
 return coalesce((select jsonb_agg(to_jsonb(q) order by q.matches desc,q.upcoming desc,q.starts_at desc) from
  (select id,title,starts_at,fee_copy,lower(trim(title))=lower(trim(requested)) as matches,starts_at>=now() upcoming
   from oasis_private.ops_programmes where not archived and not attendance_test and start_time_confirmed and not attendance_complete and
   (strpos(lower(title),term)>0 or strpos(to_char(starts_at at time zone 'Africa/Lagos','YYYY-MM-DD'),term)>0 or strpos(lower(to_char(starts_at at time zone 'Africa/Lagos','DD Mon YYYY')),term)>0)
   order by (lower(trim(title))=lower(trim(requested))) desc,(starts_at>=now()) desc,starts_at desc limit 40) q),'[]');
end $$;
revoke all on function oasis_private.event_registration_programme_search(uuid,text) from public,anon,authenticated;
grant execute on function oasis_private.event_registration_programme_search(uuid,text) to authenticated;
create or replace function public.oasis_event_registration_programme_search(p_receipt uuid,p_query text)
returns jsonb language sql security invoker set search_path='' as $$select oasis_private.event_registration_programme_search(p_receipt,p_query)$$;
revoke all on function public.oasis_event_registration_programme_search(uuid,text) from public,anon;
grant execute on function public.oasis_event_registration_programme_search(uuid,text) to authenticated;

CREATE OR REPLACE FUNCTION oasis_private.record_diary_member(pid uuid, num text, source text, late_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare prog oasis_private.ops_programmes%rowtype; m public.members%rowtype; part oasis_private.ops_participants%rowtype; target_user uuid; matched_event uuid; n int; before_mark boolean; islate boolean:=source='late staff';
begin
 select * into prog from oasis_private.ops_programmes where id=pid and not archived and not attendance_test for update;
 if not found or not prog.start_time_confirmed or (not islate and (not prog.published or not oasis_private.attendance_is_open(prog))) or (islate and prog.starts_at>now()) then return '{"ok":false,"message":"This attendance session is not available."}';end if;
 perform pg_advisory_xact_lock(hashtextextended(prog.id::text,0));
 select * into m from public.members where membership_number=oasis_private.parse_member_number(num);
 if not found then return '{"ok":false,"message":"Unable to record attendance. Check your membership number or ask an usher."}';end if;
 select user_id into target_user from oasis_private.portal_accounts where member_id=m.id and state='approved' order by user_id limit 1;
 perform oasis_private.match_approved_event_participant(pid,m.full_name,m.phone,m.email,m.id,target_user,null);
 select count(*) into n from oasis_private.ops_participants t where t.programme_id=pid and t.attendance_superseded_by is null and (t.member_id=m.id or (target_user is not null and t.user_id=target_user));
 if n>1 then return '{"ok":false,"message":"Unable to record attendance. Please ask an usher."}';end if;
 select * into part from oasis_private.ops_participants t where t.programme_id=pid and t.attendance_superseded_by is null and (t.member_id=m.id or (target_user is not null and t.user_id=target_user));
 if not found then
  insert into oasis_private.ops_participants(programme_id,member_id,user_id,display_name,payment_status) values(pid,m.id,target_user,m.full_name,case when prog.fee_copy='' then 'not required' else 'pending' end) returning * into part;
 elsif part.member_id is not null and part.member_id<>m.id then return '{"ok":false,"message":"Unable to record attendance. Please ask an usher."}';end if;
 before_mark:=part.attended_at is not null;
 update oasis_private.ops_participants set member_id=coalesce(member_id,m.id),user_id=coalesce(user_id,target_user),attended_at=coalesce(attended_at,now()),attendance_method=case when attended_at is null then case when islate then 'staff' else 'self QR' end else attendance_method end,attendance_entry_source=case when attended_at is null then source else attendance_entry_source end where id=part.id;
 if islate and not before_mark then insert into oasis_private.ops_audit(actor,object_type,row_key,action) values(auth.uid(),'attendance',part.id::text,'Late attendance — '||left(late_reason,250));end if;
 return jsonb_build_object('ok',true,'already',before_mark,'message',case when before_mark then 'Attendance was already recorded.' else 'Attendance recorded. Thank you!' end);
end $function$;

CREATE OR REPLACE FUNCTION oasis_private.record_guest_attendance(pid uuid, p jsonb, by_code boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare prog oasis_private.ops_programmes%rowtype; s public.submissions%rowtype; existing public.submissions%rowtype; sid uuid; full_name text; phone text; email text; kind text; n bigint; mid uuid; mnum bigint; part oasis_private.ops_participants%rowtype; before_mark boolean; result jsonb; f_version int; candidate jsonb; choice text; match_key text; pending_review boolean:=false; matched_event uuid;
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
  sid:=coalesce(s.attendance_identity_id,s.id);
 else
  full_name:=trim(coalesce(p->>'full_name',''));phone:=trim(coalesce(p->>'phone',''));email:=lower(trim(coalesce(p->>'email','')));kind:=coalesce(p->>'kind','');
  if p->'consent' is distinct from 'true'::jsonb or coalesce(p->>'website','')<>'' or length(full_name) not between 2 and 150 or length(oasis_private.member_name_key(full_name))<2 or phone!~'^[+0-9 ()-]{7,25}$' or length(public.normalize_phone(phone))<7 or length(email)>254 or (email<>'' and email!~'^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$') or kind not in ('Member without number','First-timer','Visitor') then return '{"ok":false,"message":"Please enter your name, a valid phone number and email if available, and confirm the attendance notice."}';end if;
  -- Same name/phone lock regardless of optional email; serializes simultaneous check-ins.
  perform pg_advisory_xact_lock(hashtextextended('attendance-guest:'||oasis_private.member_name_key(full_name)||'|'||public.normalize_phone(phone),0));
  candidate:=oasis_private.attendance_checkin_candidate(full_name,phone,email);
  choice:=coalesce(p->>'identity_response','');
  match_key:=md5(pid::text||'|'||candidate::text||'|'||oasis_private.member_name_key(full_name)||'|'||public.normalize_phone(phone)||'|'||email);
  if candidate->>'state'='match' then
   if choice='review' and p->>'match_key'=match_key then pending_review:=true;
   elsif choice='yes' and p->>'match_key'=match_key then
    sid:=(candidate->>'sid')::uuid;mid:=(candidate->>'mid')::uuid;
   elsif p->>'confirmation_version' in ('1','2') then
    return jsonb_build_object('ok',false,'identity_confirmation','match','match_key',match_key)||
     case when p->>'confirmation_version'='2' then jsonb_build_object('registered_name',candidate->>'registered_name','phone_hint',candidate->>'phone_hint','email_hint',candidate->>'email_hint','email_registered',candidate->'email_registered') else '{}'::jsonb end;
   else
    -- Older cached clients remain functional with the original strict matching rule.
    sid:=oasis_private.find_guest_identity(full_name,phone,email);
    mid:=oasis_private.unique_attendance_member(full_name,phone,email);
    if sid is null and mid is null then pending_review:=true; end if;
   end if;
  elsif candidate->>'state'='review' then
   if p->>'confirmation_version' in ('1','2') and (choice is distinct from 'review' or p->>'match_key' is distinct from match_key) then
    return jsonb_build_object('ok',false,'identity_confirmation','review','match_key',match_key);
   end if;
   pending_review:=true;
  elsif choice in ('yes','review') then
   -- Candidate changed between requests; ask the user to start again.
   return '{"ok":false,"message":"The matching record changed. Please check your details and try again."}';
  end if;
  if pending_review then
   -- Do not merge, assign someone else's number, or create repeated review
   -- submissions if the same disputed details are entered again.
   select v.id into sid from public.submissions v where v.form_slug='attendance-visitor'
    and v.attendance_identity_id is null and v.status='new' and v.match_type='ambiguous' and v.duplicate_submission
    and oasis_private.member_name_key(v.data->>'full_name')=oasis_private.member_name_key(full_name)
    and public.normalize_phone(v.data->>'phone')=public.normalize_phone(phone)
    and lower(trim(coalesce(v.data->>'email','')))=email order by v.created_at,v.id limit 1;
  end if;
 end if;
 if by_code then mid:=oasis_private.unique_attendance_member(full_name,phone,email); end if;
 if sid is not null and not pending_review then
  select * into existing from public.submissions where id=sid;
  mid:=coalesce(oasis_private.attendance_verified_member(sid),mid);
 end if;
 if mid is not null then
  select membership_number into mnum from public.members where id=mid;
  if mnum is not null then
   perform oasis_private.reconcile_guest_attendance(mid);
   result:=oasis_private.record_diary_member(pid,mnum::text,'permanent QR');
   -- No membership number, internal ID or account details in the public receipt.
   if coalesce(existing.registration_number,s.registration_number) is not null and result->>'ok'='true' then
    return result||jsonb_build_object('visitor_code',oasis_private.visitor_code(coalesce(existing.registration_number,s.registration_number)),'linked_member',true);
   end if;
   return result||jsonb_build_object('linked_member',true);
  end if;
 end if;
 if sid is null then
  select version into f_version from public.forms where slug='attendance-visitor' and active;
  if f_version is null then return '{"ok":false,"message":"Visitor check-in is unavailable. Please ask an usher."}';end if;
  sid:=oasis_private.submit_form('attendance-visitor',f_version,jsonb_build_object('full_name',full_name,'phone',phone,'email',email,'attendance_category',kind),'',true);
  if pending_review then update public.submissions set duplicate_submission=true,match_type='ambiguous' where id=sid;end if;
 end if;
 select * into s from public.submissions where id=sid for update;
 if pending_review then n:=null;
 elsif s.registration_number is null then
  n:=nextval('oasis_private.visitor_registration_seq'::regclass);
  update public.submissions set registration_number=n where id=sid;
 else n:=s.registration_number;end if;
 if not pending_review then matched_event:=oasis_private.match_approved_event_participant(pid,full_name,phone,coalesce(nullif(email,''),s.data->>'email'),null,null,sid);end if;
 if matched_event is not null then select * into part from oasis_private.ops_participants where id=matched_event;
 else select * into part from oasis_private.ops_participants where programme_id=pid and guest_submission_id=sid;end if;
 if found then
  if part.attendance_superseded_by is not null or part.attended_at is not null then return jsonb_build_object('ok',true,'already',true,'message','Attendance was already recorded.','visitor_code',oasis_private.visitor_code(n),'review_pending',pending_review);end if;
  update oasis_private.ops_participants set attended_at=now(),attendance_method='self QR',attendance_entry_source='Visitor QR' where id=part.id;
 else
  insert into oasis_private.ops_participants(programme_id,guest_submission_id,display_name,attended_at,attendance_method,attendance_entry_source,payment_status)
  values(pid,sid,full_name,now(),'self QR',case when pending_review then 'Visitor QR - identity review' else 'Visitor QR' end,case when prog.fee_copy='' then 'not required' else 'pending' end);
 end if;
 return jsonb_build_object('ok',true,'already',false,'message','Attendance recorded. Thank you!','visitor_code',oasis_private.visitor_code(n),'review_pending',pending_review);
end $function$;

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
  return jsonb_build_object('registered',(select count(*) from oasis_private.ops_participants where programme_id=pid and attendance_superseded_by is null),'attended',(select count(*) from oasis_private.ops_participants where programme_id=pid and attended_at is not null),'members',(select count(*) from oasis_private.ops_participants where programme_id=pid and attended_at is not null and member_id is not null),'unlinked',(select count(*) from oasis_private.ops_participants where programme_id=pid and attended_at is not null and member_id is null),'groups',coalesce((select jsonb_object_agg(g,c) from (select coalesce(nullif(n.details->>'member_group',''),'Unclassified') g,count(*) c from oasis_private.ops_participants t join public.members n on n.id=t.member_id where t.programme_id=pid and t.attended_at is not null group by 1) z),'{}'));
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
  if exists(select 1 from oasis_private.ops_participants t where t.programme_id=prog.id and t.attendance_superseded_by is null and lower(trim(t.display_name))=lower(q)) then raise exception 'A matching name exists for this session. Ask programme staff to review it.';end if;
  insert into oasis_private.ops_participants(programme_id,display_name,attended_at,attendance_method,payment_status) values(prog.id,q,now(),'staff',case when prog.fee_copy='' then 'not required' else 'pending' end);
  return jsonb_build_object('name',q,'already',false);
 elsif a='staff_checkin' then
  q:=upper(trim(coalesce(p->>'code','')));
  if q~'^OOW-[0-9A-F]{12}$' then
   select id into mid from public.members n where oasis_private.membership_code(n.id)=q;if not found then raise exception 'Membership ID not recognised';end if;
   target_ids:=array[mid];
  elsif q~'^[0-9A-F-]{36}$' then
   select * into part from oasis_private.ops_participants t where t.programme_id=prog.id and t.pass_code=q::uuid and t.attendance_superseded_by is null;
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
   if acct.state='approved' then perform oasis_private.match_approved_event_participant(prog.id,acct.display_name,acct.call_phone,(select email from auth.users where id=u),null,u,null);end if;
   select * into part from oasis_private.ops_participants t where t.programme_id=prog.id and t.user_id=u and t.attendance_superseded_by is null;
   if not found then insert into oasis_private.ops_participants(programme_id,user_id,display_name,payment_status) values(prog.id,u,acct.display_name,case when prog.fee_copy='' then 'not required' else 'pending' end) returning * into part;end if;
   before_mark:=part.attended_at is not null;update oasis_private.ops_participants set attended_at=coalesce(attended_at,now()),attendance_method=case when attended_at is null then 'self QR' else attendance_method end where id=part.id;
   return jsonb_build_object('title',prog.title,'people',jsonb_build_array(jsonb_build_object('name',part.display_name,'already',before_mark)));
  end if;
 end if;
 foreach mid in array target_ids loop
  select * into m from public.members where id=mid;
  if not found then raise exception 'Member not found';end if;
  select user_id into target_user from oasis_private.portal_accounts where member_id=mid and state='approved';
  perform oasis_private.match_approved_event_participant(prog.id,m.full_name,m.phone,m.email,mid,target_user,null);
  select count(*) into n from oasis_private.ops_participants t where t.programme_id=prog.id and t.attendance_superseded_by is null and (t.member_id=mid or (target_user is not null and t.user_id=target_user));
  if n>1 then raise exception 'Conflicting prior registrations. Ask programme administrators to reconcile them.';end if;
  select * into part from oasis_private.ops_participants t where t.programme_id=prog.id and t.attendance_superseded_by is null and (t.member_id=mid or (target_user is not null and t.user_id=target_user));
  if not found then
   insert into oasis_private.ops_participants(programme_id,member_id,user_id,display_name,payment_status) values(prog.id,mid,target_user,m.full_name,case when prog.fee_copy='' then 'not required' else 'pending' end) returning * into part;
  elsif part.member_id is not null and part.member_id<>mid then raise exception 'Existing registration belongs to another member';end if;
  before_mark:=part.attended_at is not null;
  update oasis_private.ops_participants set member_id=coalesce(member_id,mid),user_id=coalesce(user_id,target_user),attended_at=coalesce(attended_at,now()),attendance_method=case when attended_at is null then case when is_staff_action then 'staff' else 'self QR' end else attendance_method end where id=part.id;
  results:=results||jsonb_build_array(jsonb_build_object('name',m.full_name,'already',before_mark));
 end loop;
 return case when is_staff_action then results->0 else jsonb_build_object('title',prog.title,'people',results) end;
end $function$;

CREATE OR REPLACE FUNCTION oasis_private.ops_dispatch(a text, p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); r text; account oasis_private.portal_accounts%rowtype; m public.members%rowtype;
 prog oasis_private.ops_programmes%rowtype; part oasis_private.ops_participants%rowtype;
 ch oasis_private.ops_profile_changes%rowtype; rec oasis_private.ops_recovery%rowtype;
 target_id uuid; mid uuid; dep text; d jsonb; result jsonb; v text; key text; membership_action text; verified_email text; member_group text;
 staff boolean; membership boolean; events boolean; care boolean; owner boolean;
begin
 if u is null then raise exception 'Sign in first'; end if;
 if not oasis_private.mfa_ok() then raise exception 'Complete authenticator verification first'; end if;
 if not exists(select 1 from auth.users where auth.users.id=u and email_confirmed_at is not null) then raise exception 'Confirm your account email first'; end if;
 if p is null or jsonb_typeof(p)<>'object' or octet_length(p::text)>12000 then raise exception 'Invalid request'; end if;
 r:=oasis_private.my_role(); staff:=coalesce(r in ('owner','membership','events','prayer','editor','bbc','records','communications'),false);
 owner:=coalesce(r='owner',false); membership:=owner or coalesce(r='records',false); events:=owner or coalesce(r='events',false); care:=owner or coalesce(r='prayer',false);
 select * into account from oasis_private.portal_accounts where user_id=u;
 -- Portal actions intentionally never use user-supplied user_id for ownership.
 if a='account' then
  return jsonb_build_object('account',case when account.user_id is not null then to_jsonb(account)-'user_id' else null end,
   'email',(select email from auth.users where auth.users.id=u),'staff_role',r);
 elsif a='request_account' then
  if account.state='approved' then raise exception 'Account is already approved'; end if;
  v:=trim(coalesce(p->>'display_name',''));if length(v) not between 1 and 200 then raise exception 'Enter your full name'; end if;
  if coalesce(p->>'phone','') not in ('') and p->>'phone' !~ '^[+0-9 ()-]{7,25}$' then raise exception 'Invalid number'; end if;
  if not oasis_private.valid_department_claims(coalesce(p->>'department_choices',account.department_choices,'')) then raise exception 'Choose departments from the current list';end if;
  if coalesce(p->>'membership_intent','unknown') not in ('member','guest','unknown') then raise exception 'Choose your connection to Oasis';end if;
  insert into oasis_private.portal_accounts(user_id,display_name,call_phone,contact_opt_in,department_choices,membership_intent)
   values(u,v,coalesce(p->>'phone',''),coalesce((p->>'contact_opt_in')::boolean,false),coalesce(p->>'department_choices',account.department_choices,''),coalesce(p->>'membership_intent','unknown'))
   on conflict(user_id) do update set display_name=excluded.display_name,call_phone=excluded.call_phone,contact_opt_in=excluded.contact_opt_in,department_choices=excluded.department_choices,membership_intent=excluded.membership_intent,state='pending';
  return '{"ok":true}'::jsonb;
 elsif a='portal_programmes' then
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.starts_at) from (select id,title,kind,starts_at,description,registration_open,checkin_open,fee_copy from oasis_private.ops_programmes where published and not archived and start_time_confirmed and not attendance_test and starts_at>=now()-interval '1 day' order by starts_at limit 250) x),'[]');
 elsif a='portal_home' then
  if account.user_id is null then raise exception 'Request your account first'; end if;
  -- Pending applicants can see their own participation/reading only, not the member register.
  if account.state='approved' and account.member_id is not null then select * into m from public.members where public.members.id=account.member_id; end if;
  return jsonb_build_object('profile',case when m.id is null then null else jsonb_build_object('full_name',m.full_name,'phone',m.phone,'email',m.email,'whatsapp_phone',m.details->>'whatsapp_phone','birthday_month_day',m.details->>'birthday_month_day','occupation',m.details->>'occupation','school',m.details->>'school','student_status',m.details->>'student_status','preferred_title',m.details->>'preferred_title','other_title',m.details->>'other_title','gender',m.details->>'gender','marital_status',m.details->>'marital_status','work_study_status',m.details->>'work_study_status','area',m.details->>'area','course',m.details->>'course','level',m.details->>'level') end,
   'changes',coalesce((select jsonb_agg(jsonb_build_object('id',q.id,'state',q.state,'created_at',q.created_at,'origin',q.origin) order by q.created_at desc) from oasis_private.ops_profile_changes q where q.user_id=u),'[]'),
   'registrations',coalesce((select jsonb_agg(to_jsonb(x) order by x.starts_at desc) from (select t.id,t.programme_id,t.pass_code,t.attended_at,t.attendance_method,t.payment_status,t.certificate,t.feedback,t.event_registration_no,(t.attendance_superseded_by is not null) as pass_superseded,e.title,e.starts_at,e.ends_at,e.kind,e.published,e.archived,e.attendance_complete,e.start_time_confirmed from oasis_private.ops_participants t join oasis_private.ops_programmes e on t.programme_id=e.id where not e.attendance_test and t.attendance_superseded_by is null and (t.user_id=u or (account.state='approved' and account.member_id is not null and t.member_id=account.member_id) or (account.state='approved' and t.event_registration_no is not null and (t.user_id is null or t.user_id=u) and (t.member_id is null or t.member_id=account.member_id) and exists(select 1 from public.submissions s where s.event_participant_id=t.id and s.event_decision='approved' and s.status<>'archived' and oasis_private.event_registration_account(s)=u))) order by e.starts_at desc limit 500) x),'[]'),
   'reading',coalesce((select jsonb_agg(plan_year::text||':'||day_number::text) from oasis_private.ops_reading z where z.user_id=u),'[]'),
   'saved',coalesce((select jsonb_agg(to_jsonb(x)-'user_id') from oasis_private.ops_saved x where x.user_id=u),'[]'),
   'care',coalesce((select jsonb_agg(jsonb_build_object('id',x.id,'category',x.category,'status',x.status,'preferred_date',x.preferred_date,'created_at',x.created_at) order by x.created_at desc) from oasis_private.ops_care x where x.user_id=u),'[]'),
   'units',coalesce((select jsonb_agg(jsonb_build_object('unit_slug',x.unit_slug,'status',x.status,'role_label',x.role_label,'title',c.title)) from oasis_private.ops_units x join public.content c on c.kind='ministry' and c.slug=x.unit_slug where account.state='approved' and x.member_id=account.member_id),'[]'),
   'leader_units',coalesce((select jsonb_agg(jsonb_build_object('slug',c.slug,'title',c.title)) from oasis_private.ops_unit_leaders x join public.content c on c.kind='ministry' and c.slug=x.unit_slug where x.user_id=u and account.state='approved' and account.member_id is not null),'[]'),
   'bbc',coalesce((select jsonb_agg(jsonb_build_object('title',e.title,'score',x.score,'total',jsonb_array_length(x.questions),'submitted_at',x.submitted_at) order by x.submitted_at desc) from oasis_private.ops_bbc_links l join public.exam_attempts x on x.id=l.attempt_id join public.exams e on e.id=x.exam_id where l.user_id=u and x.submitted_at is not null),'[]'));
 elsif a='confirm_profile_review' then
  if account.state is distinct from 'approved' or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null and not coalesce(is_anonymous,false)) then raise exception 'An approved, verified account is required' using errcode='42501';end if;
  update oasis_private.portal_accounts set profile_reviewed_at=now() where user_id=u and state='approved' and member_id is not distinct from account.member_id;
  return '{"ok":true}'::jsonb;
 elsif a='contact_preference' then
  update oasis_private.portal_accounts set contact_opt_in=coalesce((p->>'enabled')::boolean,false) where user_id=u;
  return '{"ok":true}';
 elsif a='request_departments' then
  if account.user_id is null or account.state='declined' then raise exception 'Request or restore your portal account first';end if;
  v:=coalesce(p->>'department_choices','');
  if not oasis_private.valid_department_claims(v) then raise exception 'Choose departments from the current list';end if;
  if account.state='approved' and account.member_id is not null then
   if v='' then raise exception 'Choose at least one department to request';end if;
   if exists(select 1 from oasis_private.ops_profile_changes where user_id=u and state='pending') then raise exception 'A profile update is already awaiting review';end if;
   insert into oasis_private.ops_profile_changes(user_id,member_id,data) values(u,account.member_id,jsonb_build_object('departments',v));
  else
   update oasis_private.portal_accounts set department_choices=v where user_id=u;
  end if;
  return '{"ok":true}'::jsonb;
 elsif a='request_profile_change' then
  if account.state is distinct from 'approved' or account.member_id is null then raise exception 'A staff-approved member link is required'; end if;
  d:=p->'data';
  if jsonb_typeof(d) is distinct from 'object' or d='{}'::jsonb then raise exception 'Enter updates'; end if;
  for key in select jsonb_object_keys(d) loop
   if key not in ('phone','email','whatsapp_phone','birthday_month_day','occupation','school','student_status','preferred_title','other_title','gender','marital_status','work_study_status','area','course','level') or jsonb_typeof(d->key)<>'string' or length(d->>key)>200 then raise exception 'Invalid update field'; end if;
   v:=trim(d->>key);
   if v='' then raise exception 'Only send non-empty changes'; end if;
   if key in ('phone','whatsapp_phone') and v !~ '^[+0-9 ()-]{7,25}$' then raise exception 'Invalid phone'; end if;
   if key='email' and v !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then raise exception 'Invalid email'; end if;
   if key='birthday_month_day' and not oasis_private.valid_birthday(v) then raise exception 'Choose a valid day and month'; end if;
   if key in ('preferred_title','gender','marital_status','work_study_status','student_status') and not exists(select 1 from public.forms f cross join lateral jsonb_array_elements(f.fields) z cross join lateral jsonb_array_elements_text(case when jsonb_typeof(z->'options')='array' then z->'options' else '[]'::jsonb end) opt where f.slug='member-update' and z->>'key'=key and opt=v) then raise exception 'Select an available profile option';end if;
  end loop;
  -- A member may add their own updates to the signup-only review, without bypassing staff approval.
  perform pg_advisory_xact_lock(hashtextextended(u::text,723));
  select q.* into account from oasis_private.portal_accounts q where q.user_id=u and q.state='approved' and q.member_id=account.member_id for update;
  if not found then raise exception 'Verified member link required';end if;
  if exists(select 1 from oasis_private.ops_profile_changes where user_id=u and state='pending' and (origin<>'signup_contact' or member_id is distinct from account.member_id)) then raise exception 'A profile update is already awaiting review'; end if;
  select * into ch from oasis_private.ops_profile_changes where user_id=u and member_id=account.member_id and state='pending' and origin='signup_contact' order by created_at limit 1 for update;
  if found then update oasis_private.ops_profile_changes set data=ch.data||d,origin='member' where id=ch.id;
  else insert into oasis_private.ops_profile_changes(user_id,member_id,data) values(u,account.member_id,d); end if;
  update oasis_private.portal_accounts set profile_reviewed_at=now() where user_id=u;
  return '{"ok":true}';
 elsif a in ('register','self_checkin') then
  if account.user_id is null or account.state='declined' then raise exception 'Request your portal account first'; end if;
  if a='register' then select * into prog from oasis_private.ops_programmes where ops_programmes.id=(p->>'programme_id')::uuid and published and not archived and not attendance_test and start_time_confirmed and registration_open and starts_at>=now()-interval '1 day' for no key update;
  else select * into prog from oasis_private.ops_programmes where checkin_code=(p->>'code')::uuid and published and not archived and not attendance_test and start_time_confirmed and oasis_private.attendance_is_open(ops_programmes) for no key update; end if;
  if prog.id is null then raise exception 'Registration or check-in is not currently open'; end if;
  mid:=case when account.state='approved' then account.member_id else null end;
  if mid is not null then select * into m from public.members where public.members.id=mid; end if;
  -- Serialise matching registrations for the same programme.
  perform pg_advisory_xact_lock(hashtextextended(prog.id::text,0));
  if account.state='approved' then perform oasis_private.match_approved_event_participant(prog.id,coalesce(m.full_name,account.display_name),coalesce(m.phone,account.call_phone),(select email from auth.users where id=u),mid,u,null);end if;
  select * into part from oasis_private.ops_participants t where t.programme_id=prog.id and t.attendance_superseded_by is null and (t.user_id=u or (mid is not null and t.member_id=mid)) order by (t.user_id=u) desc limit 1;
  if part.id is null then
   insert into oasis_private.ops_participants(programme_id,user_id,member_id,display_name,payment_status)
    values(prog.id,u,mid,coalesce(m.full_name,account.display_name),case when prog.fee_copy='' then 'not required' else 'pending' end) returning * into part;
  elsif part.user_id is null then update oasis_private.ops_participants set user_id=u where ops_participants.id=part.id; end if;
  if a='self_checkin' and part.attended_at is null then update oasis_private.ops_participants set attended_at=now(),attendance_method='self QR' where ops_participants.id=part.id; end if;
  return jsonb_build_object('registered',true,'title',prog.title,'pass_code',part.pass_code,'checked_in',a='self_checkin' or part.attended_at is not null);
 elsif a='feedback' then
  update oasis_private.ops_participants t set feedback=trim(coalesce(p->>'text','')) where t.id=(p->>'id')::uuid and (t.user_id=u or (account.state='approved' and account.member_id is not null and t.member_id=account.member_id)) and t.attended_at is not null;
  if not found then raise exception 'Feedback is available for your attended programmes only'; end if;return '{"ok":true}';
 elsif a='portal_care' then
  if account.user_id is null or account.state='declined' then raise exception 'Request your account first'; end if;
  if (select count(*) from oasis_private.ops_care where user_id=u and created_at>now()-interval '1 day')>=3 then raise exception 'Please wait before submitting another request'; end if;
  insert into oasis_private.ops_care(user_id,display_name,category,request,preferred_date) values(u,account.display_name,p->>'category',trim(p->>'request'),nullif(p->>'preferred_date','')::date);
  return '{"ok":true}';
 elsif a='reading' then
  if coalesce((p->>'completed')::boolean,false) then
   insert into oasis_private.ops_reading(user_id,plan_year,day_number) values(u,(p->>'year')::int,(p->>'day')::int) on conflict do nothing;
  else delete from oasis_private.ops_reading where user_id=u and plan_year=(p->>'year')::int and day_number=(p->>'day')::int;end if;
  return '{"ok":true}';
 elsif a='reading_import' then
  if jsonb_typeof(p->'days') is distinct from 'array' or jsonb_array_length(p->'days')>365 then raise exception 'Invalid plan days';end if;
  insert into oasis_private.ops_reading(user_id,plan_year,day_number)
   select u,(p->>'year')::int,value::int from jsonb_array_elements_text(p->'days') on conflict do nothing;
  return '{"ok":true}';
 elsif a='save_sermon' then
  if (select count(*) from oasis_private.ops_saved where user_id=u)>=500 then raise exception 'Your saved list is full';end if;
  insert into oasis_private.ops_saved(user_id,title,url) values(u,trim(p->>'title'),p->>'url') on conflict(user_id,url) do nothing;return '{"ok":true}';
 elsif a='remove_sermon' then
  delete from oasis_private.ops_saved where user_id=u and ops_saved.id=(p->>'id')::uuid;return '{"ok":true}';
 elsif a='link_bbc' then
  -- The candidate's existing unguessable exam token is the proof, never a name match.
  select x.id into target_id from public.exam_attempts x where (x.secret=(p->>'token')::uuid or exists(select 1 from public.exam_codes c where c.id=x.code_id and c.code=(p->>'token')::uuid)) and x.submitted_at is not null;
  if target_id is null then raise exception 'Submitted exam token not found';end if;
  insert into oasis_private.ops_bbc_links(user_id,attempt_id) values(u,target_id) on conflict do nothing;
  if not exists(select 1 from oasis_private.ops_bbc_links where user_id=u and attempt_id=target_id) then raise exception 'Attempt is already linked';end if;
  return '{"ok":true}';
 elsif a='unit_roster' then
  dep:=p->>'unit';
  if not membership and not (coalesce(account.state='approved',false) and account.member_id is not null and exists(select 1 from oasis_private.ops_unit_leaders z where z.user_id=u and z.unit_slug=dep)) then raise exception 'Unit access denied';end if;
  return coalesce((select jsonb_agg(jsonb_build_object('member_id',z.member_id,'full_name',n.full_name,'status',z.status,'role_label',z.role_label) order by n.full_name) from oasis_private.ops_units z join public.members n on n.id=z.member_id where z.unit_slug=dep),'[]');
 elsif a='unit_status' then
  dep:=p->>'unit';if r='records' and dep='church-leadership' then raise exception 'Only the owner may change Church Leadership membership' using errcode='42501';end if;if not membership and not (coalesce(account.state='approved',false) and account.member_id is not null and exists(select 1 from oasis_private.ops_unit_leaders z where z.user_id=u and z.unit_slug=dep)) then raise exception 'Unit access denied';end if;
  update oasis_private.ops_units set status=p->>'status',role_label=coalesce(p->>'role_label','') where unit_slug=dep and member_id=(p->>'member_id')::uuid;
  return '{"ok":true}';
 end if;
 -- Staff-only operations. Caller privileges are checked again for each data category.
 if not staff then raise exception 'Staff access required';end if;
 if a='staff_home' then
  return jsonb_build_object('role',r,
   'programmes',case when events then coalesce((select jsonb_agg(to_jsonb(x) order by x.starts_at desc) from (select e.*, (select count(*) from oasis_private.ops_participants t where t.programme_id=e.id and t.attendance_superseded_by is null) registered,(select count(*) from oasis_private.ops_participants t where t.programme_id=e.id and attended_at is not null) attended from oasis_private.ops_programmes e where not e.attendance_test order by e.starts_at desc limit 250) x),'[]') else '[]'::jsonb end,
   'accounts',case when membership then coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select q.*,au.email,(select coalesce(jsonb_agg(case when s.category='visitor' then 'OWBC-V-'||lpad(s.registration_number::text,greatest(3,length(s.registration_number::text)),'0') else oasis_private.display_member_number(s.registration_number) end order by s.created_at desc),'[]'::jsonb) from public.submissions s where s.registration_claimed_by=q.user_id and s.registration_number is not null) as registration_refs from oasis_private.portal_accounts q join auth.users au on au.id=q.user_id order by q.created_at desc limit 500) x),'[]') else '[]'::jsonb end,
   'profile_changes',case when membership then coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select q.*,n.full_name from oasis_private.ops_profile_changes q left join public.members n on n.id=q.member_id order by q.created_at desc limit 500) x),'[]') else '[]'::jsonb end,
   'templates',case when owner then coalesce((select jsonb_agg(to_jsonb(x)) from oasis_private.ops_templates x),'[]') else '[]'::jsonb end,
   'unit_leaders',case when membership then coalesce((select jsonb_agg(jsonb_build_object('unit_slug',z.unit_slug,'user_id',z.user_id,'display_name',q.display_name)) from oasis_private.ops_unit_leaders z join oasis_private.portal_accounts q on q.user_id=z.user_id),'[]') else '[]'::jsonb end,
   'staff',case when membership or care or r='membership' then coalesce((select jsonb_agg(jsonb_build_object('id',z.user_id,'email',au.email,'role',z.role)) from public.admin_roles z join auth.users au on au.id=z.user_id where z.role in ('owner','membership','records','prayer')),'[]') else '[]'::jsonb end);
 elsif a='followup_directory' and (membership or r='membership') then
  -- Bounded, limited-field directory; no raw register or contact export.
  v:=trim(left(coalesce(p->>'search',''),100));
  return jsonb_build_object('total',(select count(*) from public.members n where v='' or strpos(lower(n.full_name),lower(v))>0),
   'rows',coalesce((select jsonb_agg(to_jsonb(x) order by x.full_name,x.id) from
    (select n.id,n.full_name,n.details->>'membership_status' as membership_status,
     coalesce((select string_agg(c.title,', ' order by c.title) from oasis_private.ops_units z join public.content c on c.kind='ministry' and c.slug=z.unit_slug where z.member_id=n.id and z.status='active'),'') departments
     from public.members n where v='' or strpos(lower(n.full_name),lower(v))>0
     order by n.full_name,n.id limit 25 offset greatest(0,least(100000,coalesce((p->>'offset')::integer,0)))) x),'[]'::jsonb));
 elsif a='members_brief' and (membership or events) then
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.full_name) from (select n.id,n.full_name from public.members n order by n.full_name limit 2000) x),'[]');
 elsif a='approve_account' and membership then
  target_id:=(p->>'user_id')::uuid;mid:=nullif(p->>'member_id','')::uuid;
  if not owner and exists(select 1 from public.admin_roles ar where ar.user_id=target_id) then raise exception 'Only the owner may change a staff member’s account link' using errcode='42501';end if;
  if coalesce(p->>'state','') not in ('approved','declined','pending') then raise exception 'Invalid account status'; end if;
  select * into account from oasis_private.portal_accounts q where q.user_id=target_id for update;
  if not found then raise exception 'Account request not found';end if;
  if p->>'state'='approved' then
   select trim(au.email) into verified_email from auth.users au where au.id=target_id and au.email_confirmed_at is not null and not coalesce(au.is_anonymous,false);
   if verified_email is null or verified_email='' then raise exception 'The account email must be verified before approval';end if;
   membership_action:=coalesce(p->>'membership_action',case when mid is not null then 'link' else '' end);
   if membership_action not in ('new','link','account_only') then raise exception 'Refresh the dashboard and choose create member, link existing member or account only';end if;
   if membership_action='new' then
    if coalesce((p->>'confirmed')::boolean,false) is not true then raise exception 'Confirm the person is a genuine Oasis member';end if;
    if account.member_id is not null then mid:=account.member_id;
    else
     if mid is not null then raise exception 'Clear the existing member selection before creating a new record';end if;
     lock table public.members in share row exclusive mode;
     d:=jsonb_build_object('full_name',account.display_name,'phone',account.call_phone,'email',verified_email);
     if exists(select 1 from oasis_private.member_candidates(d)) then raise exception 'A possible existing member matches this name or contact. Review and link the correct record or resolve the match first.';end if;
     member_group:=coalesce(p->>'member_group','');
     if member_group not in ('','Adult','Teenager','Child') then raise exception 'Choose a valid member group';end if;
     perform set_config('oasis.registration_reservation',coalesce((select s.id::text from public.submissions s where s.registration_claimed_by=target_id and s.category='membership' and s.registration_number is not null and s.member_id is null and s.status in ('new','reviewed') and lower(trim(s.data->>'email'))=lower(verified_email) order by s.created_at desc limit 1),''),true);
     insert into public.members(full_name,phone,email,details) values(trim(account.display_name),trim(account.call_phone),verified_email,jsonb_build_object('membership_status','New member')||case when member_group<>'' then jsonb_build_object('member_group',member_group) else '{}'::jsonb end) returning id into mid;
     perform set_config('oasis.registration_reservation','',true);
    end if;
   elsif membership_action='link' then
    if mid is null then raise exception 'Select the existing member record';end if;
    if (account.state is distinct from 'approved' or account.member_id is distinct from mid) and coalesce((p->>'confirmed')::boolean,false) is not true then raise exception 'Confirm the person belongs to the selected member record';end if;
   else
    if account.member_id is not null then raise exception 'This account is already linked. Review the existing link before changing it.';end if;
    mid:=null;
   end if;
   if mid is not null and exists(select 1 from oasis_private.portal_accounts q where q.member_id=mid and q.user_id<>target_id) then raise exception 'Member is already linked to another account';end if;
  end if;
  if mid is not null and not exists(select 1 from public.members n where n.id=mid) then raise exception 'Member record not found';end if;
  delete from oasis_private.ops_unit_leaders z where z.user_id=target_id and exists(select 1 from oasis_private.portal_accounts q where q.user_id=target_id and (p->>'state'<>'approved' or q.member_id is distinct from mid));
  update oasis_private.portal_accounts set state=p->>'state',member_id=case when p->>'state'='approved' then mid else null end,membership_intent=case when p->>'state'='approved' and mid is not null then 'member' when p->>'state'='approved' and membership_action='account_only' then 'guest' else membership_intent end where user_id=target_id;
  if not found then raise exception 'Account request not found';end if;
  if p->>'state'='approved' and mid is not null then
   perform oasis_private.apply_department_claims(mid,(select q.department_choices from oasis_private.portal_accounts q where q.user_id=target_id));
   update public.submissions s set member_id=mid where s.registration_claimed_by=target_id and s.category='visitor' and s.member_id is null and lower(trim(s.data->>'email'))=lower(verified_email);
   update oasis_private.ops_participants t set member_id=mid where t.user_id=target_id and t.member_id is null and not exists(select 1 from oasis_private.ops_participants z where z.programme_id=t.programme_id and z.member_id=mid);
  end if;
  return '{"ok":true}';
 elsif a='review_profile' and membership then
  select * into ch from oasis_private.ops_profile_changes where ops_profile_changes.id=(p->>'id')::uuid and state='pending' for update;
  if not found then raise exception 'Request is no longer pending';end if;
  if not owner and exists(select 1 from public.admin_roles ar where ar.user_id=ch.user_id) then raise exception 'Only the owner may review a staff account’s profile request' using errcode='42501';end if;
  if (p?'expected_data' and p->'expected_data' is distinct from ch.data) or (ch.origin='signup_contact' and not(p?'expected_data')) then raise exception 'Profile request has changed. Refresh the review and compare the latest values.';end if;
  if p->>'state'='approved' then
   if jsonb_typeof(p->'fields') is distinct from 'array' or jsonb_array_length(p->'fields')=0 then raise exception 'Select the updates to approve';end if;
   if exists(select 1 from jsonb_array_elements_text(p->'fields') k where not(ch.data?k)) then raise exception 'Unknown requested field';end if;
   ch.data:=(select jsonb_object_agg(j.key,j.value) from jsonb_each(ch.data) j where j.key in (select jsonb_array_elements_text(p->'fields')));
   if not exists(select 1 from oasis_private.portal_accounts q where q.user_id=ch.user_id and q.state='approved' and q.member_id=ch.member_id) then raise exception 'Account link is no longer valid';end if;
   -- Prevent a conflicting contact assignment. Existing member name is never overwritten.
   if exists(select 1 from public.members n where n.id<>ch.member_id and ((ch.data?'phone' and public.normalize_phone(ch.data->>'phone') in (n.normalized_phone,public.normalize_phone(n.details->>'whatsapp_phone'))) or (ch.data?'whatsapp_phone' and public.normalize_phone(ch.data->>'whatsapp_phone') in (n.normalized_phone,public.normalize_phone(n.details->>'whatsapp_phone'))) or (ch.data?'email' and lower(ch.data->>'email')=lower(n.email)))) then raise exception 'Contact matches another profile; resolve manually';end if;
   if ch.data?'departments' then perform oasis_private.apply_department_claims(ch.member_id,ch.data->>'departments');end if;
   update public.members n set phone=coalesce(ch.data->>'phone',n.phone),email=coalesce(ch.data->>'email',n.email),details=n.details||(ch.data-'phone'-'email'-'departments') where n.id=ch.member_id and (ch.data-'departments')<>'{}'::jsonb;
  elsif p->>'state'<>'declined' then raise exception 'Invalid review status'; end if;
  update oasis_private.ops_profile_changes set state=p->>'state',approved_fields=case when p->>'state'='approved' then array(select jsonb_object_keys(ch.data)) else '{}'::text[] end where ops_profile_changes.id=ch.id;return '{"ok":true}';
 elsif a='programme_save' and events then
  target_id:=nullif(p->>'id','')::uuid;
  if target_id is null then
   insert into oasis_private.ops_programmes(title,kind,starts_at,description,published,registration_open,fee_copy)
   values(trim(p->>'title'),p->>'kind',(p->>'starts_at')::timestamptz,coalesce(p->>'description',''),coalesce((p->>'published')::boolean,false),coalesce((p->>'registration_open')::boolean,false),coalesce(p->>'fee_copy','')) returning ops_programmes.id into target_id;
  else
   update oasis_private.ops_programmes e set title=trim(p->>'title'),kind=p->>'kind',starts_at=(p->>'starts_at')::timestamptz,description=coalesce(p->>'description',''),published=coalesce((p->>'published')::boolean,false),registration_open=coalesce((p->>'registration_open')::boolean,false),fee_copy=coalesce(p->>'fee_copy',''),start_time_confirmed=true,calendar_sync_locked=true where e.id=target_id and not e.attendance_test;
  end if;
  return jsonb_build_object('id',target_id);
 elsif a='programme_state' and events then
  update oasis_private.ops_programmes e set
   checkin_open=case when p->>'operation'='open' then true when p->>'operation' in ('close','complete','archive') then false else e.checkin_open end,
   attendance_complete=case when p->>'operation'='complete' then true when p->>'operation'='open' then false else e.attendance_complete end,
   archived=case when p->>'operation'='archive' then true when p->>'operation'='restore' then false else e.archived end
  where e.id=(p->>'id')::uuid and not e.attendance_test and (p->>'operation'<>'open' or e.start_time_confirmed) and p->>'operation' in ('open','close','complete','archive','restore');
  if not found then raise exception 'Programme/action not found';end if;return '{"ok":true}';
 elsif a='participants' and events then
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.display_name) from (select id,member_id,display_name,registered_at,attended_at,attendance_method,payment_status,certificate,feedback,pass_code from oasis_private.ops_participants where programme_id=(p->>'id')::uuid and attendance_superseded_by is null order by display_name limit 2000) x),'[]');
 elsif a='staff_guest' and events then
  select * into prog from oasis_private.ops_programmes e where e.id=(p->>'programme_id')::uuid and not e.archived;
  if prog.id is null then raise exception 'Programme not found';end if;
  v:=trim(coalesce(p->>'display_name',''));
  if length(v) not between 1 and 200 then raise exception 'Enter participant name';end if;
  perform pg_advisory_xact_lock(hashtextextended(prog.id::text,0));
  if exists(select 1 from oasis_private.ops_participants t where t.programme_id=prog.id and t.attendance_superseded_by is null and lower(trim(t.display_name))=lower(v)) then raise exception 'A participant with that name already exists. Review the register first.';end if;
  insert into oasis_private.ops_participants(programme_id,display_name,attended_at,attendance_method,payment_status) values(prog.id,v,now(),'staff',case when prog.fee_copy='' then 'not required' else 'pending' end);
  return '{"ok":true}';
 elsif a='staff_attendance' and events then
  select * into prog from oasis_private.ops_programmes e where e.id=(p->>'programme_id')::uuid and not e.archived for no key update;
  if prog.id is null then raise exception 'Programme not found';end if;
  perform pg_advisory_xact_lock(hashtextextended(prog.id::text,0));
  mid:=nullif(p->>'member_id','')::uuid;
  if mid is not null then
   select * into m from public.members n where n.id=mid;if not found then raise exception 'Member not found';end if;
   perform oasis_private.match_approved_event_participant(prog.id,m.full_name,m.phone,m.email,mid,(select a.user_id from oasis_private.portal_accounts a where a.member_id=mid and a.state='approved'),null);
   select * into part from oasis_private.ops_participants t where t.programme_id=prog.id and t.member_id=mid and t.attendance_superseded_by is null;
   if part.id is null then
    insert into oasis_private.ops_participants(programme_id,member_id,display_name,payment_status) values(prog.id,mid,m.full_name,case when prog.fee_copy='' then 'not required' else 'pending' end) returning * into part;
   end if;
  else select * into part from oasis_private.ops_participants t where t.programme_id=prog.id and t.pass_code=(p->>'pass_code')::uuid and t.attendance_superseded_by is null;end if;
  if part.id is null then raise exception 'Pass not recognised for this programme';end if;
  update oasis_private.ops_participants t set attended_at=coalesce(t.attended_at,now()),attendance_method=case when t.attended_at is null then 'staff' else t.attendance_method end where t.id=part.id;
  return jsonb_build_object('name',part.display_name);
 elsif a='participant_update' and events then
  update oasis_private.ops_participants t set
   payment_status=coalesce(p->>'payment_status',t.payment_status),
   certificate=case when p?'certificate' then (p->>'certificate')::boolean else t.certificate end,
   attended_at=case when p->>'operation'='undo_checkin' then null else t.attended_at end,
   attendance_method=case when p->>'operation'='undo_checkin' then null else t.attendance_method end
  where t.id=(p->>'id')::uuid and (not coalesce((p->>'certificate')::boolean,false) or t.attended_at is not null);
  if not found then raise exception 'Participant not found or attendance not verified';end if;return '{"ok":true}';
 elsif a='absence_report' and owner then
  -- Only sessions explicitly marked complete, never infer actual absence from incomplete records.
  with sessions as(select e.id from oasis_private.ops_programmes e where e.kind='service' and e.attendance_complete and not e.archived and e.starts_at<=now() order by e.starts_at desc limit 3)
  select jsonb_build_object('sessions',(select count(*) from sessions),'not_recorded',case when (select count(*) from sessions)=3 then coalesce((select jsonb_agg(jsonb_build_object('id',n.id,'full_name',n.full_name) order by n.full_name) from public.members n where not exists(select 1 from oasis_private.ops_participants t join sessions s on s.id=t.programme_id where t.member_id=n.id and t.attended_at is not null)),'[]') else '[]'::jsonb end) into result;
  return result;
 elsif a='followups' and (membership or r='membership') then
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select s.id,s.created_at,s.data->>'full_name' as name,s.data->>'phone' as phone,s.data->>'whatsapp_phone' as whatsapp,s.data->>'follow_up' as permission,s.data->>'interested_unit' as interested_unit,s.status,coalesce(f.state,'new') stage,f.assigned_to,f.next_contact,f.last_contact,f.notes from public.submissions s left join oasis_private.ops_followups f on f.visitor_id=s.id where s.category='visitor' and s.status<>'archived' order by s.created_at desc limit 500) x),'[]');
 elsif a='followup_save' and (membership or r='membership') then
  target_id:=(p->>'id')::uuid;
  if not exists(select 1 from public.submissions s where s.id=target_id and s.category='visitor') then raise exception 'Visitor not found';end if;
  if nullif(p->>'assigned_to','') is not null and not exists(select 1 from public.admin_roles z where z.user_id=(p->>'assigned_to')::uuid and z.role in ('owner','membership','records')) then raise exception 'Select a membership officer';end if;
  insert into oasis_private.ops_followups(visitor_id,assigned_to,state,next_contact,last_contact,notes) values(target_id,nullif(p->>'assigned_to','')::uuid,p->>'state',nullif(p->>'next_contact','')::date,nullif(p->>'last_contact','')::date,coalesce(p->>'notes',''))
   on conflict(visitor_id) do update set assigned_to=excluded.assigned_to,state=excluded.state,next_contact=excluded.next_contact,last_contact=excluded.last_contact,notes=excluded.notes,updated_at=now();
  return '{"ok":true}';
 elsif a='care_list' and care then
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select * from oasis_private.ops_care order by created_at desc limit 500) x),'[]');
 elsif a='prayer_tracker' and care then
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select s.id,s.created_at,s.data->>'full_name' as name,coalesce(z.state,'received') state,z.assigned_to,z.notes from public.submissions s left join oasis_private.ops_prayer_status z on z.submission_id=s.id where s.category='prayer' and s.status<>'archived' order by s.created_at desc limit 300) x),'[]');
 elsif a='prayer_track' and care then
  target_id:=(p->>'id')::uuid;
  if not exists(select 1 from public.submissions s where s.id=target_id and s.category='prayer') then raise exception 'Prayer request not found';end if;
  if nullif(p->>'assigned_to','') is not null and not exists(select 1 from public.admin_roles z where z.user_id=(p->>'assigned_to')::uuid and z.role in ('owner','prayer')) then raise exception 'Choose a prayer care officer';end if;
  insert into oasis_private.ops_prayer_status(submission_id,state,assigned_to,notes) values(target_id,p->>'state',nullif(p->>'assigned_to','')::uuid,coalesce(p->>'notes','')) on conflict(submission_id) do update set state=excluded.state,assigned_to=excluded.assigned_to,notes=excluded.notes,updated_at=now();
  return '{"ok":true}';
 elsif a='care_save' and care then
  if nullif(p->>'assigned_to','') is not null and not exists(select 1 from public.admin_roles z where z.user_id=(p->>'assigned_to')::uuid and z.role in ('owner','prayer')) then raise exception 'Choose a prayer care officer';end if;
  target_id:=nullif(p->>'id','')::uuid;
  if target_id is null then insert into oasis_private.ops_care(display_name,category,request,preferred_date,status,confidential_note,assigned_to) values(trim(coalesce(p->>'display_name','')),p->>'category',p->>'request',nullif(p->>'preferred_date','')::date,p->>'status',coalesce(p->>'note',''),nullif(p->>'assigned_to','')::uuid);
  else update oasis_private.ops_care c set status=p->>'status',confidential_note=coalesce(p->>'note',''),preferred_date=nullif(p->>'preferred_date','')::date,assigned_to=nullif(p->>'assigned_to','')::uuid where c.id=target_id;end if;
  return '{"ok":true}';
 elsif a='unit_add' and membership then
  dep:=p->>'unit';if r='records' and dep='church-leadership' then raise exception 'Only the owner may change Church Leadership membership' using errcode='42501';end if;if not exists(select 1 from public.content c where c.kind='ministry' and c.slug=dep) then raise exception 'Unknown department';end if;
  insert into oasis_private.ops_units(unit_slug,member_id,role_label,status) values(dep,(p->>'member_id')::uuid,coalesce(p->>'role_label',''),'active') on conflict(unit_slug,member_id) do update set status='active',role_label=excluded.role_label;
  return '{"ok":true}';
 elsif a='unit_leader' and owner then
  dep:=p->>'unit';target_id:=(p->>'user_id')::uuid;
  if not exists(select 1 from public.content c where c.kind='ministry' and c.slug=dep) then raise exception 'Unknown department';end if;
  if coalesce((p->>'enabled')::boolean,false) then
   if not exists(select 1 from oasis_private.portal_accounts q where q.user_id=target_id and q.state='approved' and q.member_id is not null) then raise exception 'Approve and link the leader account first';end if;
   insert into oasis_private.ops_unit_leaders(unit_slug,user_id) values(dep,target_id) on conflict do nothing;
  else delete from oasis_private.ops_unit_leaders where unit_slug=dep and user_id=target_id;end if;return '{"ok":true}';
 elsif a='template_save' and owner then
  insert into oasis_private.ops_templates(title,body) values(trim(p->>'title'),trim(p->>'body'));return '{"ok":true}';
 elsif a='audit' and owner then
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.occurred_at desc) from (select z.id,z.object_type,z.row_key,z.action,z.occurred_at,au.email as actor from oasis_private.ops_audit z left join auth.users au on au.id=z.actor order by z.occurred_at desc limit 300) x),'[]');
 elsif a='recovery' and owner then
  return coalesce((select jsonb_agg(jsonb_build_object('id',z.id,'object_type',z.object_type,'row_key',z.row_key,'deleted_at',z.deleted_at,'restored_at',z.restored_at) order by z.deleted_at desc) from (select * from oasis_private.ops_recovery order by deleted_at desc limit 300) z),'[]');
 elsif a='restore' and owner then
  select * into rec from oasis_private.ops_recovery z where z.id=(p->>'id')::bigint and restored_at is null for update;
  if not found then raise exception 'Recovery record not available';end if;
  case rec.object_type
   when 'members' then insert into public.members select * from jsonb_populate_record(null::public.members,rec.data);
   when 'submissions' then insert into public.submissions select * from jsonb_populate_record(null::public.submissions,rec.data);
   when 'content' then insert into public.content select * from jsonb_populate_record(null::public.content,rec.data);
   when 'forms' then insert into public.forms select * from jsonb_populate_record(null::public.forms,rec.data);
   else raise exception 'Unsupported recovery record';
  end case;
  update oasis_private.ops_recovery z set restored_at=now() where z.id=rec.id;return '{"ok":true}';
 elsif a='backup' and owner then
  -- Explicit private export. No auth tokens, exam answer keys/code secrets, or storage credentials.
  return jsonb_build_object('exported_at',now(),'members',(select coalesce(jsonb_agg(to_jsonb(n)),'[]') from public.members n),
   'submissions',(select coalesce(jsonb_agg(to_jsonb(n)),'[]') from public.submissions n),
   'member_history',(select coalesce(jsonb_agg(to_jsonb(n)),'[]') from public.member_change_history n),
   'programmes',(select coalesce(jsonb_agg(to_jsonb(n)-'checkin_code'),'[]') from oasis_private.ops_programmes n),
   'participants',(select coalesce(jsonb_agg(to_jsonb(n)-'pass_code'),'[]') from oasis_private.ops_participants n),
   'accounts',(select coalesce(jsonb_agg(to_jsonb(n)),'[]') from oasis_private.portal_accounts n),
   'followups',(select coalesce(jsonb_agg(to_jsonb(n)),'[]') from oasis_private.ops_followups n),
   'care',(select coalesce(jsonb_agg(to_jsonb(n)),'[]') from oasis_private.ops_care n),
   'units',(select coalesce(jsonb_agg(to_jsonb(n)),'[]') from oasis_private.ops_units n),
   'unit_leaders',(select coalesce(jsonb_agg(to_jsonb(n)),'[]') from oasis_private.ops_unit_leaders n),
   'profile_changes',(select coalesce(jsonb_agg(to_jsonb(n)),'[]') from oasis_private.ops_profile_changes n),
   'reading',(select coalesce(jsonb_agg(to_jsonb(n)),'[]') from oasis_private.ops_reading n),
   'saved',(select coalesce(jsonb_agg(to_jsonb(n)),'[]') from oasis_private.ops_saved n),
   'recovery',(select coalesce(jsonb_agg(to_jsonb(n)),'[]') from oasis_private.ops_recovery n),
   'templates',(select coalesce(jsonb_agg(to_jsonb(n)),'[]') from oasis_private.ops_templates n), 'prayer_tracker',(select coalesce(jsonb_agg(to_jsonb(n)),'[]') from oasis_private.ops_prayer_status n));
 else raise exception 'Action not authorised';
 end if;
end $function$;

CREATE OR REPLACE FUNCTION oasis_private.event_registration_staff(p_action text, p_receipt uuid DEFAULT NULL::uuid, p_programme uuid DEFAULT NULL::uuid, p_decision text DEFAULT NULL::text, p_payment text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare s public.submissions%rowtype; pg oasis_private.ops_programmes%rowtype; t oasis_private.ops_participants%rowtype;
 uid uuid; mid uuid; recipient uuid; num bigint; enabled boolean; notice_count int:=0; candidate_count int; result jsonb; notice_title text; msg text;
begin
 if auth.uid() is null or coalesce(oasis_private.my_role(),'') not in ('owner','events') then raise exception 'Programme administrator required' using errcode='42501';end if;
 if p_action='inspect' then
  select * into s from public.submissions where id=p_receipt and form_slug='event-registration' and category='event';
  if not found then raise exception 'Event registration not found';end if;
  return jsonb_build_object('state',coalesce(s.event_decision,'pending'),'programme_id',s.event_programme_id,'receipt',oasis_private.event_registration_receipt(s.id),'staff_pass',(select pt.pass_code from oasis_private.ops_participants pt where pt.id=s.event_participant_id and pt.attendance_superseded_by is null),
   'programmes',coalesce((select jsonb_agg(to_jsonb(q) order by q.matches desc,q.starts_at desc) from
     (select id,title,starts_at,fee_copy,(lower(trim(title))=lower(trim(s.data->>'event'))) as matches
      from oasis_private.ops_programmes where not archived and not attendance_test and start_time_confirmed
      and not attendance_complete and lower(trim(title))=lower(trim(s.data->>'event'))
      order by (starts_at>=now()) desc,starts_at desc limit 40) q),'[]'));
 elsif p_action='programme' or p_action='remind' then
  select * into pg from oasis_private.ops_programmes where id=p_programme and not attendance_test;
  if not found then raise exception 'Programme not found';end if;
  if p_action='programme' then
   return coalesce((select jsonb_agg(to_jsonb(q) order by q.created_at desc) from
    (select sub.id,sub.data->>'full_name' name,sub.data->>'event' event,sub.created_at,coalesce(sub.event_decision,'pending') state,
      pt.event_registration_no registration_number,pt.payment_status
      from public.submissions sub left join oasis_private.ops_participants pt on pt.id=sub.event_participant_id
      where sub.form_slug='event-registration' and sub.category='event' and sub.status<>'archived'
      and (sub.event_programme_id=pg.id or (sub.event_programme_id is null and lower(trim(sub.data->>'event'))=lower(trim(pg.title))))
      order by sub.created_at desc limit 2000) q),'[]');
  end if;
  if pg.archived or pg.attendance_complete or pg.starts_at<=now() then raise exception 'Reminders are only available for upcoming programmes';end if;
  select email_enabled into enabled from oasis_private.connect_settings;
  for recipient in select distinct q.user_id from
   (select oasis_private.event_registration_account(sub) user_id from public.submissions sub where sub.form_slug='event-registration' and sub.event_programme_id=pg.id and sub.event_decision='approved' and sub.status<>'archived') q
   join oasis_private.portal_accounts a on a.user_id=q.user_id where oasis_private.manual_recipient_ok(a.user_id,a.member_id)
  loop
   if not exists(select 1 from oasis_private.connect_notices where key='event-reminder:'||pg.id::text||':'||recipient::text||':'||(now() at time zone 'Africa/Lagos')::date::text) then
    perform oasis_private.connect_notice('event-reminder:'||pg.id::text||':'||recipient::text||':'||(now() at time zone 'Africa/Lagos')::date::text,recipient,null,'registration','Programme reminder',left(pg.title||' starts '||to_char(pg.starts_at at time zone 'Africa/Lagos','DD Mon YYYY, HH24:MI')||' WAT. Please check your registration in My Oasis.',1600),coalesce(enabled,false));
    notice_count:=notice_count+1;
   end if;
  end loop;
  return jsonb_build_object('queued',notice_count);
 elsif p_action<>'decide' then raise exception 'Unknown registration action';end if;

 select * into s from public.submissions where id=p_receipt and form_slug='event-registration' and category='event' and status<>'archived' for update;
 if not found then raise exception 'Event registration not found';end if;
 if p_decision is null or p_decision not in ('approved','declined') then raise exception 'Choose approval or decline';end if;
 if s.event_decision is not null then raise exception 'Registration has already been decided; review its participant record instead';end if;
 if p_decision='approved' then
  select * into pg from oasis_private.ops_programmes where id=p_programme and not archived and not attendance_test and start_time_confirmed and not attendance_complete for no key update;
  if not found then raise exception 'Select a valid, active programme with a confirmed start time';end if;
  perform pg_advisory_xact_lock(hashtextextended(p_programme::text,0));
  if p_payment is null or p_payment not in ('not required','pending','paid','waived') then raise exception 'Choose the payment status';end if;
  if nullif(pg.fee_copy,'') is not null and p_payment='not required' then raise exception 'Select pending, paid or waived for this paid programme';end if;
  uid:=oasis_private.event_registration_account(s);
  if uid is not null then select a.member_id into mid from oasis_private.portal_accounts a where a.user_id=uid;
  elsif s.member_id is not null and coalesce(s.match_type,'')<>'ambiguous' then
   select m.id into mid from public.members m where m.id=s.member_id and oasis_private.member_name_key(m.full_name)=oasis_private.member_name_key(s.data->>'full_name')
   and length(public.normalize_phone(s.data->>'phone'))>=7 and m.normalized_phone=public.normalize_phone(s.data->>'phone') and lower(trim(m.email))=lower(trim(s.data->>'email'));
  end if;
  select count(*) into candidate_count from oasis_private.ops_participants z where z.programme_id=pg.id and z.attendance_superseded_by is null and
    ((uid is not null and z.user_id=uid) or (mid is not null and z.member_id=mid) or z.guest_submission_id=s.id
       or exists(select 1 from public.submissions other where
        ((other.id=z.guest_submission_id and other.category='visitor' and other.form_slug in ('attendance-visitor','first-timer'))
        or (other.event_participant_id=z.id and other.form_slug='event-registration' and other.event_decision='approved'))
        and other.status<>'archived' and coalesce(other.match_type,'')<>'ambiguous' and coalesce(s.match_type,'')<>'ambiguous'
        and length(public.normalize_phone(s.data->>'phone'))>=7 and nullif(trim(s.data->>'email'),'') is not null
        and oasis_private.member_name_key(other.data->>'full_name')=oasis_private.member_name_key(s.data->>'full_name')
        and public.normalize_phone(other.data->>'phone')=public.normalize_phone(s.data->>'phone')
        and (lower(trim(other.data->>'email'))=lower(trim(s.data->>'email')) or (other.category='visitor' and nullif(trim(other.data->>'email'),'') is null))));
  if candidate_count>1 then raise exception 'Multiple participant records match; reconcile the duplicate attendance before approval';end if;
  select * into t from oasis_private.ops_participants z where z.programme_id=pg.id and z.attendance_superseded_by is null and
    ((uid is not null and z.user_id=uid) or (mid is not null and z.member_id=mid) or z.guest_submission_id=s.id
       or exists(select 1 from public.submissions other where
        ((other.id=z.guest_submission_id and other.category='visitor' and other.form_slug in ('attendance-visitor','first-timer'))
        or (other.event_participant_id=z.id and other.form_slug='event-registration' and other.event_decision='approved'))
        and other.status<>'archived' and coalesce(other.match_type,'')<>'ambiguous' and coalesce(s.match_type,'')<>'ambiguous'
        and length(public.normalize_phone(s.data->>'phone'))>=7 and nullif(trim(s.data->>'email'),'') is not null
        and oasis_private.member_name_key(other.data->>'full_name')=oasis_private.member_name_key(s.data->>'full_name')
        and public.normalize_phone(other.data->>'phone')=public.normalize_phone(s.data->>'phone')
        and (lower(trim(other.data->>'email'))=lower(trim(s.data->>'email')) or (other.category='visitor' and nullif(trim(other.data->>'email'),'') is null)))) limit 1 for update;
  if t.id is null then
   insert into oasis_private.ops_participants(programme_id,user_id,member_id,display_name,guest_submission_id,payment_status,event_registration_no)
   values(pg.id,uid,mid,trim(s.data->>'full_name'),case when uid is null and mid is null then s.id end,p_payment,nextval('oasis_private.event_registration_number_seq')) returning * into t;
  else
   -- Preserve existing attendance, certificate and payment; a reused record must be edited in Programme Management.
   if (uid is not null and t.user_id is not null and uid<>t.user_id) or (mid is not null and t.member_id is not null and mid<>t.member_id) then raise exception 'Existing participant belongs to a different identity';end if;
   update oasis_private.ops_participants set event_registration_no=coalesce(event_registration_no,nextval('oasis_private.event_registration_number_seq')),user_id=coalesce(user_id,uid),member_id=coalesce(member_id,mid) where id=t.id returning * into t;
  end if;
  update public.submissions set event_decision='approved',event_programme_id=pg.id,event_participant_id=t.id,event_decided_at=now(),
   status='reviewed',reviewed_at=coalesce(reviewed_at,now()) where id=s.id;
  notice_title:='Programme registration approved';msg:=pg.title||' registration confirmed. Your registration number is OWBC-E-'||t.event_registration_no||'. Open My Oasis for your pass and payment status.';
 else
  if p_programme is not null then select * into pg from oasis_private.ops_programmes where id=p_programme and not attendance_test; if not found then raise exception 'Programme not found';end if;end if;
  uid:=oasis_private.event_registration_account(s);
  update public.submissions set event_decision='declined',event_programme_id=pg.id,event_decided_at=now(),status='reviewed',reviewed_at=coalesce(reviewed_at,now()) where id=s.id;
  notice_title:='Programme registration update';msg:='Your registration for '||coalesce(pg.title,s.data->>'event','the programme')||' was not approved. Please contact the church for assistance.';
 end if;
 if uid is not null and exists(select 1 from oasis_private.portal_accounts a where a.user_id=uid and oasis_private.manual_recipient_ok(a.user_id,a.member_id)) then
  select email_enabled into enabled from oasis_private.connect_settings;
  perform oasis_private.connect_notice('event-decision:'||s.id::text,uid,null,'registration',notice_title,left(msg,1600),coalesce(enabled,false));
  notice_count:=1;
 end if;
 insert into oasis_private.ops_audit(actor,object_type,row_key,action) values(auth.uid(),'event registration',s.id::text,'Registration '||p_decision);
 return jsonb_build_object('receipt',oasis_private.event_registration_receipt(s.id),'staff_pass',(select pt.pass_code from oasis_private.ops_participants pt where pt.id=s.event_participant_id and pt.attendance_superseded_by is null),'queued',notice_count);
end $function$;

