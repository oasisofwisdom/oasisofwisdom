-- Keep the public RPC compatible while placing elevated logic in the non-exposed schema.
alter function public.oasis_mfa_recovery_context() set schema oasis_private;
revoke all on function oasis_private.oasis_mfa_recovery_context() from public, anon, authenticated;
grant execute on function oasis_private.oasis_mfa_recovery_context() to authenticated;
create function public.oasis_mfa_recovery_context()
returns jsonb language sql stable security invoker set search_path='' as $$
  select oasis_private.oasis_mfa_recovery_context()
$$;
revoke all on function public.oasis_mfa_recovery_context() from public, anon, authenticated;
grant execute on function public.oasis_mfa_recovery_context() to authenticated;
notify pgrst,'reload schema';
