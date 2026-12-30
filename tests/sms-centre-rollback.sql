begin;
do $t$
declare uid uuid:=gen_random_uuid(); bad uuid:=gen_random_uuid(); result jsonb; denied boolean:=false;
begin
 if (oasis_private.sms_meter(repeat('a',160),false)->>'pages')::int<>1 or (oasis_private.sms_meter(repeat('a',161),false)->>'pages')::int<>2
 or (oasis_private.sms_meter(repeat('a',306),false)->>'pages')::int<>2 or (oasis_private.sms_meter(repeat('a',307),false)->>'pages')::int<>3
 or (oasis_private.sms_meter(repeat('^',81),false)->>'pages')::int<>2 or (oasis_private.sms_meter(repeat('😀',35),true)->>'pages')::int<>1
 or (oasis_private.sms_meter(repeat('😀',36),true)->>'pages')::int<>2 or (oasis_private.sms_meter('😀',false)->>'valid')::boolean then raise exception 'SMS meter boundary incorrect';end if;
 if oasis_private.sms_phone('0801 234 5678')<>'2348012345678' or oasis_private.sms_phone('+2348012345678')<>'2348012345678' or oasis_private.sms_phone('+12025550123') is not null then raise exception 'Invalid phone normalization';end if;
 insert into auth.users(id,email,email_confirmed_at,created_at,updated_at,aud,role) values(uid,'sms-qa-'||uid||'@example.invalid',now(),now(),now(),'authenticated','authenticated'),(bad,'sms-qa-'||bad||'@example.invalid',now(),now(),now(),'authenticated','authenticated');
 insert into public.admin_roles(user_id,role,assigned_roles) values(uid,'communications',array['communications']),(bad,'media',array['media']);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',uid,'role','authenticated','aal','aal1')::text,true);
 perform set_config('request.jwt.claim.sub',uid::text,true);
 result:=public.oasis_sms_admin('config','{}');
 if (result->>'owner')::boolean or (result->>'enabled')::boolean is distinct from (select enabled from oasis_private.sms_settings where id=true) or result ? 'worker_token' then raise exception 'Unsafe SMS settings';end if;
 denied:=false;begin perform public.oasis_sms_admin('sender_save','{"sender_id":"FakeId","label":"Fake","roles":["communications"],"approved":true,"active":true}');exception when insufficient_privilege or raise_exception then denied:=true;end;
 if not denied then raise exception 'Nonowner changed sender';end if;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',bad,'role','authenticated','aal','aal1')::text,true);
 perform set_config('request.jwt.claim.sub',bad::text,true);
 denied:=false;begin perform public.oasis_sms_admin('config','{}');exception when insufficient_privilege then denied:=true;end;
 if not denied then raise exception 'Unrelated role allowed';end if;
 if has_function_privilege('anon','public.oasis_sms_admin(text,jsonb)','execute') or has_function_privilege('authenticated','public.oasis_sms_worker(text,text,jsonb)','execute') or has_function_privilege('authenticated','public.oasis_sms_provider_update(text,jsonb)','execute') or has_table_privilege('authenticated','oasis_private.sms_batches','select') then raise exception 'Incorrect SMS grants';end if;
end $t$;
select true as sms_safety_test_passed;
rollback;
