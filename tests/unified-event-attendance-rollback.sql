begin;
-- Use only in a privileged isolated rollback transaction.
do $test$
declare owner_id uuid; guest_uid uuid; pid uuid; pid2 uuid; pid3 uuid; sid uuid; sid2 uuid; sid3 uuid; participant uuid; pass uuid; visitor_code text; result jsonb; query_result jsonb; nm text:='Fictional Event QA '||substr(gen_random_uuid()::text,1,8); em text:='eventqa-'||gen_random_uuid()::text||'@example.invalid'; ph text:='+999'||lpad(floor(random()*1000000000)::bigint::text,9,'0'); portal_name text:='Fictional Portal QA '||substr(gen_random_uuid()::text,1,8); portal_email text:='portalqa-'||gen_random_uuid()::text||'@example.invalid'; portal_phone text:='+998'||lpad(floor(random()*1000000000)::bigint::text,9,'0'); checkcode uuid;
begin
 select user_id into owner_id from public.admin_roles where role='owner' limit 1;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',owner_id,'role','authenticated','aal','aal2')::text,true);
 if oasis_private.my_role() is distinct from 'owner' then raise exception 'Owner test context unavailable';end if;
 insert into oasis_private.ops_programmes(title,kind,starts_at,ends_at,published,registration_open,checkin_open,fee_copy) values('Fictional Unified QA '||gen_random_uuid()::text,'event',now()+interval '10 minutes',now()+interval '2 hours',true,true,true,'Fictional fee') returning id into pid;
 insert into public.submissions(form_slug,form_title,category,version,schema_snapshot,data) values('event-registration','Event registration','event',1,'[]',jsonb_build_object('full_name',nm,'phone',ph,'email',em,'event',(select title from oasis_private.ops_programmes where id=pid))) returning id into sid;
 result:=public.oasis_event_registration_staff('inspect',sid);
 if jsonb_array_length(result->'programmes')<>1 then raise exception 'Inspect should return only matching programme';end if;
 query_result:=public.oasis_event_registration_programme_search(sid,'Fictional Unified QA');
 if jsonb_array_length(query_result)<1 then raise exception 'Other programme search failed';end if;
 result:=public.oasis_event_registration_staff('decide',sid,pid,'approved','paid');
 select event_participant_id into participant from public.submissions where id=sid;
 select pass_code into pass from oasis_private.ops_participants where id=participant;
 -- Guest self check-in after an approved registration; only one participant.
 result:=oasis_private.record_guest_attendance(pid,jsonb_build_object('full_name',nm,'phone',ph,'email',em,'kind','Visitor','consent',true,'confirmation_version','2'),false);
 if result->>'identity_confirmation'='match' then result:=oasis_private.record_guest_attendance(pid,jsonb_build_object('full_name',nm,'phone',ph,'email',em,'kind','Visitor','consent',true,'confirmation_version','2','identity_response','yes','match_key',result->>'match_key'),false);end if;
 if result->>'ok'<>'true' or result->>'visitor_code' is null then raise exception 'Guest entrance check-in did not succeed: %',result;end if;
 visitor_code:=result->>'visitor_code';
 if (select count(*) from oasis_private.ops_participants where programme_id=pid and attendance_superseded_by is null)<>1 or not exists(select 1 from oasis_private.ops_participants where id=participant and attended_at is not null and payment_status='paid' and pass_code=pass) then raise exception 'Guest attendance did not reuse approved participant';end if;
 result:=oasis_private.record_guest_attendance(pid,jsonb_build_object('visitor_code',visitor_code,'phone',ph),true);
 if result->>'already'<>'true' then raise exception 'Repeated visitor code did not deduplicate';end if;
 result:=oasis_private.attendance_dispatch('staff_checkin',jsonb_build_object('programme_id',pid,'code',pass));
 if result->>'already'<>'true' then raise exception 'Individual event pass did not reuse same check-in';end if;
 -- Visitor check-in first; approve a later event form without creating another participant.
 insert into oasis_private.ops_programmes(title,kind,starts_at,ends_at,published,registration_open,checkin_open) values('Fictional Prior Visitor QA '||gen_random_uuid()::text,'event',now()+interval '10 minutes',now()+interval '2 hours',true,true,true) returning id into pid2;
 result:=oasis_private.record_guest_attendance(pid2,jsonb_build_object('visitor_code',visitor_code,'phone',ph),true);
 if result->>'ok'<>'true' then raise exception 'Initial visitor check-in failed';end if;
 select id into participant from oasis_private.ops_participants where programme_id=pid2;
 insert into public.submissions(form_slug,form_title,category,version,schema_snapshot,data) values('event-registration','Event registration','event',1,'[]',jsonb_build_object('full_name',nm,'phone',ph,'email',em,'event',(select title from oasis_private.ops_programmes where id=pid2))) returning id into sid2;
 result:=public.oasis_event_registration_staff('decide',sid2,pid2,'approved','not required');
 if (select event_participant_id from public.submissions where id=sid2)<>participant or (select count(*) from oasis_private.ops_participants where programme_id=pid2 and attendance_superseded_by is null)<>1 then raise exception 'Approval after visitor attendance produced a duplicate';end if;
 -- Guest registers before creating My Oasis; later a verified approved account can see and use the same pass.
 insert into oasis_private.ops_programmes(title,kind,starts_at,ends_at,published,registration_open,checkin_open) values('Fictional Later Portal QA '||gen_random_uuid()::text,'event',now()+interval '10 minutes',now()+interval '2 hours',true,true,true) returning id,checkin_code into pid3,checkcode;
 insert into public.submissions(form_slug,form_title,category,version,schema_snapshot,data) values('event-registration','Event registration','event',1,'[]',jsonb_build_object('full_name',portal_name,'phone',portal_phone,'email',portal_email,'event',(select title from oasis_private.ops_programmes where id=pid3))) returning id into sid3;
 result:=public.oasis_event_registration_staff('decide',sid3,pid3,'approved','not required');
 select event_participant_id into participant from public.submissions where id=sid3;
 guest_uid:=gen_random_uuid();
 insert into auth.users(id,email,email_confirmed_at,role,aud) values(guest_uid,portal_email,now(),'authenticated','authenticated');
 insert into oasis_private.portal_accounts(user_id,display_name,call_phone,state,contact_opt_in,membership_intent) values(guest_uid,portal_name,portal_phone,'approved',false,'guest') on conflict(user_id) do update set display_name=excluded.display_name,call_phone=excluded.call_phone,state='approved',contact_opt_in=false,membership_intent='guest';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',guest_uid,'role','authenticated','aal','aal1')::text,true);
 result:=public.oasis_operations('portal_home','{}');
 if not exists(select 1 from jsonb_array_elements(result->'registrations') x where x->>'id'=participant::text) then raise exception 'New verified account could not see pre-existing registration';end if;
 result:=oasis_private.attendance_dispatch('portal_checkin',jsonb_build_object('code',checkcode,'members','[]'::jsonb));
 if not exists(select 1 from oasis_private.ops_participants where id=participant and user_id=guest_uid and attended_at is not null) then raise exception 'Portal check-in did not attach approved registration';end if;
 result:=oasis_private.record_guest_attendance(pid3,jsonb_build_object('full_name',portal_name,'phone',portal_phone,'email',portal_email,'kind','Visitor','consent',true,'confirmation_version','2'),false);
 if result->>'identity_confirmation'='match' then result:=oasis_private.record_guest_attendance(pid3,jsonb_build_object('full_name',portal_name,'phone',portal_phone,'email',portal_email,'kind','Visitor','consent',true,'confirmation_version','2','identity_response','yes','match_key',result->>'match_key'),false);end if;
 if result->>'already'<>'true' or (select count(*) from oasis_private.ops_participants where programme_id=pid3 and attendance_superseded_by is null)<>1 then raise exception 'Entrance QR after portal check-in created duplicate';end if;
 raise notice 'PASS: approved guest + entrance QR + event pass + visitor code; approval after check-in; later verified portal and entrance; matching-only search';
end $test$;

rollback;
