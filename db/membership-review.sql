-- Private membership review workflow. Existing profiles and original submissions are preserved.
begin;
alter table public.submissions add column if not exists match_type text check(match_type in ('new','contact_name','possible','ambiguous','repeat'));
alter table public.submissions add column if not exists duplicate_submission boolean not null default false;
alter table public.submissions add column if not exists reviewed_at timestamptz;
alter table public.submissions add column if not exists approved_fields text[];

create function oasis_private.member_name_key(v text) returns text language sql immutable set search_path='' as $$
 select coalesce(string_agg(t,' ' order by t collate "C"),'') from regexp_split_to_table(lower(trim(regexp_replace(coalesce(v,''),'[[:punct:][:space:]]+',' ','g'))),' +') t where t<>''
$$;
create function oasis_private.member_has_value(v jsonb) returns boolean language sql immutable set search_path='' as $$
 select coalesce(jsonb_typeof(v) in ('string','number','boolean') and trim(v#>>'{}')<>'',false)
$$;
create function oasis_private.member_same_value(k text,a jsonb,b jsonb) returns boolean language sql immutable set search_path='' as $$
 select case when not oasis_private.member_has_value(a) or not oasis_private.member_has_value(b) then false
 when k in ('phone','alternate_phone') then public.normalize_phone(a#>>'{}')=public.normalize_phone(b#>>'{}')
 else lower(trim(a#>>'{}'))=lower(trim(b#>>'{}')) end
$$;
create function oasis_private.member_candidates(p_data jsonb)
returns table(member_id uuid,contact_match boolean,name_match boolean)
language sql stable set search_path='' as $$
 with i as (
   select public.normalize_phone(p_data->>'phone') p,
     lower(trim(coalesce(p_data->>'email',''))) e,
     oasis_private.member_name_key(p_data->>'full_name') n,
     public.normalize_phone(p_data->>'alternate_phone') ap
 ), candidates as (
  select m.id,
    ((length(i.p)>=7 and i.p in (m.normalized_phone,public.normalize_phone(m.details->>'alternate_phone')))
      or (length(i.ap)>=7 and i.ap in (m.normalized_phone,public.normalize_phone(m.details->>'alternate_phone')))
      or (i.e<>'' and i.e=lower(trim(m.email)))) c,
    (i.n<>'' and i.n=oasis_private.member_name_key(m.full_name)) n
  from public.members m cross join i
 ) select id,c,n from candidates where c or n
$$;
create function oasis_private.member_match_type(p_data jsonb) returns text language sql stable set search_path='' as $$
 select case when count(*)=0 then 'new' when count(*)>1 then 'ambiguous' when bool_or(contact_match and name_match) then 'contact_name' else 'possible' end from oasis_private.member_candidates(p_data)
$$;
create function oasis_private.classify_member_submission() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.category='membership' then
  new.match_type:=oasis_private.member_match_type(new.data);
  new.duplicate_submission:=new.match_type<>'new';
 end if;
 return new;
end $$;
create trigger classify_membership_response before insert on public.submissions for each row execute function oasis_private.classify_member_submission();
-- Previously submitted, unprocessed records are classified without altering the original response.
update public.submissions set match_type=oasis_private.member_match_type(data)
 where category='membership' and match_type is null and status<>'merged';
update public.submissions set duplicate_submission=true where category='membership' and match_type in ('contact_name','possible','ambiguous');
create index if not exists member_submission_review_idx on public.submissions(category,status,created_at desc);
create index if not exists member_submission_link_idx on public.submissions(member_id) where member_id is not null;

-- Only the authorised membership team can see the immutable change history.
create table public.member_change_history(
 id bigint generated always as identity primary key,
 member_id uuid not null references public.members(id) on delete cascade,
 submission_id uuid references public.submissions(id) on delete set null,
 actor_id uuid,
 action text not null check(action in ('created','updated')),
 changes jsonb not null check(jsonb_typeof(changes)='object'),
 created_at timestamptz not null default now()
);
alter table public.member_change_history enable row level security;
revoke all on public.member_change_history from public,anon,authenticated;
grant select on public.member_change_history to authenticated;
create policy "Membership team history read" on public.member_change_history for select to authenticated using((select oasis_private.can_manage('membership')));
create index on public.member_change_history(member_id,created_at desc);
create index on public.member_change_history(submission_id) where submission_id is not null;

create function oasis_private.member_profile(m public.members) returns jsonb language sql immutable set search_path='' as $$
 select m.details || jsonb_build_object('full_name',m.full_name,'phone',m.phone,'email',m.email)
$$;
create function oasis_private.record_member_change() returns trigger language plpgsql security definer set search_path='' as $$
declare before_data jsonb:='{}'; after_data jsonb; delta jsonb; source_id uuid;
begin
 if tg_op='UPDATE' then before_data:=oasis_private.member_profile(old); end if;
 after_data:=oasis_private.member_profile(new);
 select coalesce(jsonb_object_agg(coalesce(a.key,b.key),jsonb_build_object('before',a.value,'after',b.value)),'{}')
 into delta from jsonb_each(before_data) a full join jsonb_each(after_data) b on a.key=b.key
 where a.value is distinct from b.value;
 if delta<>'{}' then
  source_id:=nullif(current_setting('oasis.review_submission',true),'')::uuid;
  insert into public.member_change_history(member_id,submission_id,actor_id,action,changes)
  values(new.id,source_id,auth.uid(),case when tg_op='INSERT' then 'created' else 'updated' end,delta);
 end if;
 return new;
end $$;
create trigger member_record_history after insert or update on public.members for each row execute function oasis_private.record_member_change();

-- A live, server-side candidate lookup; public submitters cannot learn whether a member exists.
create function oasis_private.membership_review_candidates(p_submission uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare s public.submissions%rowtype;
begin
 if auth.uid() is null or not oasis_private.can_manage('membership') then raise exception 'Not authorised'; end if;
 select * into s from public.submissions where id=p_submission and category='membership';
 if not found then raise exception 'Membership response unavailable'; end if;
 return coalesce((select jsonb_agg(to_jsonb(c) order by c.contact_match desc,c.name_match desc) from oasis_private.member_candidates(s.data) c),'[]');
end $$;
create function public.membership_review_candidates(p_submission uuid) returns jsonb language sql stable security invoker set search_path='' as $$
 select oasis_private.membership_review_candidates(p_submission)
$$;

-- Never allow the old unselective merge endpoint to silently overwrite a profile.
create or replace function oasis_private.merge_member(p_submission uuid,p_member uuid default null) returns uuid language plpgsql security definer set search_path='' as $$
begin
 raise exception 'Please refresh the admin dashboard to use selective membership review.';
end $$;

create function oasis_private.review_member_submission(p_submission uuid,p_member uuid,p_fields text[],p_expected_updated_at timestamptz,p_allow_same_name boolean default false)
returns uuid language plpgsql security definer set search_path='' as $$
declare s public.submissions%rowtype; m public.members%rowtype; nid uuid; clean jsonb; existing_data jsonb; updates jsonb; result_data jsonb; actual_fields text[]; existing_match boolean; repeat_match boolean;
begin
 if auth.uid() is null or not oasis_private.can_manage('membership') then raise exception 'Not authorised'; end if;
 select * into s from public.submissions where id=p_submission and category='membership' for update;
 if not found or s.status not in ('new','reviewed') or s.member_id is not null then raise exception 'Response is not pending; refresh the dashboard.'; end if;
 if p_fields is null or cardinality(p_fields)>35 then raise exception 'Invalid field selection'; end if;
 if exists(select 1 from unnest(p_fields) f where not oasis_private.member_has_value(s.data->f)) then raise exception 'Only non-blank submitted values may be selected'; end if;
 select coalesce(jsonb_object_agg(k,v),'{}') into clean from jsonb_each(s.data) x(k,v) where oasis_private.member_has_value(v) and k=any(p_fields);
 -- Serialize review and normal member writes to prevent two pending forms creating the same profile.
 lock table public.members in share row exclusive mode;
 repeat_match:=s.duplicate_submission or exists(select 1 from oasis_private.member_candidates(s.data));
 perform set_config('oasis.review_submission',s.id::text,true);
 if p_member is null then
  if not oasis_private.member_has_value(clean->'full_name') then raise exception 'Select the submitted full name to create a member'; end if;
  if not (oasis_private.member_has_value(clean->'phone') or oasis_private.member_has_value(clean->'email')) then raise exception 'A phone or email must be selected to create a member'; end if;
  if exists(select 1 from oasis_private.member_candidates(s.data) where contact_match) then raise exception 'A contact already matches a member. Review the existing record instead.'; end if;
  if exists(select 1 from oasis_private.member_candidates(s.data) where name_match) and p_allow_same_name is distinct from true then raise exception 'A similar name exists; verify this is a different person first.'; end if;
  if exists(select 1 from oasis_private.member_candidates(clean) where contact_match) then raise exception 'Selected contact already belongs to another record'; end if;
  insert into public.members(full_name,phone,email,details) values(trim(clean->>'full_name'),trim(coalesce(clean->>'phone','')),trim(coalesce(clean->>'email','')),clean-'full_name'-'phone'-'email') returning id into nid;
  select coalesce(array_agg(k order by k),'{}') into actual_fields from jsonb_object_keys(clean) k;
 else
  select * into m from public.members where id=p_member for update;
  if not found then raise exception 'Member no longer exists'; end if;
  if p_expected_updated_at is distinct from m.updated_at then raise exception 'Member record changed. Refresh and review the updated values before approving.'; end if;
  existing_data:=oasis_private.member_profile(m);
  select coalesce(jsonb_object_agg(k,v),'{}') into updates from jsonb_each(clean) x(k,v)
   where not oasis_private.member_same_value(k,existing_data->k,v);
  result_data:=existing_data||updates;
  -- Reject an actual reassignment of a contact that is already in another person's record.
  if (updates ? 'phone' or updates ? 'email' or updates ? 'alternate_phone') and exists(
   select 1 from oasis_private.member_candidates(updates) c where c.contact_match and c.member_id<>p_member
  ) then raise exception 'A selected contact belongs to another member. Resolve that conflict first.'; end if;
  if updates<>'{}' then
   update public.members set full_name=trim(result_data->>'full_name'),phone=trim(coalesce(result_data->>'phone','')),
     email=trim(coalesce(result_data->>'email','')),details=result_data-'full_name'-'phone'-'email' where id=p_member;
  end if;
  nid:=p_member;
  select coalesce(array_agg(k order by k),'{}') into actual_fields from jsonb_object_keys(updates) k;
 end if;
 perform set_config('oasis.review_submission','',true);
 update public.submissions set status='merged',member_id=nid,duplicate_submission=repeat_match or p_member is not null,
   match_type=case when p_member is not null then 'repeat' else 'new' end,reviewed_at=now(),approved_fields=actual_fields where id=s.id;
 return nid;
end $$;
create function public.review_member_submission(p_submission uuid,p_member uuid,p_fields text[],p_expected_updated_at timestamptz,p_allow_same_name boolean default false)
returns uuid language sql security invoker set search_path='' as $$
 select oasis_private.review_member_submission(p_submission,p_member,p_fields,p_expected_updated_at,p_allow_same_name)
$$;
-- Harden private helpers and expose only role-checked review functions.
revoke all on function oasis_private.member_name_key(text),oasis_private.member_has_value(jsonb),oasis_private.member_same_value(text,jsonb,jsonb),oasis_private.member_candidates(jsonb),oasis_private.member_match_type(jsonb),oasis_private.classify_member_submission(),oasis_private.member_profile(public.members),oasis_private.record_member_change() from public,anon,authenticated;
revoke all on function public.membership_review_candidates(uuid),oasis_private.membership_review_candidates(uuid),public.review_member_submission(uuid,uuid,text[],timestamptz,boolean),oasis_private.review_member_submission(uuid,uuid,text[],timestamptz,boolean) from public,anon,authenticated;
grant execute on function public.membership_review_candidates(uuid),oasis_private.membership_review_candidates(uuid),public.review_member_submission(uuid,uuid,text[],timestamptz,boolean),oasis_private.review_member_submission(uuid,uuid,text[],timestamptz,boolean) to authenticated;
commit;
