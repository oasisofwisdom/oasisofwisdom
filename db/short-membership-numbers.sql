-- Assign stable sequential numbers without changing the original UUID, contacts, permissions or attendance.
create sequence if not exists oasis_private.member_number_seq as bigint start with 1 increment by 1 no cycle;
revoke all on sequence oasis_private.member_number_seq from public,anon,authenticated;
-- A volatile default is materialised during the table rewrite; no per-member UPDATE triggers or timestamp changes.
alter table public.members add column membership_number bigint default nextval('oasis_private.member_number_seq'::regclass);
alter table public.members alter column membership_number drop default;
alter table public.members alter column membership_number set not null;
alter table public.members add constraint members_membership_number_positive check(membership_number>0);
create unique index members_membership_number_unique on public.members(membership_number);

-- All new records receive the next number. Restoring a backed-up member can retain its original number.
create or replace function oasis_private.assign_member_number() returns trigger language plpgsql security definer set search_path='' as $$
declare last_assigned bigint;
begin
 if tg_op='UPDATE' then
  if new.membership_number is distinct from old.membership_number then raise exception 'Membership numbers are permanent';end if;
  return new;
 end if;
 perform pg_advisory_xact_lock(hashtextextended('oasis_member_number',0));
 if new.membership_number is null then
  new.membership_number:=nextval('oasis_private.member_number_seq'::regclass);
 else
  -- Browser clients cannot assign numbers, except the existing verified recovery path.
  if auth.uid() is not null and not exists(select 1 from oasis_private.ops_recovery r where r.object_type='members' and r.row_key=new.id::text and r.restored_at is null and r.data->>'membership_number'=new.membership_number::text) then
   raise exception 'Membership numbers are assigned automatically';
  end if;
  select last_value into last_assigned from oasis_private.member_number_seq;
  if new.membership_number>last_assigned then perform setval('oasis_private.member_number_seq'::regclass,new.membership_number,true);end if;
 end if;
 return new;
end $$;
revoke all on function oasis_private.assign_member_number() from public,anon,authenticated;
create trigger assign_member_number before insert or update of membership_number on public.members for each row execute function oasis_private.assign_member_number();

create or replace function oasis_private.display_member_number(n bigint) returns text language sql immutable strict set search_path='' as $$select 'OWBC-'||lpad(n::text,greatest(2,length(n::text)),'0')$$;
create or replace function oasis_private.parse_member_number(s text) returns bigint language sql immutable strict set search_path='' as $$select case when upper(trim(s))~'^(OWBC-)?[0-9]{1,18}$' then nullif(regexp_replace(upper(trim(s)),'^OWBC-','')::bigint,0) else null end$$;
revoke all on function oasis_private.display_member_number(bigint),oasis_private.parse_member_number(text) from public,anon,authenticated;

-- Narrow compatibility adapter: the existing, tested attendance dispatcher is not modified.
-- Every original action (including all attendance writes and permission checks) still passes through it.
create or replace function oasis_private.short_attendance_dispatch(a text,p jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare requested bigint; legacy text; answer jsonb; item jsonb; translated jsonb; display_code text; u uuid:=auth.uid(); r text;
begin
 if u is null or not oasis_private.mfa_ok() or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null and not coalesce(is_anonymous,false)) then raise exception 'Sign in with your verified account' using errcode='42501';end if;
 if jsonb_typeof(p) is distinct from 'object' or octet_length(p::text)>10000 then raise exception 'Invalid attendance request';end if;
 -- Code translation is restricted to the same authorised staff as the existing dispatcher.
 if a in ('staff_search','staff_card','staff_checkin') then
  r:=oasis_private.my_role();
  if not coalesce(r in ('owner','events','usher'),false) then raise exception 'Attendance staff access required' using errcode='42501';end if;
  if a='staff_card' and r not in ('owner','events') then raise exception 'Only owner or programmes administrators can issue cards' using errcode='42501';end if;
  requested:=oasis_private.parse_member_number(case when a='staff_search' then p->>'query' else p->>'code' end);
  if requested is not null then
   select oasis_private.membership_code(n.id) into legacy from public.members n where n.membership_number=requested;
   if legacy is not null then
    p:=jsonb_set(p,array[case when a='staff_search' then 'query' else 'code' end],to_jsonb(legacy));
   elsif a<>'staff_search' then raise exception 'Membership number not recognised';
   elsif length(trim(p->>'query'))<7 or upper(trim(p->>'query')) like 'OWBC-%' then return '[]'::jsonb;
   end if;
  end if;
 end if;
 answer:=oasis_private.attendance_dispatch(a,p);
 -- Only translate cards the original dispatcher already authorised and returned.
 if a='staff_search' then
  translated:='[]'::jsonb;
  for item in select value from jsonb_array_elements(answer) loop
   select oasis_private.display_member_number(n.membership_number) into display_code from public.members n where oasis_private.membership_code(n.id)=item->>'code';
   translated:=translated||jsonb_build_array(case when display_code is null then item else jsonb_set(item,'{code}',to_jsonb(display_code)) end);
  end loop;
  return translated;
 elsif a='staff_card' then
  select oasis_private.display_member_number(n.membership_number) into display_code from public.members n where oasis_private.membership_code(n.id)=answer->>'code';
  if display_code is not null then answer:=jsonb_set(answer,'{code}',to_jsonb(display_code));end if;
 elsif a='portal_card' then
  if jsonb_typeof(answer->'card')='object' then
   select oasis_private.display_member_number(n.membership_number) into display_code from public.members n where oasis_private.membership_code(n.id)=answer#>>'{card,code}';
   if display_code is not null then answer:=jsonb_set(answer,'{card,code}',to_jsonb(display_code));end if;
  end if;
  translated:='[]'::jsonb;
  for item in select value from jsonb_array_elements(coalesce(answer->'dependants','[]'::jsonb)) loop
   select oasis_private.display_member_number(n.membership_number) into display_code from public.members n where oasis_private.membership_code(n.id)=item->>'code';
   translated:=translated||jsonb_build_array(case when display_code is null then item else jsonb_set(item,'{code}',to_jsonb(display_code)) end);
  end loop;
  answer:=jsonb_set(answer,'{dependants}',translated);
 end if;
 return answer;
end $$;
revoke all on function oasis_private.short_attendance_dispatch(text,jsonb) from public,anon,authenticated;
grant execute on function oasis_private.short_attendance_dispatch(text,jsonb) to authenticated;
create or replace function public.oasis_attendance(action text,payload jsonb default '{}'::jsonb)
returns jsonb language sql security invoker set search_path='' as $$select oasis_private.short_attendance_dispatch(action,payload)$$;
revoke all on function public.oasis_attendance(text,jsonb) from public,anon,authenticated;
grant execute on function public.oasis_attendance(text,jsonb) to authenticated;

-- Abort atomically if the numbering format, uniqueness or access controls are not correct.
do $$ begin
 if oasis_private.display_member_number(1)<>'OWBC-01' or oasis_private.display_member_number(100)<>'OWBC-100' or oasis_private.parse_member_number('01')<>1 or oasis_private.parse_member_number('OWBC-120')<>120 or oasis_private.parse_member_number('not-a-number') is not null then raise exception 'Membership format self-test failed';end if;
 if (select count(*) from public.members)<>(select count(distinct membership_number) from public.members) then raise exception 'Membership number uniqueness self-test failed';end if;
 if has_function_privilege('anon','public.oasis_attendance(text,jsonb)','EXECUTE') then raise exception 'Attendance permission self-test failed';end if;
end $$;
