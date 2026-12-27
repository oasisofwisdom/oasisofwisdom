alter table public.admin_roles add column assigned_roles text[];
alter table public.admin_roles add constraint staff_assigned_roles_valid check (
 assigned_roles is null or (cardinality(assigned_roles) between 1 and 8 and array_position(assigned_roles,null) is null and assigned_roles <@ array['owner','editor','membership','prayer','events','bbc','forms','usher']::text[] and role=any(assigned_roles) and (not ('owner'=any(assigned_roles)) or assigned_roles=array['owner']::text[]))
);
CREATE OR REPLACE FUNCTION oasis_private.my_role()
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select a.role from public.admin_roles a join auth.users u on u.id=a.user_id
 where a.user_id=auth.uid() and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)
 and oasis_private.mfa_ok()
 and (not exists(select 1 from unnest(coalesce(a.assigned_roles,array[a.role])) r where oasis_private.staff_mfa_required(r))
    or (coalesce(auth.jwt()->>'aal'='aal2',false)
        and exists(select 1 from auth.mfa_factors f where f.user_id=a.user_id and f.status='verified')))
$function$
;
CREATE OR REPLACE FUNCTION oasis_private.staff_access(action text, p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor_id uuid:=auth.uid(); target_id uuid; requested text; requested_roles text[]; current_role text; current_roles text[]; is_protected boolean; primary_owner boolean; entry jsonb; address text;
begin
 if actor_id is null or oasis_private.my_role() is distinct from 'owner' or coalesce(auth.jwt()->>'aal','')<>'aal2' then
  raise exception 'Full-access administrator and authenticator verification required' using errcode='42501';
 end if;
 if p is null or jsonb_typeof(p)<>'object' or octet_length(p::text)>2000 then raise exception 'Invalid staff request';end if;
 select protected_owner into primary_owner from public.admin_roles where user_id=actor_id;
 if action='list' then
  return jsonb_build_object('primary_owner',primary_owner,'require_all_mfa',exists(select 1 from oasis_private.connect_settings where require_staff_mfa),'staff',coalesce((select jsonb_agg(jsonb_build_object('id',a.user_id,'email',u.email,'role',a.role,'roles',coalesce(a.assigned_roles,array[a.role]),'protected',a.protected_owner,'self',a.user_id=actor_id,'mfa',exists(select 1 from auth.mfa_factors f where f.user_id=a.user_id and f.status='verified')) order by a.protected_owner desc,u.email) from public.admin_roles a join auth.users u on u.id=a.user_id),'[]'::jsonb));
 elsif action='lookup' then
  address:=lower(trim(coalesce(p->>'email','')));
  if length(address)>320 or address !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then raise exception 'Enter the exact account email';end if;
  select jsonb_build_object('id',u.id,'email',u.email,'verified',u.email_confirmed_at is not null,'mfa',exists(select 1 from auth.mfa_factors f where f.user_id=u.id and f.status='verified'),'role',a.role,'roles',coalesce(a.assigned_roles,array[a.role]),'protected',coalesce(a.protected_owner,false),'self',u.id=actor_id) into entry
  from auth.users u left join public.admin_roles a on a.user_id=u.id
  where lower(u.email)=address and not coalesce(u.is_anonymous,false) and not exists(select 1 from auth.users x where lower(x.email)=address and x.id<>u.id);
  return coalesce(entry,'null'::jsonb);
 elsif action not in ('assign','assign_multiple','revoke') then raise exception 'Unknown staff action';end if;
 target_id:=(p->>'id')::uuid;
 if target_id is null or target_id=actor_id then raise exception 'You cannot change your own staff access';end if;
 -- Serialize role changes, then recheck the acting owner to prevent a concurrent revocation race.
 perform pg_advisory_xact_lock(hashtextextended('oasis_staff_access',0));
 if oasis_private.my_role() is distinct from 'owner' then raise exception 'Owner access revoked' using errcode='42501';end if;
 select protected_owner into primary_owner from public.admin_roles where user_id=actor_id and role='owner' for update;
 if not found then raise exception 'Owner access revoked' using errcode='42501';end if;
 select role,protected_owner,coalesce(assigned_roles,array[role]) into current_role,is_protected,current_roles from public.admin_roles where user_id=target_id;
 if coalesce(is_protected,false) then raise exception 'Primary owner access is protected';end if;
 if current_role='owner' and not primary_owner then raise exception 'Only the primary owner can change a full-access administrator';end if;
 if action='revoke' then
  if current_role is null then raise exception 'No staff access to remove';end if;
  delete from public.admin_roles where user_id=target_id;
  insert into oasis_private.ops_audit(actor,object_type,row_key,action) values(actor_id,'admin_roles',target_id::text,'REVOKE '||array_to_string(current_roles,','));
 else
  if action='assign_multiple' then
   if jsonb_typeof(p->'roles') is distinct from 'array' then raise exception 'Choose at least one role';end if;
   if jsonb_array_length(p->'roles') not between 1 and 8 then raise exception 'Choose between one and eight roles';end if;
   select array_agg(distinct v order by v) into requested_roles from jsonb_array_elements_text(p->'roles') as t(v);
  else requested_roles:=array[p->>'role'];end if;
  if exists(select 1 from unnest(requested_roles) r where r is null or r not in ('owner','editor','membership','prayer','events','bbc','forms','usher')) then raise exception 'Choose valid roles';end if;
  if 'owner'=any(requested_roles) and cardinality(requested_roles)>1 then raise exception 'Full access already includes all roles';end if;
  requested:=case when current_role=any(requested_roles) then current_role else requested_roles[1] end;
  if requested='owner' and not primary_owner then raise exception 'Only the primary owner can grant full access';end if;
  if not exists(select 1 from auth.users u where u.id=target_id and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)) then raise exception 'The account must verify its email first';end if;
  if exists(select 1 from unnest(requested_roles) r where oasis_private.staff_mfa_required(r)) and not exists(select 1 from auth.mfa_factors f where f.user_id=target_id and f.status='verified') then raise exception 'This role requires a verified authenticator. Set it up in My Oasis first';end if;
  if current_roles @> requested_roles and current_roles <@ requested_roles then return '{"ok":true,"unchanged":true}';end if;
  insert into public.admin_roles(user_id,role,assigned_roles) values(target_id,requested,requested_roles) on conflict(user_id) do update set role=excluded.role,assigned_roles=excluded.assigned_roles;
  insert into oasis_private.ops_audit(actor,object_type,row_key,action) values(actor_id,'admin_roles',target_id::text,coalesce('CHANGE '||array_to_string(current_roles,',')||' TO ','GRANT ')||array_to_string(requested_roles,','));
 end if;
 return '{"ok":true}';
