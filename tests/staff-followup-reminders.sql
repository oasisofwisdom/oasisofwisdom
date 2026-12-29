begin;
do $t$
declare u uuid:=gen_random_uuid(); w uuid:=gen_random_uuid(); x uuid:=gen_random_uuid(); y uuid:=gen_random_uuid(); z uuid:=gen_random_uuid(); d date:=(now() at time zone 'Africa/Lagos')::date;
begin
 insert into auth.users(id,email,email_confirmed_at,created_at,updated_at,aud,role)
 values(u,'test-reminder-'||u||'@example.invalid',now(),now(),now(),'authenticated','authenticated'),
 (w,'test-reminder-'||w||'@example.invalid',now(),now(),now(),'authenticated','authenticated');
 insert into public.admin_roles(user_id,role,assigned_roles) values(u,'library',array['library','records']),(w,'media',array['media']);
 insert into public.submissions(id,form_slug,form_title,category,version,schema_snapshot,data)
 values(x,'first-timer','Fictional test visitor','visitor',1,'{}',jsonb_build_object('full_name','Fictional A','follow_up','Yes')),
 (y,'first-timer','Fictional test visitor','visitor',1,'{}',jsonb_build_object('full_name','Fictional B','follow_up','No')),
 (z,'first-timer','Fictional test visitor','visitor',1,'{}',jsonb_build_object('full_name','Fictional C','follow_up','Yes'));
 insert into oasis_private.ops_followups(visitor_id,assigned_to,state,next_contact) values(x,u,'assigned',d),(y,u,'assigned',d),(z,w,'assigned',d+1);
 perform oasis_private.staff_followup_reminders(d);perform oasis_private.staff_followup_reminders(d);
 if (select count(*) from oasis_private.connect_notices where user_id=u and key='staff-followup-due:'||u||':'||d)<>1 then raise exception 'Reminder was not generated once';end if;
 if exists(select 1 from oasis_private.connect_notices where user_id=w and key like 'staff-followup-due:%') then raise exception 'Wrong role notified';end if;
 if exists(select 1 from oasis_private.connect_notices where user_id=u and key like 'staff-followup-due:%' and (visitor_id is not null or email_state<>'not_requested')) then raise exception 'Private or email reminder leak';end if;
 if has_function_privilege('authenticated','oasis_private.staff_followup_reminders(date)','execute') then raise exception 'Reminder runner publicly executable';end if;
end $t$;
rollback;
