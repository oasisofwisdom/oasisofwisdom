
-- Exact registration matching must not choose arbitrarily between duplicate identities.
create or replace function oasis_private.find_guest_identity(n text,ph text,em text,exclude_id uuid default null) returns uuid
language sql stable security definer set search_path='' as $$
 select case when count(*)=1 then (array_agg(s.id))[1] end
 from public.submissions s where s.category='visitor' and s.form_slug in ('first-timer','attendance-visitor')
 and s.attendance_identity_id is null and s.id is distinct from exclude_id and s.status<>'archived'
 and not (s.match_type='ambiguous' and s.duplicate_submission and s.status='new')
 and oasis_private.member_name_key(s.data->>'full_name')=oasis_private.member_name_key(n)
 and public.normalize_phone(s.data->>'phone')=public.normalize_phone(ph)
 and lower(trim(coalesce(s.data->>'email','')))=lower(trim(coalesce(em,'')))
 and length(public.normalize_phone(ph))>=7 and oasis_private.member_name_key(n)<>''
$$;
-- A reviewed canonical or child registration may link an older visitor to a member.
create or replace function oasis_private.attendance_verified_member(sid uuid) returns uuid
language sql stable security definer set search_path='' as $$
 select case when count(distinct f.member_id)=1 then (array_agg(distinct f.member_id))[1] end
 from public.submissions f where (f.id=sid or f.attendance_identity_id=sid) and f.member_id is not null and f.status in ('reviewed','merged')
$$;
revoke all on function oasis_private.attendance_verified_member(uuid) from public,anon,authenticated;

-- Private candidate finder: only compatible, unique name + phone matches are eligible.
-- A supplied email may disambiguate exact-email matches; a contradictory email never matches.
create or replace function oasis_private.attendance_identity_candidate(n text,ph text,em text,exclude_id uuid default null) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare nk text:=oasis_private.member_name_key(n); pk text:=public.normalize_phone(ph); ek text:=lower(trim(coalesce(em,''))); sid uuid; mid uuid; cnt int; related int; member_count int; linked_member uuid;
begin
 if length(nk)<2 or length(pk)<7 then return '{"state":"none"}'; end if;
 with candidates as (
  select s.id,lower(trim(coalesce(s.data->>'email',''))) as email
  from public.submissions s
  where s.category='visitor' and s.form_slug in ('first-timer','attendance-visitor') and s.attendance_identity_id is null
  and s.id is distinct from exclude_id and s.status<>'archived'
  and not (s.match_type='ambiguous' and s.duplicate_submission and s.status='new')
  and oasis_private.member_name_key(s.data->>'full_name')=nk and public.normalize_phone(s.data->>'phone')=pk
 ), compatible as (
  select * from candidates where ek='' or email='' or email=ek
 ), preferred as (
  select * from compatible where ek='' or email=ek or not exists(select 1 from compatible where email=ek)
 )
 select (select count(*) from candidates),count(*),case when count(*)=1 then (array_agg(id))[1] end
 into related,cnt,sid from preferred;
 mid:=oasis_private.unique_attendance_member(n,ph,em);
 select count(*) into member_count from public.members m
 where m.normalized_phone=pk and oasis_private.member_name_key(m.full_name)=nk;
 if sid is not null then
  linked_member:=oasis_private.attendance_verified_member(sid);
 end if;
 if cnt>1 or (sid is null and related>0) or (linked_member is not null and mid is not null and linked_member<>mid)
 or (member_count>0 and mid is null and linked_member is null and sid is null) then
  return '{"state":"review"}';
 end if;
 mid:=coalesce(linked_member,mid);
 if sid is not null or mid is not null then
  return jsonb_build_object('state','match','sid',sid,'mid',mid);
 end if;
 return '{"state":"none"}';
end $$;
-- This helper stays internal. The caller receives only a masked confirmation based
-- on data they already entered; never an internal ID, stored name, phone or email.
revoke all on function oasis_private.attendance_identity_candidate(text,text,text,uuid) from public,anon,authenticated;

