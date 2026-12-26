-- Require email for registration and membership forms, preserving confidential exceptions and all prior submissions.
update public.forms f set version=f.version+1, fields=(select jsonb_agg(case when x->>'key'='email' then x||jsonb_build_object('required',f.slug not in ('counselling','feedback','prayer-request')) else x end order by ord) from jsonb_array_elements(f.fields) with ordinality t(x,ord) where x->>'key'<>'no_email_available')
where exists(select 1 from jsonb_array_elements(f.fields) x where x->>'key'='no_email_available');
CREATE OR REPLACE FUNCTION oasis_private.submit_form(p_slug text, p_version integer, p_data jsonb, p_honeypot text DEFAULT ''::text, p_consent boolean DEFAULT false)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
   if field->>'type'='multiselect' and (jsonb_typeof(p_data->k)<>'string' or exists(select 1 from unnest(string_to_array(v,'; ')) x where not exists(select 1 from jsonb_array_elements_text(field->'options') o where o=x)) or cardinality(string_to_array(v,'; '))<>(select count(distinct x) from unnest(string_to_array(v,'; ')) x)) then raise exception 'Invalid department selection';end if;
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
end $function$
;
-- Existing member details and audit/backup paths retain verified family/guardian metadata.
create or replace function oasis_private.validate_young_guardian()
returns trigger language plpgsql set search_path='' as $$
declare gid uuid; g public.members%rowtype; item jsonb; seen uuid[]:='{}'; fl jsonb; guarded boolean;
begin
 if tg_op='INSERT' then guarded:=new.details ?| array['family_link','guardian_links','guardian_member_id','guardian_name','guardian_phone','guardian_relationship','guardian_email','guardian_external_relationship','guardian_verified_at','member_group'];
 else guarded:=(new.details->'family_link' is distinct from old.details->'family_link' or new.details->'guardian_links' is distinct from old.details->'guardian_links' or new.details->'guardian_member_id' is distinct from old.details->'guardian_member_id' or new.details->'guardian_name' is distinct from old.details->'guardian_name' or new.details->'guardian_phone' is distinct from old.details->'guardian_phone' or new.details->'guardian_relationship' is distinct from old.details->'guardian_relationship' or new.details->'guardian_email' is distinct from old.details->'guardian_email' or new.details->'guardian_external_relationship' is distinct from old.details->'guardian_external_relationship' or new.details->'guardian_verified_at' is distinct from old.details->'guardian_verified_at' or new.details->'member_group' is distinct from old.details->'member_group');end if;
 if guarded and auth.uid() is not null and oasis_private.my_role() is distinct from 'owner' then raise exception 'Only full-access administrators can change family and guardian links' using errcode='42501';end if;
 fl:=new.details->'family_link';
 if fl is not null then
  if jsonb_typeof(fl)<>'object' or coalesce(fl->>'id','') !~ '^[0-9a-fA-F-]{36}$' or length(trim(coalesce(fl->>'name',''))) not between 1 and 120 or coalesce(fl->>'relationship','') not in ('Reference person','Spouse','Child','Parent','Sibling','Guardian','Other relative') then raise exception 'Invalid family link';end if;
  perform (fl->>'id')::uuid;
 end if;
 if tg_op='UPDATE' and new.details->>'member_group' in ('Child','Teenager') and coalesce(old.details->>'member_group','') not in ('Child','Teenager') and exists(select 1 from public.members n where n.id<>new.id and (n.details->>'guardian_member_id'=new.id::text or n.details->'guardian_links' @> jsonb_build_array(jsonb_build_object('member_id',new.id::text)))) then raise exception 'Remove existing guardian links before classifying this member as a child or teenager';end if;
 if new.details->>'member_group' not in ('Child','Teenager') or new.details->>'member_group' is null then return new;end if;
 if new.details ? 'guardian_links' then
  if jsonb_typeof(new.details->'guardian_links')<>'array' or jsonb_array_length(new.details->'guardian_links')>4 then raise exception 'Choose up to four verified guardians';end if;
  for item in select value from jsonb_array_elements(new.details->'guardian_links') loop
   if jsonb_typeof(item)<>'object' or length(trim(coalesce(item->>'relationship',''))) not between 1 and 80 then raise exception 'Record each guardian relationship';end if;
   gid:=(item->>'member_id')::uuid;
   if gid is null or gid=new.id or gid=any(seen) then raise exception 'Guardian links must identify different adult members';end if;
   select * into g from public.members where id=gid;
   if not found or g.details->>'member_group' in ('Child','Teenager') then raise exception 'Choose a verified adult guardian record';end if;
   seen:=array_append(seen,gid);
  end loop;
 elsif nullif(new.details->>'guardian_member_id','') is not null then
  gid:=(new.details->>'guardian_member_id')::uuid;
  if gid=new.id then raise exception 'A member cannot be their own guardian';end if;
  select * into g from public.members where id=gid;
  if not found or g.details->>'member_group' in ('Child','Teenager') or length(trim(coalesce(new.details->>'guardian_relationship','')))=0 then raise exception 'Choose a verified adult guardian and relationship';end if;
  seen:=array_append(seen,gid);
 end if;
 if cardinality(seen)=0 and new.details->>'member_group'='Child' and (length(trim(coalesce(new.details->>'guardian_name','')))=0 or coalesce(new.details->>'guardian_phone','') !~ '^[+0-9 ()-]{7,25}$' or length(trim(coalesce(new.details->>'guardian_relationship','')))=0) then raise exception 'A child requires a verified guardian or guardian contact';end if;
 if cardinality(seen)=0 and (coalesce(new.details->>'guardian_name','')<>'' or coalesce(new.details->>'guardian_phone','')<>'') and (length(trim(coalesce(new.details->>'guardian_name','')))=0 or coalesce(new.details->>'guardian_phone','') !~ '^[+0-9 ()-]{7,25}$') then raise exception 'Enter the guardian name and valid phone together';end if;
 return new;
