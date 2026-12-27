-- Add optional structured fields to the current public intake forms; existing submissions remain unchanged.
update public.forms f set fields=f.fields||(
 select jsonb_agg(z.value order by z.ordinality)
 from jsonb_array_elements('[{"key":"wedding_date","label":"Wedding date","type":"date","required":false},{"key":"employer_business","label":"Company or personal business","type":"text","required":false},{"key":"occupation","label":"Job title / occupation","type":"text","required":false},{"key":"school","label":"School / institution","type":"text","required":false},{"key":"course","label":"Course / programme","type":"text","required":false},{"key":"level","label":"Level / year","type":"text","required":false},{"key":"student_status","label":"Student status","type":"select","required":false,"options":["Not a student","Currently studying","Final year","Graduated","Awaiting admission","Other"]}]'::jsonb) with ordinality z(value,ordinality)
 where not exists(select 1 from jsonb_array_elements(f.fields) old where old->>'key'=z.value->>'key')
),version=f.version+1,updated_at=now()
where f.slug in ('first-timer','member-update','youth-update') and not exists(select 1 from jsonb_array_elements(f.fields) o where o->>'key'='wedding_date');

create or replace function oasis_private.profile_context()
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare u uuid:=auth.uid(); m public.members%rowtype;
begin
 if u is null or not oasis_private.mfa_ok() or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null and not coalesce(is_anonymous,false)) then raise exception 'Verified sign-in required' using errcode='42501';end if;
 select n.* into m from oasis_private.portal_accounts a join public.members n on n.id=a.member_id where a.user_id=u and a.state='approved';
 if m.id is null then return jsonb_build_object('has_family',false,'extras','{}'::jsonb);end if;
 return jsonb_build_object('has_family',coalesce(m.details#>>'{family_link,id}','')<>'','extras',jsonb_build_object('wedding_date',m.details->>'wedding_date','employer_business',m.details->>'employer_business','expected_graduation',m.details->>'expected_graduation','graduation_date',m.details->>'graduation_date'));
end $$;
create or replace function oasis_private.request_profile_extended(p_data jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); m public.members%rowtype; std jsonb; ext jsonb:='{}'; k text; v text; mid uuid;
begin
 if u is null or not oasis_private.mfa_ok() or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null and not coalesce(is_anonymous,false)) then raise exception 'Verified sign-in required' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended(u::text,723));
 select n.* into m from oasis_private.portal_accounts a join public.members n on n.id=a.member_id where a.user_id=u and a.state='approved' for update of a;
 if m.id is null then raise exception 'Verified member link required' using errcode='42501';end if;
 if jsonb_typeof(p_data) is distinct from 'object' or p_data='{}'::jsonb or octet_length(p_data::text)>10000 then raise exception 'Enter valid profile changes';end if;
 if exists(select 1 from oasis_private.ops_profile_changes where user_id=u and state='pending') then raise exception 'A profile update is already awaiting review';end if;
 for k in select jsonb_object_keys(p_data) loop
  if k in ('wedding_date','employer_business','expected_graduation','graduation_date') then
   if jsonb_typeof(p_data->k) is distinct from 'string' then raise exception 'Invalid update field';end if;
   v:=trim(p_data->>k);
   if length(v) not between 1 and 200 then raise exception 'Invalid update field';end if;
   if k in ('wedding_date','expected_graduation','graduation_date') then
    if v !~ '^\d{4}-\d{2}-\d{2}$' then raise exception 'Choose a valid date';end if;
    if k in ('wedding_date','graduation_date') and v::date>(now() at time zone 'Africa/Lagos')::date then raise exception 'Choose a date that has already occurred';end if;
    perform v::date;
   end if;
   if k='wedding_date' and coalesce(p_data->>'marital_status',m.details->>'marital_status') is distinct from 'Married' then raise exception 'Choose Married before entering a wedding date';end if;
   ext:=ext||jsonb_build_object(k,v);
  end if;
 end loop;
 std:=p_data-'wedding_date'-'employer_business'-'expected_graduation'-'graduation_date';
 if std<>'{}'::jsonb then
  perform oasis_private.ops_dispatch('request_profile_change',jsonb_build_object('data',std));
  update oasis_private.ops_profile_changes set data=data||ext where user_id=u and member_id=m.id and state='pending';
 else
  insert into oasis_private.ops_profile_changes(user_id,member_id,data) values(u,m.id,ext);
 end if;
 return '{"ok":true}'::jsonb;
