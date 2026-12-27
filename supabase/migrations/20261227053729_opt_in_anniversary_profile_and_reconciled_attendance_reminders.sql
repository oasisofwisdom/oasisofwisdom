-- Uses the existing notification queue, opt-in checks and delivery rate limits.
create or replace function oasis_private.connect_extended_reminders()
returns void language plpgsql security definer set search_path='' as $$
declare today date:=(now() at time zone 'Africa/Lagos')::date;
begin
 -- Keep reminder kinds within the existing birthday and programme preference groups.
 perform oasis_private.connect_notice('wedding-anniversary:'||a.user_id||':'||today,a.user_id,null,'birthday','Happy wedding anniversary from Oasis!','May the Lord continue to bless your home, strengthen your love and fill your family with joy. Happy wedding anniversary!',oasis_private.push_email_reminder_allowed(a.user_id,'birthday'))
 from oasis_private.portal_accounts a join public.members m on m.id=a.member_id
 where a.state='approved' and a.contact_opt_in and m.details->>'marital_status'='Married'
 and (m.details->>'wedding_date') ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
 and (m.details->>'wedding_date') <= to_char(today,'YYYY-MM-DD')
 and substring(m.details->>'wedding_date' from 6 for 5)=to_char(today,'MM-DD')
 and (oasis_private.push_email_reminder_allowed(a.user_id,'birthday') or oasis_private.push_device_reminder_allowed(a.user_id));
 -- A profile reminder is sent at most once per month, never while review is pending.
 perform oasis_private.connect_notice('profile-completion:'||a.user_id||':'||to_char(today,'YYYY-MM'),a.user_id,null,'programme','Complete your My Oasis profile','Please take a moment to complete your membership profile in My Oasis. Your changes will be reviewed by the church office.',oasis_private.push_email_reminder_allowed(a.user_id,'programme'))
 from oasis_private.portal_accounts a join public.members m on m.id=a.member_id
 where a.state='approved' and a.contact_opt_in and a.created_at<now()-interval '7 days'
 and (exists(select 1 from unnest(array['birthday_month_day','area','gender','work_study_status']) k where nullif(trim(m.details->>k),'') is null)
 or (m.details->>'marital_status'='Married' and nullif(trim(m.details->>'wedding_date'),'') is null))
 and not exists(select 1 from oasis_private.ops_profile_changes c where c.user_id=a.user_id and c.state='pending')
 and (oasis_private.push_email_reminder_allowed(a.user_id,'programme') or oasis_private.push_device_reminder_allowed(a.user_id));
 -- Only reconciled genuine Sundays, three distinct dates, recent service, known prior attendee; no assertion of absence.
 perform oasis_private.connect_notice('attendance-outreach:'||a.user_id||':'||to_char(today,'YYYY-MM'),a.user_id,null,'programme','Thinking of you at Oasis','We hope you are well. We would love to see you at an upcoming service. If you need support or have a question about your attendance record, please contact the church office.',oasis_private.push_email_reminder_allowed(a.user_id,'programme'))
 from oasis_private.portal_accounts a join public.members m on m.id=a.member_id
 cross join lateral (select count(*) n,min(service_day) oldest,max(service_day) newest from (select distinct (e.starts_at at time zone 'Africa/Lagos')::date as service_day from oasis_private.ops_programmes e where e.kind='service' and e.published and e.attendance_complete and not e.archived and not e.attendance_test and e.start_time_confirmed and e.starts_at<=now() and extract(isodow from e.starts_at at time zone 'Africa/Lagos')=7 order by service_day desc limit 3) dates) recent
 where a.state='approved' and a.contact_opt_in and m.details->>'membership_status'='Active'
 and coalesce(m.details->>'member_group','') not in ('Child','Teenager')
 and recent.n=3 and recent.newest>=today-14 and (a.created_at at time zone 'Africa/Lagos')::date<=recent.oldest
 and exists(select 1 from oasis_private.ops_participants t join oasis_private.ops_programmes e on e.id=t.programme_id where t.member_id=m.id and t.attended_at is not null and e.kind='service' and e.published and e.attendance_complete and not e.archived and not e.attendance_test and e.start_time_confirmed and (e.starts_at at time zone 'Africa/Lagos')::date<recent.oldest)
 and not exists(select 1 from oasis_private.ops_participants t join oasis_private.ops_programmes e on e.id=t.programme_id where (t.member_id=m.id or t.user_id=a.user_id) and t.attended_at is not null and e.kind='service' and not e.archived and not e.attendance_test and (e.starts_at at time zone 'Africa/Lagos')::date>=recent.oldest)
 and not exists(select 1 from oasis_private.connect_notices n where n.user_id=a.user_id and n.key like 'attendance-outreach:%' and n.created_at>now()-interval '30 days')
 and (oasis_private.push_email_reminder_allowed(a.user_id,'programme') or oasis_private.push_device_reminder_allowed(a.user_id));
