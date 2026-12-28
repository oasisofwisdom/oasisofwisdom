-- Contact-based identity confirmation recognises shortened/reordered names.
-- Exact name + compatible phone remains preferred; a shorter name is only
-- eligible when both recorded phone and email match and a name token overlaps.
-- Contact conflicts go to review instead of issuing an unnecessary new ID.
create or replace function oasis_private.attendance_identity_candidate(n text,ph text,em text,exclude_id uuid default null) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare nk text:=oasis_private.member_name_key(n); pk text:=public.normalize_phone(ph); ek text:=lower(trim(coalesce(em,''))); sid uuid; mid uuid; cnt int; related int; member_count int; member_related int; linked_member uuid;
begin
 if length(nk)<2 or length(pk)<7 then return '{"state":"none"}'; end if;
 with records as (
  select s.id,oasis_private.member_name_key(s.data->>'full_name') as name_key,
   public.normalize_phone(s.data->>'phone') as phone_key,lower(trim(coalesce(s.data->>'email',''))) as email_key,
   (s.match_type='ambiguous' and s.duplicate_submission and s.status='new') as disputed
  from public.submissions s
  where s.category='visitor' and s.form_slug in ('first-timer','attendance-visitor')
   and s.attendance_identity_id is null and s.id is distinct from exclude_id and s.status<>'archived'
 ), contacts as (
  select * from records where phone_key=pk or (ek<>'' and email_key=ek)
 ), ranked as (
  select id,email_key,case when name_key=nk and phone_key=pk and (ek='' or email_key='' or email_key=ek) then 2
    when phone_key=pk and ek<>'' and email_key=ek and string_to_array(name_key,' ') && string_to_array(nk,' ') then 1 else 0 end as rank
  from contacts where not coalesce(disputed,false)
 ), preferred_name as (
  select * from ranked where rank>0 and rank=(select max(rank) from ranked)
 ), preferred as (
  select * from preferred_name where ek='' or email_key=ek or not exists(select 1 from preferred_name where email_key=ek)
 )
 select (select count(*) from contacts),count(*),case when count(*)=1 then (array_agg(id))[1] end
 into related,cnt,sid from preferred;

 with records as (
  select m.id,oasis_private.member_name_key(m.full_name) as name_key,lower(trim(coalesce(m.email,''))) as email_key,
   (m.normalized_phone=pk or public.normalize_phone(m.details->>'whatsapp_phone')=pk) as phone_match
  from public.members m
 ), contacts as (
  select * from records where phone_match or (ek<>'' and email_key=ek)
 ), ranked as (
  select id,email_key,case when name_key=nk and phone_match and (ek='' or email_key='' or email_key=ek) then 2
    when phone_match and ek<>'' and email_key=ek and string_to_array(name_key,' ') && string_to_array(nk,' ') then 1 else 0 end as rank
  from contacts
 ), preferred_name as (
  select * from ranked where rank>0 and rank=(select max(rank) from ranked)
 ), preferred as (
  select * from preferred_name where ek='' or email_key=ek or not exists(select 1 from preferred_name where email_key=ek)
 )
 select (select count(*) from contacts),count(*),case when count(*)=1 then (array_agg(id))[1] end
 into member_related,member_count,mid from preferred;

 if sid is not null then linked_member:=oasis_private.attendance_verified_member(sid);end if;
 if cnt>1 or member_count>1 or (linked_member is not null and mid is not null and linked_member<>mid) then
  return '{"state":"review"}';
 end if;
 mid:=coalesce(linked_member,mid);
 if sid is not null or mid is not null then
  return jsonb_build_object('state','match','sid',sid,'mid',mid);
 end if;
 if related>0 or member_related>0 then return '{"state":"review"}';end if;
 return '{"state":"none"}';
end $$;
revoke all on function oasis_private.attendance_identity_candidate(text,text,text,uuid) from public,anon,authenticated;