end $$;

create or replace function oasis_private.member_units_editor(p_member uuid,p_selected text[] default null,p_expected text[] default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare current_units text[]; options jsonb;
begin
 if auth.uid() is null or oasis_private.my_role() is distinct from 'owner' then raise exception 'Full-access administrator required' using errcode='42501';end if;
 if p_member is not null and not exists(select 1 from public.members where id=p_member) then raise exception 'Member not found';end if;
 if p_member is not null then perform pg_advisory_xact_lock(hashtextextended(p_member::text,827));end if;
 select coalesce(array_agg(v.unit_slug order by v.unit_slug),'{}'::text[]) into current_units from oasis_private.ops_units v join public.content c on c.kind='ministry' and c.slug=v.unit_slug and c.published where v.member_id=p_member and v.status='active';
 if p_selected is not null then
  if p_member is null or p_expected is null or cardinality(p_selected)>100 or exists(select 1 from unnest(p_selected) x where x is null or not exists(select 1 from public.content c where c.kind='ministry' and c.published and c.slug=x)) then raise exception 'Choose published departments';end if;
  if current_units is distinct from (select coalesce(array_agg(distinct x order by x),'{}'::text[]) from unnest(p_expected) x) then raise exception 'Department memberships changed; reopen the editor';end if;
  -- Preserve active leaders and their roles; the existing explicit leader-revocation control remains separate.
  if exists(select 1 from oasis_private.ops_unit_leaders l join oasis_private.portal_accounts a on a.user_id=l.user_id where a.member_id=p_member and l.unit_slug=any(current_units) and not l.unit_slug=any(p_selected)) then raise exception 'Revoke department leadership access before removing this membership';end if;
  update oasis_private.ops_units set status='inactive' where member_id=p_member and unit_slug=any(current_units) and not unit_slug=any(p_selected);
  insert into oasis_private.ops_units(unit_slug,member_id,role_label,status) select distinct x,p_member,'Member','active' from unnest(p_selected) x on conflict(unit_slug,member_id) do update set status='active';
  current_units:=p_selected;
 end if;
 select coalesce(jsonb_agg(jsonb_build_object('slug',slug,'title',title) order by title),'[]'::jsonb) into options from public.content where kind='ministry' and published;
 return jsonb_build_object('options',options,'active',current_units);
end $$;
create or replace function public.oasis_profile_context() returns jsonb language sql stable set search_path='' as $$select oasis_private.profile_context()$$;
create or replace function public.oasis_request_profile_extended(p_data jsonb) returns jsonb language sql set search_path='' as $$select oasis_private.request_profile_extended(p_data)$$;
create or replace function public.oasis_member_units_editor(p_member uuid,p_selected text[] default null,p_expected text[] default null) returns jsonb language sql set search_path='' as $$select oasis_private.member_units_editor(p_member,p_selected,p_expected)$$;
revoke all on function oasis_private.profile_context(),oasis_private.request_profile_extended(jsonb),oasis_private.member_units_editor(uuid,text[],text[]),public.oasis_profile_context(),public.oasis_request_profile_extended(jsonb),public.oasis_member_units_editor(uuid,text[],text[]) from public,anon,authenticated;
grant execute on function oasis_private.profile_context(),oasis_private.request_profile_extended(jsonb),oasis_private.member_units_editor(uuid,text[],text[]),public.oasis_profile_context(),public.oasis_request_profile_extended(jsonb),public.oasis_member_units_editor(uuid,text[],text[]) to authenticated;