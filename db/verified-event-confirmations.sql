-- Confirmation for public event reservations only when a matching, verified and consented account exists.
create or replace function oasis_private.confirm_public_event_registration()
returns trigger language plpgsql security definer set search_path='' as $$
declare uid uuid; evslug text; k text; enabled boolean;
begin
 if new.form_slug<>'event-registration' or new.category<>'event' or nullif(trim(new.data->>'email'),'') is null then return new;end if;
 select c.slug into evslug from public.content c where c.kind='event' and c.published and c.title=new.data->>'event' order by c.slug limit 1;
 if not found then return new;end if;
 select a.user_id into uid from oasis_private.portal_accounts a join auth.users u on u.id=a.user_id
 join public.members m on m.id=a.member_id
 where lower(trim(u.email))=lower(trim(new.data->>'email'))
 and oasis_private.manual_recipient_ok(a.user_id,a.member_id)
 and length(public.normalize_phone(new.data->>'phone'))>=7
 and public.normalize_phone(new.data->>'phone') in (m.normalized_phone,public.normalize_phone(a.call_phone))
 and oasis_private.member_name_key(new.data->>'full_name')=oasis_private.member_name_key(m.full_name)
 limit 1;
 if uid is null then return new;end if;
 k:='public-event-registration:'||uid::text||':'||evslug;
 select email_enabled into enabled from oasis_private.connect_settings;
 perform oasis_private.connect_notice(k,uid,null,'registration','Programme registration received','Thank you. The church has received your event registration form. Please check the Oasis website or contact the church for programme details.',coalesce(enabled,false));
 return new;
end $$;
revoke all on function oasis_private.confirm_public_event_registration() from public,anon,authenticated;
create trigger confirm_public_event_registration after insert on public.submissions for each row execute function oasis_private.confirm_public_event_registration();

