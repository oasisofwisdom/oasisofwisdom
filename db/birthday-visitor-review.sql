-- Birthday intake and private match review for visitor cards. Keep all existing member data and raw source dates.
begin;

create function oasis_private.valid_birthday(v text) returns boolean language sql immutable set search_path='' as $$
 select case when v ~ '^(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])$'
 then substring(v from 4 for 2)::int <= (array[31,29,31,30,31,30,31,31,30,31,30,31])[substring(v from 1 for 2)::int] else false end
$$;
revoke all on function oasis_private.valid_birthday(text) from public,anon,authenticated;

create or replace function public.validate_form() returns trigger language plpgsql set search_path='' as $$
declare field jsonb; seen text[]:='{}';
begin
 for field in select value from jsonb_array_elements(new.fields) loop
  if coalesce(field->>'key','') !~ '^[a-z][a-z0-9_]{0,49}$' or field->>'key'=any(seen)
     or coalesce(length(field->>'label'),0) not between 1 and 140
     or coalesce(field->>'type','') not in ('text','tel','email','textarea','select','date','number','checkbox','birthday') then raise exception 'Invalid or duplicate form field'; end if;
  if field->>'type'='select' then
   if jsonb_typeof(field->'options') is distinct from 'array' then raise exception 'Select fields need an options array'; end if;
   if jsonb_array_length(field->'options') not between 1 and 60 then raise exception 'Select fields need options'; end if;
  end if;
  seen:=array_append(seen,field->>'key');
 end loop;
 if tg_op='UPDATE' then
  if new.slug<>old.slug or new.category<>old.category then raise exception 'Form slug and category cannot be changed'; end if;
  if new.fields is distinct from old.fields or new.title<>old.title or new.description<>old.description then new.version:=old.version+1; else new.version:=old.version; end if;
 end if;
 new.updated_at:=now(); return new;
end $$;


create or replace function oasis_private.submit_form(p_slug text,p_version int,p_data jsonb,p_honeypot text default '',p_consent boolean default false) returns uuid language plpgsql security definer set search_path='' as $$
declare f public.forms%rowtype; field jsonb; k text; v text; r uuid; allowed text[]:='{}'; submit_phone text;
begin
 if p_consent is distinct from true then raise exception 'Consent is required'; end if;
 if coalesce(p_honeypot,'')<>'' then raise exception 'Submission rejected'; end if;
 select * into f from public.forms where slug=p_slug and active=true;
 if not found then raise exception 'This form is closed or unavailable'; end if;
 if p_version is distinct from f.version then raise exception 'This form changed. Refresh and try again.'; end if;
 if jsonb_typeof(p_data) is distinct from 'object' or octet_length(p_data::text)>25000 then raise exception 'Invalid or oversized response'; end if;
 for field in select value from jsonb_array_elements(f.fields) loop
  k:=field->>'key';allowed:=array_append(allowed,k);v:=trim(coalesce(p_data->>k,''));
  if coalesce((field->>'required')::boolean,false) and (v='' or (field->>'type'='checkbox' and v<>'true')) then raise exception 'Required field missing: %',field->>'label'; end if;
  if v<>'' then
   if jsonb_typeof(p_data->k) not in ('string','number','boolean') then raise exception 'Invalid answer'; end if;
   if length(v)>(case when field->>'type'='textarea' then 6000 else 500 end) then raise exception 'Answer too long'; end if;
   if field->>'type'='select' and not exists(select 1 from jsonb_array_elements_text(field->'options') o where o=v) then raise exception 'Invalid selection'; end if;
   if field->>'type'='email' and v !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then raise exception 'Invalid email address'; end if;
   if field->>'type'='tel' and v !~ '^[+0-9 ()-]{7,25}$' then raise exception 'Invalid phone number'; end if;
   if (field->>'type'='birthday' or k='birthday_month_day') and not oasis_private.valid_birthday(v) then raise exception 'Choose a valid birthday day and month; no year is needed.'; end if;
   if field->>'type'='date' then perform v::date; end if;
   if field->>'type'='number' then perform v::numeric; end if;
   if field->>'type'='checkbox' and v not in ('true','false') then raise exception 'Invalid checkbox'; end if;
  end if;
 end loop;
 if exists(select 1 from jsonb_object_keys(p_data) as a(key_name) where not (a.key_name=any(allowed))) then raise exception 'Unexpected field'; end if;
 -- Privacy-preserving duplicate throttle by same exact payload or phone within the same form.
 submit_phone:=regexp_replace(coalesce(p_data->>'phone',''),'[^0-9]','','g');
 if exists(select 1 from public.submissions s where s.form_slug=p_slug and s.created_at>now()-interval '20 seconds'
   and (s.data=p_data or (length(submit_phone)>6 and regexp_replace(coalesce(s.data->>'phone',''),'[^0-9]','','g')=submit_phone))) then raise exception 'Please wait before sending another response'; end if;
 insert into public.submissions(form_slug,form_title,category,version,schema_snapshot,data) values(f.slug,f.title,f.category,f.version,f.fields,p_data) returning id into r;
 return r;
end $$;


