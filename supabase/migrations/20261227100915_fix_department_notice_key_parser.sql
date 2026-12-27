create or replace function oasis_private.unit_notice_recipient_ok(uid uuid,k text)
returns boolean language plpgsql stable security definer set search_path='' as $$
declare item uuid; dep text;
begin
 if uid is null or split_part(k,':',3) is distinct from uid::text or split_part(k,':',2) !~ '^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$' then return false;end if;
 item:=split_part(k,':',2)::uuid;
 if split_part(k,':',1)='unit-meeting' then select unit_slug into dep from oasis_private.connect_unit_events where id=item;
 elsif split_part(k,':',1)='unit' then select unit_slug into dep from oasis_private.connect_unit_announcements where id=item;
 else return false;end if;
 if dep is null or not exists(select 1 from public.content where kind='ministry' and slug=dep and published) then return false;end if;
 return exists(select 1 from oasis_private.portal_accounts a join auth.users au on au.id=a.user_id where a.user_id=uid and a.state='approved' and a.member_id is not null and au.email_confirmed_at is not null and not coalesce(au.is_anonymous,false) and
 (exists(select 1 from oasis_private.ops_units z where z.member_id=a.member_id and z.unit_slug=dep and z.status='active')
 or exists(select 1 from oasis_private.ops_unit_leaders l where l.user_id=uid and l.unit_slug=dep)));
end $$;
revoke all on function oasis_private.unit_notice_recipient_ok(uuid,text) from public,anon,authenticated;
