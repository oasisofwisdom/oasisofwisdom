-- Privileged synthetic identity test, no persistent attendance, accounts or notices.
begin;
do $test$
declare owner_id uuid; pa uuid; pb uuid; pc uuid; pd uuid; s uuid; s2 uuid; v uuid; pt uuid; pass uuid; r jsonb; code text; nm text:='Fictional Cross Programme QA '||substr(gen_random_uuid()::text,1,8); em text:='crossqa-'||gen_random_uuid()::text||'@example.invalid'; ph text:='+996'||lpad(floor(random()*1000000000)::bigint::text,9,'0'); details jsonb;
begin
 select user_id into owner_id from public.admin_roles where role='owner' limit 1;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',owner_id,'role','authenticated','aal','aal2')::text,true);
 insert into oasis_private.ops_programmes(title,kind,starts_at,ends_at,published,registration_open,checkin_open,fee_copy) values('Fictional Programme A '||gen_random_uuid(),'event',now()+interval '10 minutes',now()+interval '2 hours',true,true,true,'Fictional fee') returning id into pa;
 insert into oasis_private.ops_programmes(title,kind,starts_at,ends_at,published,registration_open,checkin_open) values('Fictional Programme B '||gen_random_uuid(),'service',now()+interval '10 minutes',now()+interval '2 hours',true,true,true) returning id into pb;
 insert into oasis_private.ops_programmes(title,kind,starts_at,ends_at,published,registration_open,checkin_open) values('Fictional Programme C '||gen_random_uuid(),'service',now()+interval '10 minutes',now()+interval '2 hours',true,true,true) returning id into pc;
 insert into oasis_private.ops_programmes(title,kind,starts_at,ends_at,published,registration_open,checkin_open) values('Fictional Programme D '||gen_random_uuid(),'event',now()+interval '10 minutes',now()+interval '2 hours',true,true,true) returning id into pd;
 details:=jsonb_build_object('full_name',nm,'phone',ph,'email',em);
 insert into public.submissions(form_slug,form_title,category,version,schema_snapshot,data) values('event-registration','Event registration','event',1,'[]',details||jsonb_build_object('event',(select title from oasis_private.ops_programmes where id=pa))) returning id into s;
 r:=public.oasis_event_registration_staff('decide',s,pa,'approved','paid');
 select event_participant_id into pt from public.submissions where id=s;
 select pass_code into pass from oasis_private.ops_participants where id=pt;
 r:=oasis_private.record_guest_attendance(pb,details||'{"kind":"Visitor","consent":true,"confirmation_version":"2"}',false);
 if r->>'identity_confirmation'<>'match' or r->>'match_key' is null then raise exception 'Prior event identity not offered for confirmation';end if;
 if r ? 'event_receipt' or r ? 'sid' or r ? 'mid' then raise exception 'Internal identifier exposed';end if;
 r:=oasis_private.record_guest_attendance(pb,details||jsonb_build_object('kind','Visitor','consent',true,'confirmation_version','2','identity_response','yes','match_key',r->>'match_key'),false);
 if r->>'ok'<>'true' or r->>'visitor_code' is null then raise exception 'Cross-programme check-in failed';end if;
 code:=r->>'visitor_code';
 select attendance_identity_id into v from public.submissions where id=s;
 if v is null or not exists(select 1 from oasis_private.ops_participants where programme_id=pb and guest_submission_id=v and attended_at is not null) then raise exception 'Visitor not shared across programmes';end if;
 if not exists(select 1 from oasis_private.ops_participants where id=pt and guest_submission_id=v and payment_status='paid' and pass_code=pass and attended_at is null) then raise exception 'Original event pass or attendance changed';end if;
 r:=oasis_private.record_guest_attendance(pc,details||'{"kind":"Visitor","consent":true,"confirmation_version":"2"}',false);
 if r->>'identity_confirmation'<>'match' then raise exception 'Return visit cannot find original identity';end if;
 r:=oasis_private.record_guest_attendance(pc,details||jsonb_build_object('kind','Visitor','consent',true,'confirmation_version','2','identity_response','yes','match_key',r->>'match_key'),false);
 if r->>'visitor_code' is distinct from code or not exists(select 1 from oasis_private.ops_participants where programme_id=pc and guest_submission_id=v) then raise exception 'Return visitor number not reused';end if;
 insert into public.submissions(form_slug,form_title,category,version,schema_snapshot,data) values('event-registration','Event registration','event',1,'[]',details||jsonb_build_object('event',(select title from oasis_private.ops_programmes where id=pd))) returning id into s2;
 r:=public.oasis_event_registration_staff('decide',s2,pd,'approved','not required');
 if not exists(select 1 from public.submissions f join oasis_private.ops_participants t on f.event_participant_id=t.id where f.id=s2 and f.attendance_identity_id=v and t.guest_submission_id=v) then raise exception 'Newly approved registration did not attach existing visitor';end if;
 r:=oasis_private.record_guest_attendance(pa,jsonb_build_object('visitor_code',code,'phone',ph),true);
 if r->>'ok'<>'true' or (select count(*) from oasis_private.ops_participants where programme_id=pa and attendance_superseded_by is null)<>1 then raise exception 'Original event check-in failed';end if;
 r:=oasis_private.attendance_dispatch('staff_checkin',jsonb_build_object('programme_id',pa,'code',pass));
 if r->>'already'<>'true' then raise exception 'Original individual pass did not deduplicate';end if;
end $test$;
rollback;
