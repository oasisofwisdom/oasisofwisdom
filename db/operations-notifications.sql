-- Lightweight review counts for the authenticated admin dashboard. No private records are returned.
begin;
create or replace function oasis_private.pending_reviews()
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or coalesce(oasis_private.my_role(),'') not in ('owner','membership')
    or not exists(select 1 from auth.users where id=auth.uid() and email_confirmed_at is not null) then
  raise exception 'Authorised membership staff only' using errcode='42501';
 end if;
 return jsonb_build_object(
  'accounts',(select count(*) from oasis_private.portal_accounts where state='pending'),
  'profile_changes',(select count(*) from oasis_private.ops_profile_changes where state='pending')
 );
end;
$$;
revoke all on function oasis_private.pending_reviews() from public,anon,authenticated;
grant execute on function oasis_private.pending_reviews() to authenticated;
create or replace function public.oasis_pending_reviews()
returns jsonb language sql stable security invoker set search_path='' as $$
 select oasis_private.pending_reviews()
$$;
revoke all on function public.oasis_pending_reviews() from public,anon,authenticated;
grant execute on function public.oasis_pending_reviews() to authenticated;
commit;
