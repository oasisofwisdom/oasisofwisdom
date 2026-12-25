begin;
-- Preserve the existing owner as a protected primary administrator.
alter table public.admin_roles add column protected_owner boolean not null default false;
update public.admin_roles set protected_owner=true where role='owner';
alter table public.admin_roles drop constraint admin_roles_role_check;
alter table public.admin_roles add constraint admin_roles_role_check check(role in ('owner','editor','membership','prayer','events','bbc','forms'));
alter table public.admin_roles add constraint admin_roles_protected_owner_check check(not protected_owner or role='owner');
-- Keep the existing owner's access unchanged; every newly assigned staff account must use MFA.
create or replace function oasis_private.my_role() returns text language sql stable security definer set search_path='' as $$
 select a.role from public.admin_roles a join auth.users u on u.id=a.user_id
 where a.user_id=auth.uid() and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)
 and oasis_private.mfa_ok()
 and (a.protected_owner or coalesce(auth.jwt()->>'aal'='aal2',false))
 and (not exists(select 1 from oasis_private.connect_settings where require_staff_mfa) or coalesce(auth.jwt()->>'aal'='aal2',false))
$$;
-- Read-only ordinary form responses. Do not widen membership, prayer or event write permissions.
create policy "Forms reviewer ordinary responses" on public.submissions for select to authenticated using(
 (select oasis_private.my_role())='forms' and category in ('membership','visitor','event','feedback'));
create policy "Forms reviewer ordinary definitions" on public.forms for select to authenticated using(
 (select oasis_private.my_role())='forms' and category in ('membership','visitor','event','feedback'));
create or replace function oasis_private.staff_access(action text,p jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor_id uuid:=auth.uid(); target_id uuid; requested text; current_role text; is_protected boolean; primary_owner boolean; entry jsonb; address text;
begin
 if actor_id is null or oasis_private.my_role() is distinct from 'owner' or coalesce(auth.jwt()->>'aal','')<>'aal2' then
  raise exception 'Full-access administrator and authenticator verification required' using errcode='42501';
 end if;
 if p is null or jsonb_typeof(p)<>'object' or octet_length(p::text)>2000 then raise exception 'Invalid staff request';end if;
 select protected_owner into primary_owner from public.admin_roles where user_id=actor_id;
 if action='list' then
  return jsonb_build_object('primary_owner',primary_owner,'staff',coalesce((select jsonb_agg(jsonb_build_object('id',a.user_id,'email',u.email,'role',a.role,'protected',a.protected_owner,'self',a.user_id=actor_id,'mfa',exists(select 1 from auth.mfa_factors f where f.user_id=a.user_id and f.status='verified')) order by a.protected_owner desc,u.email) from public.admin_roles a join auth.users u on u.id=a.user_id),'[]'::jsonb));
 elsif action='lookup' then
  address:=lower(trim(coalesce(p->>'email','')));
  if length(address)>320 or address !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then raise exception 'Enter the exact account email';end if;
  select jsonb_build_object('id',u.id,'email',u.email,'verified',u.email_confirmed_at is not null,'mfa',exists(select 1 from auth.mfa_factors f where f.user_id=u.id and f.status='verified'),'role',a.role,'protected',coalesce(a.protected_owner,false),'self',u.id=actor_id) into entry
  from auth.users u left join public.admin_roles a on a.user_id=u.id
  where lower(u.email)=address and not coalesce(u.is_anonymous,false) and not exists(select 1 from auth.users x where lower(x.email)=address and x.id<>u.id);
  return coalesce(entry,'null'::jsonb);
 elsif action not in ('assign','revoke') then raise exception 'Unknown staff action';end if;
 target_id:=(p->>'id')::uuid;
 if target_id is null or target_id=actor_id then raise exception 'You cannot change your own staff access';end if;
 -- Serialize role changes, then recheck the acting owner to prevent a concurrent revocation race.
 perform pg_advisory_xact_lock(hashtextextended('oasis_staff_access',0));
 if oasis_private.my_role() is distinct from 'owner' then raise exception 'Owner access revoked' using errcode='42501';end if;
 select protected_owner into primary_owner from public.admin_roles where user_id=actor_id and role='owner' for update;
 if not found then raise exception 'Owner access revoked' using errcode='42501';end if;
 select role,protected_owner into current_role,is_protected from public.admin_roles where user_id=target_id;
 if coalesce(is_protected,false) then raise exception 'Primary owner access is protected';end if;
 if current_role='owner' and not primary_owner then raise exception 'Only the primary owner can change a full-access administrator';end if;
 if action='revoke' then
  if current_role is null then raise exception 'No staff access to remove';end if;
  delete from public.admin_roles where user_id=target_id;
  insert into oasis_private.ops_audit(actor,object_type,row_key,action) values(actor_id,'admin_roles',target_id::text,'REVOKE '||current_role);
 else
  requested:=p->>'role';
  if requested is null or requested not in ('owner','editor','membership','prayer','events','bbc','forms') then raise exception 'Choose a valid role';end if;
  if requested='owner' and not primary_owner then raise exception 'Only the primary owner can grant full access';end if;
  if not exists(select 1 from auth.users u where u.id=target_id and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)) then raise exception 'The account must verify its email first';end if;
  if not exists(select 1 from auth.mfa_factors f where f.user_id=target_id and f.status='verified') then raise exception 'The account must set up and verify an authenticator in My Oasis first';end if;
  if current_role is not distinct from requested then return '{"ok":true,"unchanged":true}';end if;
  insert into public.admin_roles(user_id,role) values(target_id,requested) on conflict(user_id) do update set role=excluded.role;
  insert into oasis_private.ops_audit(actor,object_type,row_key,action) values(actor_id,'admin_roles',target_id::text,coalesce('CHANGE '||current_role||' TO ','GRANT ')||requested);
 end if;
 return '{"ok":true}';
end $$;
revoke all on function oasis_private.staff_access(text,jsonb) from public,anon,authenticated;
grant execute on function oasis_private.staff_access(text,jsonb) to authenticated;
create or replace function public.oasis_staff_access(action text,payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select oasis_private.staff_access(action,payload)$$;
revoke all on function public.oasis_staff_access(text,jsonb) from public,anon,authenticated;
grant execute on function public.oasis_staff_access(text,jsonb) to authenticated;
commit;