end $$;
revoke all on function oasis_private.connect_extended_reminders() from public,anon,authenticated;

CREATE OR REPLACE FUNCTION oasis_private.connect_prepare()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare today date:=(now() at time zone 'Africa/Lagos')::date;
begin
 perform oasis_private.dispatch_scheduled_messages();
 delete from oasis_private.bbc_photos where created_at<now()-interval '30 days';
 insert into oasis_private.connect_member_snapshots(day,total) select today,count(*) from public.members on conflict(day) do update set total=excluded.total;
 perform oasis_private.connect_notice('birthday:'||a.user_id||':'||today,a.user_id,null,'birthday','Happy birthday from Oasis!','Happy birthday! May the Lord bless and strengthen you in this new year of your life.',oasis_private.push_email_reminder_allowed(a.user_id,'birthday'))
 from oasis_private.portal_accounts a join public.members m on m.id=a.member_id
 where a.state='approved' and m.details->>'birthday_month_day'=to_char(today,'MM-DD') and (oasis_private.push_email_reminder_allowed(a.user_id,'birthday') or oasis_private.push_device_reminder_allowed(a.user_id));
 perform oasis_private.connect_notice('programme:'||e.id||':'||a.user_id,a.user_id,null,'programme','An upcoming church programme',left(e.title||' begins '||to_char(e.starts_at at time zone 'Africa/Lagos','Dy, DD Mon YYYY, HH12:MI AM')||'. Open My Oasis for your programme details.',1400),oasis_private.push_email_reminder_allowed(a.user_id,'programme'))
 from oasis_private.ops_participants t join oasis_private.ops_programmes e on e.id=t.programme_id join oasis_private.portal_accounts a on (a.user_id=t.user_id or (a.state='approved' and a.member_id=t.member_id))
 where a.state<>'declined' and e.published and not e.archived and e.starts_at between now() and now()+interval '24 hours' and (oasis_private.push_email_reminder_allowed(a.user_id,'programme') or oasis_private.push_device_reminder_allowed(a.user_id));
 perform oasis_private.connect_notice('bbc-reminder:'||e.id||':'||a.user_id,a.user_id,null,'bbc','An upcoming Bible Challenge','A published Bible Challenge examination opens soon. Sign in to My Oasis or visit the BBC page for details.',oasis_private.push_email_reminder_allowed(a.user_id,'bbc'))
 from public.exams e join public.exam_codes c on c.exam_id=e.id and c.revoked_at is null join oasis_private.portal_accounts a on a.user_id=c.user_id
 where a.state<>'declined' and e.published and e.opens_at between now() and now()+interval '24 hours' and (oasis_private.push_email_reminder_allowed(a.user_id,'bbc') or oasis_private.push_device_reminder_allowed(a.user_id));
 perform oasis_private.connect_extended_reminders();
 update oasis_private.connect_notices set email_state='skipped' where email_state in ('queued','sending') and due_at<now()-interval '48 hours';
end $function$
;