end $function$
;
create or replace function oasis_private.staff_workspaces(p_role text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor_id uuid:=auth.uid(); active text; allowed text[];
begin
 if actor_id is null or oasis_private.my_role() is null then raise exception 'Authorised staff access required' using errcode='42501';end if;
 if p_role is not null then
  perform pg_advisory_xact_lock(hashtextextended('oasis_staff_access',0));
  if oasis_private.my_role() is null then raise exception 'Staff access revoked' using errcode='42501';end if;
  select role,coalesce(assigned_roles,array[role]) into active,allowed from public.admin_roles where user_id=actor_id for update;
  if not found or not (p_role=any(allowed)) then raise exception 'Workspace not assigned' using errcode='42501';end if;
  if active<>p_role then
   update public.admin_roles set role=p_role where user_id=actor_id;
   insert into oasis_private.ops_audit(actor,object_type,row_key,action) values(actor_id,'admin_roles',actor_id::text,'SWITCH '||active||' TO '||p_role);
   active:=p_role;
  end if;
 else
  select role,coalesce(assigned_roles,array[role]) into active,allowed from public.admin_roles where user_id=actor_id;
 end if;
 return jsonb_build_object('active_role',active,'roles',allowed);
end $$;
revoke all on function oasis_private.staff_workspaces(text) from public,anon;
grant execute on function oasis_private.staff_workspaces(text) to authenticated;
create or replace function public.oasis_staff_workspaces(p_role text default null)
returns jsonb language sql security invoker set search_path='' as $$ select oasis_private.staff_workspaces(p_role) $$;
revoke all on function public.oasis_staff_workspaces(text) from public,anon;
grant execute on function public.oasis_staff_workspaces(text) to authenticated;
notify pgrst,'reload schema';