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
 -- A unique name/phone with no contradictory email may confirm self-reported
 -- attendance. This is not authentication or authorization to edit a profile.
 if mid is null and member_count=1 then
  select m.id into mid from public.members m where m.normalized_phone=pk and oasis_private.member_name_key(m.full_name)=nk
   and (ek='' or trim(coalesce(m.email,''))='' or lower(trim(m.email))=ek);
 end if;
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
