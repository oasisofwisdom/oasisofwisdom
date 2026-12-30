-- Regression test, transactional: no external provider call, no live contact is altered.
begin;
do $test$
declare
 uid uuid:=gen_random_uuid(); bid uuid:=gen_random_uuid(); qid uuid:=gen_random_uuid();
 sender text:='Qa'||substr(replace(gen_random_uuid()::text,'-',''),1,9);
 payload jsonb; preview jsonb; reply jsonb; claimed jsonb; denied boolean;
 external_phone text; member_id uuid; member_phone text; member_count bigint; worker_secret text;
begin
 perform pg_advisory_xact_lock(hashtextextended('oasis_sms_budget',0));
 if exists(select 1 from oasis_private.sms_batches sb where sb.state in ('processing','uncertain') or (sb.state='queued' and sb.due_at<=now())) then raise exception 'Defer regression test until no live SMS is due or in flight';end if;
 -- Fictitious number must not overlap any current member. No number is sent to the provider.
 select n into external_phone from (values ('2348000000000'),('2348000000001'),('2348000000002')) q(n)
 where not exists(select 1 from public.members m where oasis_private.sms_phone(m.phone)=q.n) limit 1;
 if external_phone is null then raise exception 'No fictional number available';end if;
 select c.recipient_id,c.phone into member_id,member_phone from oasis_private.sms_candidates('records','members',null,null) c limit 1;
 if member_id is null then raise exception 'No existing eligible member to validate mixed recipient deduplication';end if;
 select count(*) into member_count from public.members;
 insert into auth.users(id,email,email_confirmed_at,created_at,updated_at,aud,role)
 values(uid,'sms-manual-qa-'||uid||'@example.invalid',now(),now(),now(),'authenticated','authenticated');
 insert into public.admin_roles(user_id,role,assigned_roles) values(uid,'records',array['records']);
 insert into oasis_private.sms_senders(sender_id,label,roles,active,approved) values(sender,'Fictional manual SMS test',array['owner','records'],true,true);
 update oasis_private.sms_settings set manual_roles=array['owner'],enabled=true,provider_status='v2_ready',unit_price=6.49,max_pages=3,max_recipients=50,daily_pages=5000,daily_budget=100000 where id=true;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',uid,'role','authenticated','aal','aal1')::text,true);
 perform set_config('request.jwt.claim.sub',uid::text,true);
 payload:=jsonb_build_object('id',bid,'source','members','ids','[]'::jsonb,'manual_numbers',jsonb_build_array('+'||external_phone,'0'||right(external_phone,10)),'manual_consent',true,'sender_id',sender,'body','Fictional manual SMS test','unicode',false);
 denied:=false;
 begin perform public.oasis_sms_admin('preview',payload);exception when insufficient_privilege then denied:=true;end;
 if not denied then raise exception 'Unauthorized records role could enter manual numbers';end if;
 update oasis_private.sms_settings set manual_roles=array['owner','records'] where id=true;
 denied:=false;
 begin perform public.oasis_sms_admin('preview',payload||'{"manual_consent":false}'::jsonb);exception when raise_exception then if sqlerrm like 'Confirm permission%' then denied:=true;else raise;end if;end;
 if not denied then raise exception 'Missing manual recipient consent was accepted';end if;
 denied:=false;
 begin perform public.oasis_sms_admin('preview',payload||jsonb_build_object('manual_numbers',jsonb_build_array('0801234567a')));exception when raise_exception then if sqlerrm like 'Invalid manual phone number%' then denied:=true;else raise;end if;end;
 if not denied then raise exception 'Invalid manual number was accepted';end if;
 preview:=public.oasis_sms_admin('preview',payload);
 if (preview->>'recipients')::int<>1 or (preview->>'manual_count')::int<>1 or (preview->>'estimate')::numeric<>6.49 or (preview->>'skipped_or_duplicate')::int<>1 then raise exception 'Manual-only deduplication or estimated cost incorrect';end if;
 reply:=public.oasis_sms_admin('queue',payload||jsonb_build_object('fingerprint',preview->>'fingerprint'));
 if not coalesce((reply->>'queued')::boolean,false) or not exists(select 1 from oasis_private.sms_batches b where b.id=bid and b.manual_phones=array[external_phone] and b.recipient_count=1) then raise exception 'Manual-only queue failed';end if;
 select worker_token into worker_secret from oasis_private.sms_settings where id=true;
 claimed:=oasis_private.sms_worker(worker_secret,'claim','{}');
 if claimed->>'id' is distinct from bid::text or claimed->'recipients' is distinct from jsonb_build_array(external_phone) then raise exception 'Worker could not claim manual-only batch';end if;
 perform oasis_private.sms_worker(worker_secret,'finish',jsonb_build_object('id',bid,'state','accepted','code','fictional_test','provider_id','fictional-manual-test','cost',6.49));
 if not exists(select 1 from oasis_private.sms_batches where id=bid and state='accepted') then raise exception 'Manual SMS history outcome was not recorded';end if;
 -- Mixed test: existing selected member takes precedence over same manual number.
 payload:=payload||jsonb_build_object('id',qid,'ids',jsonb_build_array(member_id),'manual_numbers',jsonb_build_array(member_phone,external_phone),'due_at',now()+interval '1 day');
 preview:=public.oasis_sms_admin('preview',payload);
 if (preview->>'recipients')::int<>2 or (preview->>'manual_count')::int<>1 or (preview->>'estimate')::numeric<>12.98 or (preview->>'skipped_or_duplicate')::int<>1 then raise exception 'Mixed selected-member/manual deduplication incorrect';end if;
 reply:=public.oasis_sms_admin('queue',payload||jsonb_build_object('fingerprint',preview->>'fingerprint'));
 if not coalesce((reply->>'scheduled')::boolean,false) then raise exception 'Mixed schedule failed';end if;
 -- Confirm scheduled jobs do not evade subsequent staff permission revocation.
 update oasis_private.sms_batches set due_at=now()-interval '1 second' where id=qid;
 update oasis_private.sms_settings set manual_roles=array['owner'] where id=true;
 claimed:=oasis_private.sms_worker(worker_secret,'claim','{}');
 if claimed is distinct from 'null'::jsonb or not exists(select 1 from oasis_private.sms_batches where id=qid and state='cancelled') then raise exception 'Revoked manual sender permission did not cancel the fictional job';end if;
 if (select count(*) from public.members)<>member_count then raise exception 'Manual recipient created a member record';end if;
 if has_function_privilege('anon','public.oasis_sms_admin(text,jsonb)','execute') or has_function_privilege('authenticated','public.oasis_sms_worker(text,text,jsonb)','execute') or has_function_privilege('authenticated','oasis_private.sms_manual_phones(jsonb)','execute') or has_table_privilege('authenticated','oasis_private.sms_batches','select') then raise exception 'Manual SMS security grants incorrect';end if;
end $test$;
select true as manual_sms_permissions_queue_dedup_worker_and_rollback_passed;
rollback;
