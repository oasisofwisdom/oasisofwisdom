alter table oasis_private.portal_accounts add column if not exists bible_plan_opt_in boolean not null default false;
-- Preferences are personal display choices, never an authorisation grant.
create or replace function oasis_private.set_bible_plan_preference(enabled boolean) returns boolean
language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();
begin
 if enabled is null then raise exception 'Choose whether to show the Bible plan'; end if;
 if u is null or not oasis_private.mfa_ok() or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null) then
  raise exception 'Verified sign-in required' using errcode='42501';
 end if;
 update oasis_private.portal_accounts set bible_plan_opt_in=enabled where user_id=u;
 if not found then raise exception 'Request your account first'; end if;
 return enabled;
end;
$$;
revoke all on function oasis_private.set_bible_plan_preference(boolean) from public,anon,authenticated;
grant execute on function oasis_private.set_bible_plan_preference(boolean) to authenticated;
create or replace function public.oasis_bible_plan_preference(enabled boolean) returns boolean
language sql security invoker set search_path='' as $$select oasis_private.set_bible_plan_preference(enabled)$$;
revoke all on function public.oasis_bible_plan_preference(boolean) from public,anon,authenticated;
grant execute on function public.oasis_bible_plan_preference(boolean) to authenticated;
