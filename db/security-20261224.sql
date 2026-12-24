-- Oasis security hardening: preserve staff roles and existing data.
-- Staff identity, in addition to role assignment and existing MFA checks,
-- must be verified and not anonymous. Existing confirmed staff retain access.
create or replace function oasis_private.my_role() returns text
language sql stable security definer set search_path='' as $$
 select a.role from public.admin_roles a
 join auth.users u on u.id=a.user_id
 where a.user_id=auth.uid()
 and u.email_confirmed_at is not null
 and not coalesce(u.is_anonymous,false)
 and oasis_private.mfa_ok()
 and (not exists(select 1 from oasis_private.connect_settings where require_staff_mfa)
      or coalesce(auth.jwt()->>'aal'='aal2',false))
$$;
-- Explicit no-direct-access policies for private tables already protected
-- by RLS and revoked table grants. No new client privileges are introduced.
do $$
declare t text;
begin
 foreach t in array array['backup_copies','backup_settings','connect_sermon_seen','connect_sermon_state'] loop
  if not exists(select 1 from pg_policies where schemaname='oasis_private' and tablename=t and policyname='No direct client access') then
   execute format('create policy "No direct client access" on oasis_private.%I for all to anon,authenticated using (false) with check (false)',t);
  end if;
 end loop;
end $$;