-- Add the existing canonical field key to the three appropriate forms; preserve any other edited questions.
update public.forms f set fields=(
 select jsonb_agg(field order by ord,position) from (
 select field,ord,0 position from jsonb_array_elements(f.fields) with ordinality a(field,ord)
 union all
 select '{"key":"birthday_month_day","label":"Date of birth (day and month only)","type":"birthday","required":false}'::jsonb,
 coalesce((select ord from jsonb_array_elements(f.fields) with ordinality a(field,ord) where field->>'key'='full_name'),0),1
 ) q
) where slug in ('first-timer','member-update','youth-update')
and not exists(select 1 from jsonb_array_elements(f.fields) z where z->>'key'='birthday_month_day');
-- Apply the same day/month validation to direct member-register edits, without rewriting legacy values.
create function oasis_private.validate_member_birthday() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if tg_op='UPDATE' and new.details->'birthday_month_day' is not distinct from old.details->'birthday_month_day' then return new; end if;
 if coalesce(trim(new.details->>'birthday_month_day'),'')<>'' and not oasis_private.valid_birthday(new.details->>'birthday_month_day') then
  raise exception 'Birthday must contain a valid month and day only (MM-DD).';
 end if;
 return new;
end $$;
revoke all on function oasis_private.validate_member_birthday() from public,anon,authenticated;
create trigger validate_member_birthday before insert or update on public.members for each row execute function oasis_private.validate_member_birthday();


create or replace function oasis_private.classify_member_submission() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.category in ('membership','visitor') then
  new.match_type:=oasis_private.member_match_type(new.data);
  new.duplicate_submission:=new.match_type<>'new';
 end if;
 return new;
end $$;


-- Classify earlier visitor submissions as well; never alter their content or review state.
update public.submissions set match_type=oasis_private.member_match_type(data)
where category='visitor' and status<>'merged' and member_id is null;
update public.submissions set duplicate_submission=true where category='visitor' and match_type in ('contact_name','possible','ambiguous');


create or replace function oasis_private.membership_review_candidates(p_submission uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare s public.submissions%rowtype;
begin
 if auth.uid() is null or not oasis_private.can_manage('membership') then raise exception 'Not authorised'; end if;
 select * into s from public.submissions where id=p_submission and category in ('membership','visitor');
 if not found then raise exception 'Membership response unavailable'; end if;
 return coalesce((select jsonb_agg(to_jsonb(c) order by c.contact_match desc,c.name_match desc) from oasis_private.member_candidates(s.data) c),'[]');
end $$;


create or replace function oasis_private.review_member_submission(p_submission uuid,p_member uuid,p_fields text[],p_expected_updated_at timestamptz,p_allow_same_name boolean default false)
returns uuid language plpgsql security definer set search_path='' as $$
declare s public.submissions%rowtype; m public.members%rowtype; nid uuid; clean jsonb; existing_data jsonb; updates jsonb; result_data jsonb; actual_fields text[]; existing_match boolean; repeat_match boolean;
begin
 if auth.uid() is null or not oasis_private.can_manage('membership') then raise exception 'Not authorised'; end if;
 select * into s from public.submissions where id=p_submission and category in ('membership','visitor') for update;
 if not found or s.status not in ('new','reviewed') or s.member_id is not null then raise exception 'Response is not pending; refresh the dashboard.'; end if;
 if s.category='visitor' then
  if p_member is null then raise exception 'A visitor response may only update an existing member. It cannot create a new member.'; end if;
  if exists(select 1 from unnest(p_fields) f where not f=any(array['full_name','phone','whatsapp_phone','alternate_phone','email','birthday_month_day','preferred_title','other_title','gender','marital_status','work_study_status','area','interested_unit'])) then raise exception 'Visitor-only answers stay in the original visitor response.'; end if;
 end if;
 if p_fields is null or cardinality(p_fields)>35 then raise exception 'Invalid field selection'; end if;
 if exists(select 1 from unnest(p_fields) f where not oasis_private.member_has_value(s.data->f)) then raise exception 'Only non-blank submitted values may be selected'; end if;
 select coalesce(jsonb_object_agg(k,v),'{}') into clean from jsonb_each(s.data) x(k,v) where oasis_private.member_has_value(v) and k=any(p_fields);
 -- Serialize review and normal member writes to prevent two pending forms creating the same profile.
 lock table public.members in share row exclusive mode;
 repeat_match:=s.duplicate_submission or exists(select 1 from oasis_private.member_candidates(s.data));
 perform set_config('oasis.review_submission',s.id::text,true);
 if p_member is null then
  if not oasis_private.member_has_value(clean->'full_name') then raise exception 'Select the submitted full name to create a member'; end if;
  if not (oasis_private.member_has_value(clean->'phone') or oasis_private.member_has_value(clean->'email') or oasis_private.member_has_value(clean->'whatsapp_phone')) then raise exception 'A call number, WhatsApp number or email must be selected to create a member'; end if;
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
  if (updates ? 'phone' or updates ? 'email' or updates ? 'alternate_phone' or updates ? 'whatsapp_phone') and exists(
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


commit;
