-- Separate expression of interest from official programme registrations and attendance.
create table if not exists oasis_private.native_event_interest(
 user_id uuid not null references auth.users(id) on delete cascade,
 event_slug text not null check(length(event_slug) between 1 and 180),
 created_at timestamptz not null default now(),
 primary key(user_id,event_slug)
);
alter table oasis_private.native_event_interest enable row level security;
revoke all on oasis_private.native_event_interest from public,anon,authenticated;
create index if not exists native_event_interest_event on oasis_private.native_event_interest(event_slug);
create or replace function oasis_private.native_event_interest_portal(a text,p jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); slug_value text:=p->>'slug';
begin
 if u is null or not oasis_private.mfa_ok() or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null and not coalesce(is_anonymous,false)) or not exists(select 1 from oasis_private.portal_accounts where user_id=u and state<>'declined') then raise exception 'Verified portal account required' using errcode='42501';end if;
 if a='list' then return coalesce((select jsonb_object_agg(event_slug,true) from oasis_private.native_event_interest where user_id=u),'{}');end if;
 if a='set' then
  if coalesce((p->>'interested')::boolean,false) then
   if not exists(select 1 from public.content where kind='event' and slug=slug_value and published and coalesce(payload->>'end',payload->>'start')>=to_char(now() at time zone 'Africa/Lagos','YYYY-MM-DD')) then raise exception 'This event is no longer available';end if;
   insert into oasis_private.native_event_interest(user_id,event_slug) values(u,slug_value) on conflict do nothing;
  else delete from oasis_private.native_event_interest where user_id=u and event_slug=slug_value;end if;
  return '{"ok":true}';
 end if;
 if a='admin_summary' and coalesce(oasis_private.my_role(),'')='owner' then
  return coalesce((select jsonb_agg(to_jsonb(v)) from (select event_slug,count(*) as interested from oasis_private.native_event_interest group by event_slug order by event_slug) v),'[]');
 end if;
 raise exception 'Unsupported action';
end $$;
revoke all on function oasis_private.native_event_interest_portal(text,jsonb) from public,anon;
grant execute on function oasis_private.native_event_interest_portal(text,jsonb) to authenticated;
create or replace function public.oasis_event_interest(action text,payload jsonb default '{}'::jsonb)
returns jsonb language sql set search_path='' as $$select oasis_private.native_event_interest_portal(action,payload)$$;
revoke all on function public.oasis_event_interest(text,jsonb) from public,anon;
grant execute on function public.oasis_event_interest(text,jsonb) to authenticated;
