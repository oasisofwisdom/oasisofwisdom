-- Transaction-only regression test: no messages reach the worker or provider.
begin;
do $test$
declare
 uid uuid:=gen_random_uuid(); sid uuid:=gen_random_uuid(); scheduled_id uuid:=gen_random_uuid(); now_id uuid:=gen_random_uuid();
 sender text:='Qa'||substr(replace(gen_random_uuid()::text,'-',''),1,9);
 request jsonb; preview jsonb; result jsonb; too_many boolean:=false;
 future_due timestamptz:=now()+interval '29 days'; existing_pages integer; existing_cost numeric;
begin
 perform pg_advisory_xact_lock(hashtextextended('oasis_sms_budget',0));
 insert into auth.users(id,email,email_confirmed_at,created_at,updated_at,aud,role)
 values(uid,'sms-queue-qa-'||uid||'@example.invalid',now(),now(),now(),'authenticated','authenticated');
 insert into public.admin_roles(user_id,role,assigned_roles) values(uid,'forms',array['forms']);
 -- Feedback fixture avoids assigning or consuming membership/event registration numbers.
 insert into public.submissions(id,form_slug,form_title,category,version,schema_snapshot,data)
 values(sid,'sms-queue-qa','Fictional SMS queue test','feedback',1,'[]',
 jsonb_build_object('full_name','Fictional SMS queue test','phone','08000000000'));
 insert into oasis_private.sms_senders(sender_id,label,roles,active,approved)
 values(sender,'Fictional queue test',array['owner','forms'],true,true);
 select coalesce(sum(sb.pages*sb.recipient_count),0),coalesce(sum(greatest(sb.estimate,coalesce(sb.provider_cost,0))),0)
 into existing_pages,existing_cost from oasis_private.sms_batches sb
 where sb.state in ('queued','processing','accepted','uncertain') and (sb.due_at at time zone 'Africa/Lagos')::date=(future_due at time zone 'Africa/Lagos')::date;
 update oasis_private.sms_settings
 set enabled=true,provider_status='v2_ready',unit_price=6.49,max_pages=3,max_recipients=50,
 daily_pages=existing_pages+3,daily_budget=existing_cost+100
 where id=true;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',uid,'role','authenticated','aal','aal1')::text,true);
 perform set_config('request.jwt.claim.sub',uid::text,true);
 request:=jsonb_build_object('source','submissions','ids',jsonb_build_array(sid),'sender_id',sender,
 'body',repeat('A',161),'unicode',false,'due_at',future_due,'id',scheduled_id);
 preview:=public.oasis_sms_admin('preview',request);
 if (preview->>'pages')::int<>2 or (preview->>'estimate')::numeric<>12.98 or (preview->>'recipients')::int<>1 then
 raise exception 'Scheduled preview calculated incorrect billable pages or cost';end if;
 request:=request||jsonb_build_object('fingerprint',preview->>'fingerprint');
 result:=public.oasis_sms_admin('queue',request);
 if not (result->>'queued')::boolean or not (result->>'scheduled')::boolean or not exists(
 select 1 from oasis_private.sms_batches sb where sb.id=scheduled_id and sb.state='queued' and sb.pages=2 and sb.due_at=future_due and sb.estimate=12.98)
 then raise exception 'Scheduled message was not saved with the verified page count and cost';end if;
 result:=public.oasis_sms_admin('queue',request);
 if not (result->>'already_queued')::boolean then raise exception 'Duplicate queued request';end if;
 begin
  perform public.oasis_sms_admin('queue',request||jsonb_build_object('id',gen_random_uuid()));
 exception when raise_exception then
  if sqlerrm='Daily page or estimated spending limit reached' then too_many:=true;else raise;end if;
 end;
 if not too_many then raise exception 'Daily page cap not enforced';end if;
 perform public.oasis_sms_admin('cancel',jsonb_build_object('id',scheduled_id));
 if not exists(select 1 from oasis_private.sms_batches sb where sb.id=scheduled_id and sb.state='cancelled') then raise exception 'Cancelled schedule remained queued';end if;
 -- Also check the same shared queue path for a send-now request.
 update oasis_private.sms_settings set daily_pages=5000,daily_budget=100000 where id=true;
 request:=(request-'due_at'-'fingerprint')||jsonb_build_object('id',now_id,'body','Fictional immediate test');
 preview:=public.oasis_sms_admin('preview',request);
 result:=public.oasis_sms_admin('queue',request||jsonb_build_object('fingerprint',preview->>'fingerprint'));
 if not (result->>'queued')::boolean or (result->>'scheduled')::boolean or not exists(
 select 1 from oasis_private.sms_batches sb where sb.id=now_id and sb.state='queued' and sb.pages=1 and sb.estimate=6.49)
 then raise exception 'Immediate message queue failed';end if;
end $test$;
select true as sms_queue_schedule_immediate_budget_and_cancel_passed;
rollback;