end $$;
-- All family edits are atomic, version checked, and use existing member permission/audit/backup paths.
create or replace function oasis_private.save_family_links(p_family_id uuid,p_name text,p_changes jsonb)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare fid uuid:=coalesce(p_family_id,gen_random_uuid()); x jsonb; mid uuid; person public.members%rowtype; rel text; ids uuid[]:='{}'; active_n int:=0; ref_n int:=0; existing_n int;
begin
 if auth.uid() is null or oasis_private.my_role() is distinct from 'owner' then raise exception 'Full-access membership administration required' using errcode='42501';end if;
 if jsonb_typeof(p_changes) is distinct from 'array' or jsonb_array_length(p_changes) not between 1 and 100 or length(trim(coalesce(p_name,''))) not between 1 and 120 then raise exception 'Enter a family name and 1–100 member changes';end if;
 perform pg_advisory_xact_lock(hashtextextended(fid::text,0));
 for x in select value from jsonb_array_elements(p_changes) order by value->>'id' loop
  mid:=(x->>'id')::uuid;rel:=coalesce(x->>'relationship','');
  if mid is null or mid=any(ids) or rel not in ('','Reference person','Spouse','Child','Parent','Sibling','Guardian','Other relative') then raise exception 'Invalid or repeated family member';end if;
  ids:=array_append(ids,mid);
  select * into person from public.members where id=mid for update;
  if not found or person.updated_at is distinct from (x->>'updated_at')::timestamptz then raise exception 'A member record changed; refresh and review again';end if;
  if person.details ? 'family_link' and person.details#>>'{family_link,id}' is distinct from fid::text then raise exception 'A selected member already belongs to another family; remove their existing link first';end if;
  if rel='' and person.details#>>'{family_link,id}' is distinct from fid::text then raise exception 'Cannot remove an unrelated member';end if;
  if rel<>'' then active_n:=active_n+1;end if;
  if rel='Reference person' then ref_n:=ref_n+1;end if;
 end loop;
 if exists(select 1 from public.members where details#>>'{family_link,id}'=fid::text and id<>all(ids)) then raise exception 'Family membership changed; refresh and review again';end if;
 select count(*) into existing_n from public.members where details#>>'{family_link,id}'=fid::text;
 if p_family_id is not null and existing_n=0 then raise exception 'Family no longer exists';end if;
 if (active_n>0 and ref_n<>1) or (p_family_id is null and active_n<2) then raise exception 'Select exactly one reference person and at least two people for a new family';end if;
 for x in select value from jsonb_array_elements(p_changes) loop
  mid:=(x->>'id')::uuid;rel:=coalesce(x->>'relationship','');
  update public.members set details=case when rel='' then details-'family_link' else jsonb_set(details,'{family_link}',jsonb_build_object('id',fid,'name',trim(p_name),'relationship',rel,'verified_at',now()),true) end where id=mid;
 end loop;
 return jsonb_build_object('family_id',fid,'members',active_n);
end $$;
revoke all on function oasis_private.save_family_links(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function oasis_private.save_family_links(uuid,text,jsonb) to authenticated;
create or replace function public.save_family_links(p_family_id uuid,p_name text,p_changes jsonb)
returns jsonb language sql security invoker set search_path='' as $$ select oasis_private.save_family_links(p_family_id,p_name,p_changes) $$;
revoke all on function public.save_family_links(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.save_family_links(uuid,text,jsonb) to authenticated;


-- Attach an existing approved and verified account without changing its approval, consent, staff or unit roles.
create or replace function oasis_private.link_verified_family_account(p_user_id uuid,p_member_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare a oasis_private.portal_accounts%rowtype;
begin
 if auth.uid() is null or oasis_private.my_role() is distinct from 'owner' then raise exception 'Full-access membership administration required' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_member_id::text,1));
 perform 1 from public.members where id=p_member_id for update;
 if not found then raise exception 'Member record not found';end if;
 select * into a from oasis_private.portal_accounts where user_id=p_user_id for update;
 if not found or a.state<>'approved' or a.member_id is not null or not exists(select 1 from auth.users u where u.id=p_user_id and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)) then raise exception 'Select an approved, verified and unlinked account';end if;
 if exists(select 1 from oasis_private.portal_accounts where member_id=p_member_id) then raise exception 'Member already has a linked account';end if;
 update oasis_private.portal_accounts set member_id=p_member_id where user_id=p_user_id;
 update oasis_private.ops_participants t set member_id=p_member_id where t.user_id=p_user_id and t.member_id is null and not exists(select 1 from oasis_private.ops_participants z where z.programme_id=t.programme_id and z.member_id=p_member_id);
 return jsonb_build_object('ok',true);
end $$;
revoke all on function oasis_private.link_verified_family_account(uuid,uuid) from public,anon,authenticated;
grant execute on function oasis_private.link_verified_family_account(uuid,uuid) to authenticated;
create or replace function public.link_verified_family_account(p_user_id uuid,p_member_id uuid)
returns jsonb language sql security invoker set search_path='' as $$ select oasis_private.link_verified_family_account(p_user_id,p_member_id) $$;
revoke all on function public.link_verified_family_account(uuid,uuid) from public,anon,authenticated;
grant execute on function public.link_verified_family_account(uuid,uuid) to authenticated;
