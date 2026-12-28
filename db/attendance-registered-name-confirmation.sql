-- Attendance-only identity resolution. Registration and account-claim rules remain unchanged.
-- A name alone is never enough to return a record. A partial name + uniquely
-- matched phone is sufficient for attendance (not authentication). Conflicting
-- contacts or ambiguous identities are always sent for staff review.
create or replace function oasis_private.attendance_lookup_name_tokens(n text) returns text[]
language sql immutable set search_path='' as $$
 select coalesce(array_agg(distinct token order by token),'{}'::text[])
 from unnest(string_to_array(oasis_private.member_name_key(n),' ')) as t(token)
 where token<>'' and token not in ('mr','mrs','miss','ms','dr','rev','revd','prof','pastor','pst','bishop','apostle','deacon','deaconess','dcn','dcns','elder','chief','hon','engr','bro','brother','sis','sister','evang','evangelist')
$$;
revoke all on function oasis_private.attendance_lookup_name_tokens(text) from public,anon,authenticated;

create or replace function oasis_private.attendance_checkin_candidate(n text,ph text,em text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare
 nt text[]:=oasis_private.attendance_lookup_name_tokens(n);
 pk text:=public.normalize_phone(ph);
 ek text:=lower(trim(coalesce(em,'')));
 winner uuid; winner_member uuid; winner_guest uuid;
 phone_hit boolean; email_hit boolean; cnt integer; related integer;
 registered text;
begin
 if cardinality(nt)=0 or length(pk)<7 then return '{"state":"none"}';end if;
 with records as (
  select m.id as entity,m.id as mid,null::uuid as sid,
   oasis_private.attendance_lookup_name_tokens(m.full_name) as tokens,
   pk=any(array[coalesce(m.normalized_phone,''),public.normalize_phone(m.phone),
    public.normalize_phone(m.details->>'whatsapp_phone'),public.normalize_phone(m.details->>'alternate_phone')]) as phone_match,
   lower(trim(coalesce(m.email,''))) as email_key
  from public.members m
  union all
  select coalesce(l.mid,s.id),l.mid,s.id,
   oasis_private.attendance_lookup_name_tokens(s.data->>'full_name'),
   pk=any(array[public.normalize_phone(s.data->>'phone'),public.normalize_phone(s.data->>'whatsapp_phone'),
    public.normalize_phone(s.data->>'alternate_phone')]),
   lower(trim(coalesce(s.data->>'email','')))
  from public.submissions s cross join lateral (select oasis_private.attendance_verified_member(s.id) as mid) l
  where s.category='visitor' and s.form_slug in ('first-timer','attendance-visitor')
   and s.attendance_identity_id is null and s.status<>'archived'
   and not coalesce(s.match_type='ambiguous' and s.duplicate_submission and s.status='new',false)
 ), entities as (
  select entity,bool_or(phone_match) as pm,bool_or(ek<>'' and email_key=ek) as em,
   bool_or(email_key<>'') as has_email,bool_or(tokens=nt and cardinality(nt)>1) as exact_name
  from records group by entity
 ), totals as (
  select count(*) filter(where entities.pm) as phones,count(*) filter(where entities.em) as emails,
   count(*) filter(where entities.pm or entities.em or entities.exact_name) as related
  from entities
 ), scores as (
  select r.entity,r.mid,r.sid,e.pm,e.em,
   case
    -- Both contacts must resolve to this same identity if known. Multiple
    -- contacts may legitimately be shared, so use name evidence to distinguish.
    when (t.phones>0 and not e.pm) or (t.emails>0 and not e.em) then 0
    when e.pm and e.em and r.tokens=nt then 60
    when e.pm and e.em and cardinality(r.tokens)>0 and (nt<@r.tokens or r.tokens<@nt) then 55
    when e.pm and e.em and nt&&r.tokens then 50
    when e.pm and (ek='' or not e.has_email or e.em) and r.tokens=nt then 40
    when e.pm and (ek='' or not e.has_email or e.em)
     and cardinality(r.tokens)>0 and (nt<@r.tokens or r.tokens<@nt)
     and (cardinality(nt)>1 or length(nt[1])>=3)
     and (t.phones=1 or (select count(*) from unnest(nt) x where x=any(r.tokens))>=2) then 30
    -- Exact full name and uniquely matching registered email can still identify
    -- a person whose entered phone is new, but only if that phone is unclaimed.
    when e.em and t.emails=1 and t.phones=0 and r.tokens=nt and cardinality(nt)>1 then 20
    else 0 end as score
  from records r join entities e using(entity) cross join totals t
 ), best as (
  select entity,max(score) as score from scores where score>0 group by entity
 ), preferred as (
  select entity from best where score=(select max(score) from best)
 )
 select (select count(*) from preferred),(select (array_agg(entity))[1] from preferred),(select totals.related from totals)
 into cnt,winner,related;
 if cnt<>1 then
  if cnt>1 or related>0 then return '{"state":"review"}';end if;
  return '{"state":"none"}';
 end if;
 -- For linked identities always use the current member record, not an old
 -- visitor alias. The public response never contains internal IDs or role data.
 select m.id,m.full_name into winner_member,registered from public.members m where m.id=winner;
 if winner_member is null then
  select s.id,s.data->>'full_name' into winner_guest,registered from public.submissions s where s.id=winner;
 end if;
 if coalesce(registered,'')='' then return '{"state":"review"}';end if;
 -- Re-evaluate contact equality over the canonical identity, including a
 -- previously linked alias. Only reveal masked hints matching supplied data.
 select coalesce(bool_or(pm),false),coalesce(bool_or(ematch),false) into phone_hit,email_hit
 from (
  select pk=any(array[coalesce(m.normalized_phone,''),public.normalize_phone(m.phone),public.normalize_phone(m.details->>'whatsapp_phone'),public.normalize_phone(m.details->>'alternate_phone')]) pm,
   ek<>'' and lower(trim(coalesce(m.email,'')))=ek ematch
  from public.members m where m.id=winner
  union all
  select pk=any(array[public.normalize_phone(s.data->>'phone'),public.normalize_phone(s.data->>'whatsapp_phone'),public.normalize_phone(s.data->>'alternate_phone')]),
   ek<>'' and lower(trim(coalesce(s.data->>'email','')))=ek
  from public.submissions s where s.category='visitor' and s.form_slug in ('first-timer','attendance-visitor') and s.attendance_identity_id is null
   and s.status<>'archived' and not coalesce(s.match_type='ambiguous' and s.duplicate_submission and s.status='new',false)
   and (s.id=winner or oasis_private.attendance_verified_member(s.id)=winner)
 ) matched;
 return jsonb_build_object('state','match','sid',winner_guest,'mid',winner_member,
  'registered_name',registered,
  'phone_hint',case when phone_hit then left(pk,3)||'••••'||right(pk,3) end,
  'email_hint',case when email_hit then left(ek,1)||'•••@'||split_part(ek,'@',2) end);
end $$;
revoke all on function oasis_private.attendance_checkin_candidate(text,text,text) from public,anon,authenticated;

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
  candidate:=oasis_private.attendance_checkin_candidate(full_name,phone,email);
  choice:=coalesce(p->>'identity_response','');
  match_key:=md5(pid::text||'|'||candidate::text||'|'||oasis_private.member_name_key(full_name)||'|'||public.normalize_phone(phone)||'|'||email);
  if candidate->>'state'='match' then
   if choice='review' and p->>'match_key'=match_key then pending_review:=true;
   elsif choice='yes' and p->>'match_key'=match_key then
    sid:=(candidate->>'sid')::uuid;mid:=(candidate->>'mid')::uuid;
   elsif p->>'confirmation_version' in ('1','2') then
    return jsonb_build_object('ok',false,'identity_confirmation','match','match_key',match_key)||
     case when p->>'confirmation_version'='2' then jsonb_build_object('registered_name',candidate->>'registered_name','phone_hint',candidate->>'phone_hint','email_hint',candidate->>'email_hint') else '{}'::jsonb end;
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

revoke all on function oasis_private.record_guest_attendance(uuid,jsonb,boolean) from public,anon,authenticated;
