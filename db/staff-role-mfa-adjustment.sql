-- Pastoral/prayer care uses optional MFA; website editors require MFA.
-- Existing role assignments, RLS and enrolled-factor requirements are unchanged.
create or replace function oasis_private.staff_mfa_required(staff_role text) returns boolean
language sql stable security definer set search_path='' as $$
 select coalesce(staff_role in ('owner','membership','editor'),true)
 or exists(select 1 from oasis_private.connect_settings where require_staff_mfa)
$$;
revoke all on function oasis_private.staff_mfa_required(text) from public,anon,authenticated;
