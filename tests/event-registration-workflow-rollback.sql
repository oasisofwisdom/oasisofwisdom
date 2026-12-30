begin;
do $test$
declare actor uuid; pid uuid; sid uuid; sid2 uuid; old_count int; response jsonb; roster jsonb;
begin
 select user_id into actor from public.admin_roles where role='owner' limit 1;
 if actor is null then raise exception 'No owner role context for isolated test'; end if;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated','aal','aal2')::text,true);
 if oasis_private.my_role()<>'owner' then raise exception 'Cannot establish authorised test context'; end if;
 insert into oasis_private.ops_programmes(title,kind,starts_at,published,registration_open,fee_copy) values('Fictional rollback event '||gen_random_uuid()::text,'event',now()+interval '2 days',false,false,'Test fee') returning id into pid;
 insert into public.submissions(form_slug,form_title,category,version,schema_snapshot,data) values('event-registration','Event registration','event',1,'[]',jsonb_build_object('full_name','Fictional QA Registrant','phone','08000000000','email','qa-'||gen_random_uuid()::text||'@example.invalid','event','Fictional rollback event')) returning id into sid;
 response:=public.oasis_event_registration_receipt(sid); if response->>'state'<>'pending' or response->>'pass_code' is not null then raise exception 'Pending receipt incorrect %',response;end if;
 response:=public.record_response_followup(sid,'resolved','sms','Fictional test only');
 if not exists(select 1 from public.submissions where id=sid and status='reviewed' and followup_state='resolved' and followup_log->0->>'channel'='sms') then raise exception 'Follow-up update failed';end if;
 response:=public.oasis_event_registration_staff('inspect',sid); if response->>'state'<>'pending' then raise exception 'Inspect failed';end if;
 response:=public.oasis_event_registration_staff('decide',sid,pid,'approved','pending');
 if response->'receipt'->>'state'<>'approved' or response->'receipt'->>'registration_number' is null or response->'receipt'->>'pass_code' is null or response->>'queued'<>'0' then raise exception 'Approval failed %',response;end if;
 roster:=public.oasis_event_registration_staff('programme',null,pid);
 if jsonb_array_length(roster)<>1 or roster->0->>'state'<>'approved' then raise exception 'Programme roster missing approved registration %',roster;end if;
 if not exists(select 1 from oasis_private.ops_participants where programme_id=pid and payment_status='pending' and attended_at is null and event_registration_no is not null) then raise exception 'Participant missing';end if;
 insert into public.submissions(form_slug,form_title,category,version,schema_snapshot,data) select form_slug,form_title,category,version,schema_snapshot,data from public.submissions where id=sid returning id into sid2;
 response:=public.oasis_event_registration_staff('decide',sid2,pid,'approved','paid');
 select count(*) into old_count from oasis_private.ops_participants where programme_id=pid; if old_count<>1 then raise exception 'Duplicate participant created';end if;
 if response->'receipt'->>'payment_status'<>'pending' then raise exception 'Existing payment unexpectedly overwritten';end if;
 response:=public.oasis_event_registration_staff('remind',null,pid);if response->>'queued'<>'0' then raise exception 'Unexpected reminder';end if;
 raise notice 'PASS: resolved status, SMS log, approval, private pass, registration number, payment, programme roster, duplicate protection and reminder suppression';
end $test$;
rollback;
select count(*) filter(where status='new' and followup_state='resolved') as stale_resolved, count(*) filter(where status='reviewed' and followup_state='resolved') as corrected_resolved from public.submissions where form_slug='event-registration';