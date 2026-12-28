-- Improve recognisability while retaining at least three hidden username
-- characters for longer addresses, and masking uncommon/private domains.
-- Matching, attendance and account access rules are unchanged.
create or replace function oasis_private.attendance_mask_email(value text)
returns text language plpgsql immutable security invoker set search_path='' as $$
declare
 email text:=lower(trim(coalesce(value,'')));
 username text;
 domain text;
 shown integer;
 hint_domain text;
begin
 if email='' then return null;end if;
 if email!~'^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then return '•••@•••';end if;
 username:=split_part(email,'@',1);
 domain:=split_part(email,'@',2);
 shown:=greatest(0,least(3,(char_length(username)-3)/2));
 if domain in ('gmail.com','googlemail.com','yahoo.com','yahoo.co.uk','ymail.com','outlook.com','hotmail.com','live.com','icloud.com','me.com','msn.com','aol.com','proton.me','protonmail.com','gmx.com','mail.com') then
  hint_domain:=domain;
 else
  hint_domain:=left(domain,1)||'•••'||coalesce(substring(domain from '\.[a-z]{2,12}$'),'');
 end if;
 return left(username,shown)||repeat('•',greatest(3,char_length(username)-2*shown))||right(username,shown)||'@'||hint_domain;
end $$;
revoke all on function oasis_private.attendance_mask_email(text) from public,anon,authenticated;

create or replace function oasis_private.attendance_checkin_candidate(n text,ph text,em text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare
 nt text[]:=oasis_private.attendance_lookup_name_tokens(n);
 pk text:=public.normalize_phone(ph);
 ek text:=lower(trim(coalesce(em,'')));
 winner uuid; winner_member uuid; winner_guest uuid;
 phone_hit boolean; email_hit boolean; cnt integer; related integer;
 registered text; registered_email text;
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
 select m.id,m.full_name,lower(trim(coalesce(m.email,''))) into winner_member,registered,registered_email from public.members m where m.id=winner;
 if winner_member is null then
  select s.id,s.data->>'full_name',lower(trim(coalesce(s.data->>'email',''))) into winner_guest,registered,registered_email from public.submissions s where s.id=winner;
 end if;
 if coalesce(registered,'')='' then return '{"state":"review"}';end if;
 -- Re-evaluate contact equality over the canonical identity, including a
 -- previously linked alias. Phone hints require a matching submitted phone.
 -- Once a unique identity is matched, show only a partially masked canonical
 -- email hint; never disclose a complete local part; custom domains remain masked.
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
  'email_registered',coalesce(registered_email,'')<>'',
  'email_hint',oasis_private.attendance_mask_email(registered_email));
end $$;
revoke all on function oasis_private.attendance_checkin_candidate(text,text,text) from public,anon,authenticated;

