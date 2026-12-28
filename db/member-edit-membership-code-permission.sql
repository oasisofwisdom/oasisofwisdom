-- Member INSERT/UPDATE as the authenticated API role must maintain the
-- members_attendance_code_idx expression index. This helper is immutable
-- and computes a code solely from its UUID argument; it reads no tables.
-- Leave the member table's RLS policies and staff/MFA checks unchanged.
grant execute on function oasis_private.membership_code(uuid) to authenticated;
revoke execute on function oasis_private.membership_code(uuid) from public, anon;
