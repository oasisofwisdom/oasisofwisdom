-- Event receipts remain independent documents; visitor identity is a shared reference.
create or replace function oasis_private.event_visitor_candidate(n text, ph text, em text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare nm text:=oasis_private.member_name_key(n); pk text:=public.normalize_phone(ph); ek text:=lower(trim(coalesce(em,''))); rid uuid; linked_count int; conflicts int;
begin
 if nm='' or length(pk)<7 or ek='' then return '{"state":"none"}';end if;
 select count(*) filter(where lower(trim(coalesce(s.data->>'email','')))<>ek),
        count(distinct s.attendance_identity_id),
        (array_agg(s.id order by s.created_at,s.id) filter(where lower(trim(coalesce(s.data->>'email','')))=ek))[1]
 into conflicts,linked_count,rid
 from public.submissions s
 where s.form_slug='event-registration' and s.category='event' and s.status<>'archived'
 and s.event_decision is distinct from 'declined' and coalesce(s.match_type,'')<>'ambiguous'
 and oasis_private.member_name_key(s.data->>'full_name')=nm and public.normalize_phone(s.data->>'phone')=pk;
 if rid is null then return '{"state":"none"}';end if;
 if conflicts>0 or linked_count>0 then return '{"state":"review"}';end if;
 -- Exact name, phone and email supplied by the visitor, not an unverified lookup.
 -- The public confirmation handler only exposes the entered name and masked contact hints.
 return jsonb_build_object('state','match','event_receipt',rid,'registered_name',trim(n),
   'phone_hint',left(pk,3)||'••••'||right(pk,3),'email_registered',true,'email_hint',oasis_private.attendance_mask_email(ek));
end $$;
revoke all on function oasis_private.event_visitor_candidate(text,text,text) from public,anon,authenticated;

create or replace function oasis_private.link_event_visitor_history(p_identity uuid,n text,ph text,em text,p_current uuid)
returns void language plpgsql security definer set search_path='' as $$
declare nm text:=oasis_private.member_name_key(n); pk text:=public.normalize_phone(ph); ek text:=lower(trim(coalesce(em,''))); item record; participant uuid;
begin
 if nm='' or length(pk)<7 or ek='' or not exists(select 1 from public.submissions v where v.id=p_identity and v.category='visitor' and v.form_slug in ('first-timer','attendance-visitor') and v.status<>'archived' and v.attendance_identity_id is null and coalesce(v.match_type,'')<>'ambiguous') then return;end if;
 -- Never move records already associated with a different visitor, or link a disputed match.
 if exists(select 1 from public.submissions s where s.form_slug='event-registration' and s.category='event' and s.status<>'archived'
   and s.event_decision is distinct from 'declined' and coalesce(s.match_type,'')<>'ambiguous'
   and oasis_private.member_name_key(s.data->>'full_name')=nm and public.normalize_phone(s.data->>'phone')=pk
   and (lower(trim(coalesce(s.data->>'email','')))<>ek or (s.attendance_identity_id is not null and s.attendance_identity_id<>p_identity))) then return;end if;
 -- Keep the submitted form, private receipt, approval, payment, and pass untouched.
 -- Skip a busy row rather than obstruct a different programme's active check-in.
 for item in select s.id,s.event_participant_id,s.event_programme_id from public.submissions s
  where s.form_slug='event-registration' and s.category='event' and s.status<>'archived'
   and s.event_decision is distinct from 'declined' and coalesce(s.match_type,'')<>'ambiguous'
   and oasis_private.member_name_key(s.data->>'full_name')=nm and public.normalize_phone(s.data->>'phone')=pk
   and lower(trim(coalesce(s.data->>'email','')))=ek and (s.attendance_identity_id is null or s.attendance_identity_id=p_identity)
  order by s.id for update skip locked
 loop
  update public.submissions set attendance_identity_id=p_identity where id=item.id and attendance_identity_id is null;
  if item.event_participant_id is not null and item.event_programme_id is distinct from p_current then
   select t.id into participant from oasis_private.ops_participants t where t.id=item.event_participant_id
    and t.attendance_superseded_by is null and (t.guest_submission_id is null or t.guest_submission_id=item.id)
    and t.member_id is null and not exists(select 1 from oasis_private.ops_participants other where other.programme_id=t.programme_id and other.id<>t.id and other.guest_submission_id=p_identity)
    for update skip locked;
   if found then
    begin
     update oasis_private.ops_participants set guest_submission_id=p_identity where id=participant;
    exception when unique_violation then
     -- A historical duplicate needs programme staff reconciliation; leave both records intact.
     null;
    end;
   end if;
  end if;
 end loop;
end $$;
revoke all on function oasis_private.link_event_visitor_history(uuid,text,text,text,uuid) from public,anon,authenticated;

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
  if candidate->>'state'='none' then candidate:=oasis_private.event_visitor_candidate(full_name,phone,email);end if;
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
 if not pending_review then
  perform oasis_private.link_event_visitor_history(sid,full_name,phone,coalesce(nullif(email,''),s.data->>'email'),pid);
  matched_event:=oasis_private.match_approved_event_participant(pid,full_name,phone,coalesce(nullif(email,''),s.data->>'email'),null,null,sid);end if;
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


CREATE OR REPLACE FUNCTION oasis_private.event_registration_staff(p_action text, p_receipt uuid DEFAULT NULL::uuid, p_programme uuid DEFAULT NULL::uuid, p_decision text DEFAULT NULL::text, p_payment text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare s public.submissions%rowtype; pg oasis_private.ops_programmes%rowtype; t oasis_private.ops_participants%rowtype;
 uid uuid; mid uuid; guest_identity uuid; recipient uuid; num bigint; enabled boolean; notice_count int:=0; candidate_count int; result jsonb; notice_title text; msg text;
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
  if coalesce(s.match_type,'')<>'ambiguous' and nullif(trim(s.data->>'email'),'') is not null then
   guest_identity:=oasis_private.find_guest_identity(s.data->>'full_name',s.data->>'phone',s.data->>'email');
   if guest_identity is not null and s.attendance_identity_id is not null and s.attendance_identity_id<>guest_identity then guest_identity:=null;end if;
  end if;
  select count(*) into candidate_count from oasis_private.ops_participants z where z.programme_id=pg.id and z.attendance_superseded_by is null and
    ((uid is not null and z.user_id=uid) or (mid is not null and z.member_id=mid) or z.guest_submission_id=s.id or (guest_identity is not null and z.guest_submission_id=guest_identity)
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
    ((uid is not null and z.user_id=uid) or (mid is not null and z.member_id=mid) or z.guest_submission_id=s.id or (guest_identity is not null and z.guest_submission_id=guest_identity)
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
   values(pg.id,uid,mid,trim(s.data->>'full_name'),case when uid is null and mid is null then coalesce(guest_identity,s.id) end,p_payment,nextval('oasis_private.event_registration_number_seq')) returning * into t;
  else
   -- Preserve existing attendance, certificate and payment; a reused record must be edited in Programme Management.
   if (uid is not null and t.user_id is not null and uid<>t.user_id) or (mid is not null and t.member_id is not null and mid<>t.member_id) then raise exception 'Existing participant belongs to a different identity';end if;
   update oasis_private.ops_participants set event_registration_no=coalesce(event_registration_no,nextval('oasis_private.event_registration_number_seq')),user_id=coalesce(user_id,uid),member_id=coalesce(member_id,mid) where id=t.id returning * into t;
  end if;
  update public.submissions set event_decision='approved',event_programme_id=pg.id,event_participant_id=t.id,event_decided_at=now(),
   status='reviewed',reviewed_at=coalesce(reviewed_at,now()),attendance_identity_id=coalesce(attendance_identity_id,guest_identity) where id=s.id;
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