CREATE OR REPLACE FUNCTION oasis_private.record_guest_attendance(pid uuid, p jsonb, by_code boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare prog oasis_private.ops_programmes%rowtype; s public.submissions%rowtype; existing public.submissions%rowtype; sid uuid; full_name text; phone text; email text; kind text; n bigint; mid uuid; mnum bigint; part oasis_private.ops_participants%rowtype; before_mark boolean; result jsonb; f_version int; candidate jsonb; choice text; match_key text; pending_review boolean:=false;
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
  candidate:=oasis_private.attendance_identity_candidate(full_name,phone,email);
  choice:=coalesce(p->>'identity_response','');
  match_key:=md5(pid::text||'|'||candidate::text||'|'||oasis_private.member_name_key(full_name)||'|'||public.normalize_phone(phone)||'|'||email);
  if candidate->>'state'='match' then
   if choice='review' and p->>'match_key'=match_key then pending_review:=true;
   elsif choice='yes' and p->>'match_key'=match_key then
    sid:=(candidate->>'sid')::uuid;mid:=(candidate->>'mid')::uuid;
   elsif p->>'confirmation_version'='1' then
    return jsonb_build_object('ok',false,'identity_confirmation','match','match_key',match_key);
   else
    -- Older cached clients remain functional with the original strict matching rule.
    sid:=oasis_private.find_guest_identity(full_name,phone,email);
    mid:=oasis_private.unique_attendance_member(full_name,phone,email);
    if sid is null and mid is null then pending_review:=true; end if;
   end if;
  elsif candidate->>'state'='review' then
   if p->>'confirmation_version'='1' and (choice is distinct from 'review' or p->>'match_key' is distinct from match_key) then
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
   -- Never expose the matched member's name, membership number, or account to public callers.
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
 select * into part from oasis_private.ops_participants where programme_id=pid and guest_submission_id=sid;
 if found then
  if part.attendance_superseded_by is not null or part.attended_at is not null then return jsonb_build_object('ok',true,'already',true,'message','Attendance was already recorded.','visitor_code',oasis_private.visitor_code(n),'review_pending',pending_review);end if;
  update oasis_private.ops_participants set attended_at=now(),attendance_method='self QR',attendance_entry_source='Visitor QR' where id=part.id;
 else
  insert into oasis_private.ops_participants(programme_id,guest_submission_id,display_name,attended_at,attendance_method,attendance_entry_source,payment_status)
  values(pid,sid,full_name,now(),'self QR',case when pending_review then 'Visitor QR - identity review' else 'Visitor QR' end,case when prog.fee_copy='' then 'not required' else 'pending' end);
 end if;
 return jsonb_build_object('ok',true,'already',false,'message','Attendance recorded. Thank you!','visitor_code',oasis_private.visitor_code(n),'review_pending',pending_review);
end $function$;

CREATE OR REPLACE FUNCTION oasis_private.reconcile_guest_attendance(mid uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    (s.member_id is null or s.member_id=mid) and not (s.match_type='ambiguous' and s.duplicate_submission and s.status='new') and oasis_private.unique_attendance_member(s.data->>'full_name',s.data->>'phone',s.data->>'email')=mid
    or exists(select 1 from public.submissions f where f.attendance_identity_id=s.id and f.member_id=mid and f.status in ('reviewed','merged')))
  order by t.programme_id,t.id for update of t
 loop
  select count(*) into other_count from oasis_private.ops_participants t where t.programme_id=g.programme_id and t.attendance_superseded_by is null and (t.member_id=mid or (target_user is not null and t.user_id=target_user));
  if other_count>1 then continue;end if;
  select * into dest from oasis_private.ops_participants t where t.programme_id=g.programme_id and t.attendance_superseded_by is null and (t.member_id=mid or (target_user is not null and t.user_id=target_user)) for update;
  if not found then
   update oasis_private.ops_participants set member_id=mid,display_name=m.full_name where id=g.id;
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
end $function$;

CREATE OR REPLACE FUNCTION oasis_private.submit_registration(p_slug text, p_version integer, p_data jsonb, p_honeypot text DEFAULT ''::text, p_consent boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare receipt_id uuid; canonical uuid; n bigint; cat text; code text; parent public.submissions%rowtype;
begin
 if p_slug not in ('member-update','youth-update','first-timer') or p_slug is null then raise exception 'Invalid registration form';end if;
 if jsonb_typeof(p_data)='object' then
  perform pg_advisory_xact_lock(hashtextextended('attendance-guest:'||oasis_private.member_name_key(p_data->>'full_name')||'|'||public.normalize_phone(p_data->>'phone'),0));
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
  if canonical is null then
   canonical:=(oasis_private.attendance_identity_candidate(p_data->>'full_name',p_data->>'phone',p_data->>'email',receipt_id)->>'sid')::uuid;
  end if;
  perform pg_advisory_xact_lock(hashtextextended('oasis_member_number',0));n:=nextval('oasis_private.member_number_seq'::regclass);
  code:=oasis_private.display_member_number(n);
  update public.submissions set registration_number=n,attendance_identity_id=canonical where id=receipt_id;
 else raise exception 'Registration form configuration changed';end if;
 return jsonb_build_object('receipt',receipt_id,'code',code,'kind',cat);
end $function$;

