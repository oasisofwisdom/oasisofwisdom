create or replace function oasis_private.member_activity() returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare u uuid:=auth.uid(); a oasis_private.portal_accounts%rowtype; linked boolean; result jsonb;
begin
 if u is null or not oasis_private.mfa_ok() or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null) then raise exception 'Verified sign-in required' using errcode='42501'; end if;
 select * into a from oasis_private.portal_accounts where user_id=u;
 if not found then raise exception 'Request your account first'; end if;
 linked:=a.state='approved' and a.member_id is not null;
 with sessions as (
  select e.id,e.title,e.starts_at,e.attendance_complete,
   exists(select 1 from oasis_private.ops_participants t where t.programme_id=e.id and t.attended_at is not null and (t.user_id=u or (linked and t.member_id=a.member_id))) as attended
  from oasis_private.ops_programmes e
  where e.kind='service' and e.published and not e.archived and not e.attendance_test and e.start_time_confirmed and e.starts_at<=now()
 ), history as (
  select id,title,starts_at,case when attended then 'attended' when attendance_complete then 'not_recorded' else 'pending' end as status
  from sessions where attended or (linked and starts_at>=a.created_at)
 )
 select jsonb_build_object(
  'linked',linked,
  'open_programmes',coalesce((select jsonb_agg(to_jsonb(x) order by x.starts_at,x.title) from (
   select id,title,kind,starts_at,description,fee_copy,registration_open from oasis_private.ops_programmes
   where published and not archived and not attendance_test and start_time_confirmed and registration_open and not attendance_complete and starts_at>now()
   order by starts_at,title limit 250) x),'[]'::jsonb),
  'active_registration_ids',coalesce((select jsonb_agg(t.id) from oasis_private.ops_participants t join oasis_private.ops_programmes e on e.id=t.programme_id
   where (t.user_id=u or (linked and t.member_id=a.member_id)) and not e.archived and not e.attendance_test and e.published and e.start_time_confirmed and not e.attendance_complete and e.starts_at>=now()-interval '6 hours'),'[]'::jsonb),
  'service_history',coalesce((select jsonb_agg(to_jsonb(x) order by x.starts_at desc,x.title) from history x),'[]'::jsonb),
  'summary',jsonb_build_object('attended',(select count(*) from history where status='attended'),'not_recorded',(select count(*) from history where status='not_recorded'),'pending',(select count(*) from history where status='pending'))
 ) into result;
 return result;
end;
$$;
revoke all on function oasis_private.member_activity() from public,anon,authenticated;
grant execute on function oasis_private.member_activity() to authenticated;
create or replace function public.oasis_member_activity() returns jsonb
language sql stable security invoker set search_path='' as $$select oasis_private.member_activity()$$;
revoke all on function public.oasis_member_activity() from public,anon,authenticated;
grant execute on function public.oasis_member_activity() to authenticated;
