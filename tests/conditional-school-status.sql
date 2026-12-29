-- Run against a test database or inside a supervised maintenance window.
-- All synthetic submission inserts are rolled back within nested subtransactions.
do $test$
declare form_slug_test text; study_answer text; ver integer; payload jsonb; result uuid; baseline jsonb; message text; before_count bigint; after_count bigint;
begin
 select count(*) into before_count from public.submissions;
 for form_slug_test in select unnest(array['member-update','youth-update']) loop
  select f.version into ver from public.forms f where f.slug=form_slug_test;
  baseline:=jsonb_build_object('full_name','Synthetic School Validation Test','phone','+0000000012345','email','school-validation@example.invalid','membership_status','Active');
  for study_answer in select unnest(array['Working class','Neither / other','Prefer not to say','']) loop
   payload:=baseline||jsonb_build_object('work_study_status',study_answer);
   begin
    result:=oasis_private.submit_form(form_slug_test,ver,payload,'',true);
    if result is null then raise exception 'Missing submission result';end if;
    raise exception using errcode='ZX001',message='Rollback synthetic test';
   exception when sqlstate 'ZX001' then null;end;
  end loop;
  for study_answer in select unnest(array['Student','Both (studying and working)']) loop
   payload:=baseline||jsonb_build_object('work_study_status',study_answer);
   begin
    perform oasis_private.submit_form(form_slug_test,ver,payload,'',true);
    raise exception using errcode='ZX002',message='School status unexpectedly optional';
   exception when raise_exception then
    get stacked diagnostics message=message_text;
    if message<>'Required field missing: School status' then raise;end if;
   end;
   begin
    result:=oasis_private.submit_form(form_slug_test,ver,payload||jsonb_build_object('student_status','Currently studying'),'',true);
    if result is null then raise exception 'Missing submission result';end if;
    raise exception using errcode='ZX001',message='Rollback synthetic test';
   exception when sqlstate 'ZX001' then null;end;
  end loop;
  begin
   perform oasis_private.submit_form(form_slug_test,ver,(baseline-'full_name')||jsonb_build_object('work_study_status','Working class'),'',true);
   raise exception using errcode='ZX002',message='Name unexpectedly optional';
  exception when raise_exception then
   get stacked diagnostics message=message_text;
   if message<>'Required field missing: Full name' then raise;end if;
  end;
 end loop;
 select count(*) into after_count from public.submissions;
 if before_count<>after_count then raise exception 'Unexpected persistent test submission';end if;
end $test$;
