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
    -- Old clients do not implement the confirmation card; retain the previous strict exact-contact behaviour.
    if sid is null and mid is null and candidate->>'event_receipt' is null then pending_review:=true; end if;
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


