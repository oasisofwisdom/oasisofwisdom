-- One private, daily reminder per authorised recipient. No visitor contact or personal details.
create function oasis_private.staff_followup_reminders(p_day date default (now() at time zone 'Africa/Lagos')::date)
returns integer language plpgsql security definer set search_path='' as $$
declare uid uuid; n integer:=0;
begin
 for uid in
  with eligible as (
   select a.user_id, (a.protected_owner or 'owner'=any(coalesce(a.assigned_roles,array[a.role]))) as is_owner
   from public.admin_roles a join auth.users u on u.id=a.user_id
   where u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)
     and (a.protected_owner or coalesce(a.assigned_roles,array[a.role]) && array['owner','membership','records']::text[])
  ), due as (
   select f.assigned_to from oasis_private.ops_followups f
   join public.submissions s on s.id=f.visitor_id
   where f.next_contact<=p_day and f.state<>'closed' and s.category='visitor' and s.status<>'archived'
     and s.data->>'follow_up'='Yes'
  )
  select e.user_id from eligible e where exists (
   select 1 from due d where d.assigned_to=e.user_id or
   (e.is_owner and not exists(select 1 from eligible a where a.user_id=d.assigned_to))
  )
 loop
  perform oasis_private.connect_notice('staff-followup-due:'||uid||':'||p_day,uid,null,'account','Visitor follow-up reminder','There are consented visitor follow-up tasks due. Open the authorised admin workspace to review them. No visitor has been automatically contacted.',false);
  n:=n+1;
 end loop;
 if extract(day from p_day)=1 then
  for uid in select a.user_id from public.admin_roles a join auth.users u on u.id=a.user_id
    where u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)
      and (a.protected_owner or 'owner'=any(coalesce(a.assigned_roles,array[a.role])))
  loop
   perform oasis_private.connect_notice('staff-monthly-report:'||uid||':'||to_char(p_day,'YYYY-MM'),uid,null,'account','Monthly leadership report','The previous calendar month has ended. In Leadership reports, select Last completed month to review recorded attendance and membership activity and download the aggregate summary.',false);
  end loop;
 end if;
 return n;
end $$;
revoke all on function oasis_private.staff_followup_reminders(date) from public,anon,authenticated;
-- 08:00 in Nigeria (07:00 UTC), once daily. No external email service.
select cron.schedule('oasis-staff-daily-followup-reminders','0 7 * * *',$job$select oasis_private.staff_followup_reminders()$job$);
