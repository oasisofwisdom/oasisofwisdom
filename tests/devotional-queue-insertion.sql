begin;
do $test$
declare actor uuid; base date:=(now() at time zone 'Africa/Lagos')::date+1500; a uuid; b uuid; c uuid; d uuid; result jsonb;
begin
 if exists(select 1 from oasis_private.devotionals where publish_day>=base) then raise exception 'Test dates are not empty';end if;
 select r.user_id into actor from public.admin_roles r join auth.users u on u.id=r.user_id where r.role in ('owner','editor') and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false) and not exists(select 1 from oasis_private.mfa_recovery_lock l where l.user_id=r.user_id) order by (r.role='owner') desc limit 1;
 if actor is null then raise exception 'No authorized test context available';end if;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'aal','aal2','role','authenticated')::text,true);
 if oasis_private.my_role() not in ('owner','editor') then raise exception 'No verified authorized test context';end if;
 insert into oasis_private.devotionals(title,scripture_ref,message,prayer,state,publish_day) values ('Queue rollback test A','Psalm 1','Test','Test','approved',base) returning id into a;
 insert into oasis_private.devotionals(title,scripture_ref,message,prayer,state,publish_day) values ('Queue rollback test B','Psalm 1','Test','Test','approved',base+1) returning id into b;
 insert into oasis_private.devotionals(title,scripture_ref,message,prayer) values ('Queue rollback test C','Psalm 1','Test','Test') returning id into c;
 insert into oasis_private.devotionals(title,scripture_ref,message,prayer) values ('Queue rollback test D','Psalm 1','Test','Test') returning id into d;
 result:=oasis_private.devotional_dispatch('schedule_batch',jsonb_build_object('ids',jsonb_build_array(c,d),'confirmed',true,'start_day',base,'mode','insert','expected_shifted',2));
 if result->>'scheduled'<>'2' or (select publish_day from oasis_private.devotionals where id=c)<>base or (select publish_day from oasis_private.devotionals where id=d)<>base+1 or (select publish_day from oasis_private.devotionals where id=a)<>base+2 or (select publish_day from oasis_private.devotionals where id=b)<>base+3 then raise exception 'Insertion dates incorrect';end if;
end
$test$;
rollback;
select count(*) as leaked_test_rows from oasis_private.devotionals where title like 'Queue rollback test %';