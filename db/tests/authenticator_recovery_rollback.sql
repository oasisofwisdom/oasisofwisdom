begin;
do $test$
declare u uuid:=gen_random_uuid(); s uuid:=gen_random_uuid(); f uuid:=gen_random_uuid(); s2 uuid:=gen_random_uuid(); f2 uuid:=gen_random_uuid(); r jsonb; rid uuid; data jsonb; h text:=repeat('a',64); codes jsonb;
begin
 insert into auth.users(id,email,email_confirmed_at,created_at,updated_at,aud,role) values(u,'mfa-rollback-'||u||'@example.invalid',now(),now(),now(),'authenticated','authenticated');
 insert into auth.mfa_factors(id,user_id,friendly_name,factor_type,status,created_at,updated_at) values(f,u,'synthetic-rollback','totp','verified',now()-interval '1 day',now());
 insert into auth.sessions(id,user_id,created_at,updated_at,factor_id,aal) values(s,u,now(),now(),f,'aal2');
 insert into auth.mfa_amr_claims(id,session_id,created_at,updated_at,authentication_method) values(gen_random_uuid(),s,now(),now(),'password'),(gen_random_uuid(),s,now(),now(),'totp');
 perform set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',u,'session_id',s,'aal','aal2')::text,true);
 r:=public.oasis_mfa_recovery_context();
 if not coalesce((r->>'fresh_mfa')::boolean,false) or not coalesce((r->>'fresh_password')::boolean,false) then raise exception 'context fresh verification failed';end if;
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 data:=jsonb_build_object('uid',u,'session',s);
 select jsonb_agg(lpad(v::text,64,'0')) into codes from generate_series(1,8) v;
 r:=public.oasis_mfa_recovery_service('generate',data||jsonb_build_object('hashes',codes));
 if not (r->>'ok')::boolean then raise exception 'generation failed %',r;end if;
 -- A password-only session must not be able to use the owner list or skip the challenge.
 insert into auth.sessions(id,user_id,created_at,updated_at,aal) values(s2,u,now(),now(),'aal1');
 insert into auth.mfa_amr_claims(id,session_id,created_at,updated_at,authentication_method) values(gen_random_uuid(),s2,now(),now(),'password');
 data:=jsonb_build_object('uid',u,'session',s2);
 r:=public.oasis_mfa_recovery_service('list',data);
 if (r->>'ok')::boolean then raise exception 'ordinary caller got owner list';end if;
 r:=public.oasis_mfa_recovery_service('start',data||jsonb_build_object('mode','code','hash',h));
 if not (r->>'ok')::boolean then raise exception 'start failed %',r;end if;
 rid:=(r->>'id')::uuid;
 r:=public.oasis_mfa_recovery_service('confirm',data||jsonb_build_object('id',rid,'hash',repeat('b',64),'code_hash',lpad('1',64,'0')));
 if (r->>'ok')::boolean then raise exception 'incorrect challenge accepted';end if;
 r:=public.oasis_mfa_recovery_service('confirm',data||jsonb_build_object('id',rid,'hash',h,'code_hash',repeat('c',64)));
 if (r->>'ok')::boolean then raise exception 'wrong offline code accepted';end if;
 r:=public.oasis_mfa_recovery_service('confirm',data||jsonb_build_object('id',rid,'hash',h,'code_hash',lpad('1',64,'0')));
 if r->>'status'<>'resetting' or r->>'target'<>u::text then raise exception 'valid confirmation failed %',r;end if;
 if exists(select 1 from oasis_private.mfa_recovery_codes where user_id=u) then raise exception 'codes not invalidated';end if;
 -- No access with a previously valid AAL2 session after lock.
 perform set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',u,'session_id',s,'aal','aal2')::text,true);
 if oasis_private.mfa_ok() then raise exception 'old factor still passes after reset authorization';end if;
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 -- Simulate provider deletion of synthetic factor only, not any actual account.
 delete from auth.mfa_factors where id=f and user_id=u;
 r:=public.oasis_mfa_recovery_service('finish',data||jsonb_build_object('id',rid,'success',true));
 if r->>'status'<>'completed' then raise exception 'completion failed %',r;end if;
 perform set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',u,'session_id',s2,'aal','aal1')::text,true);
 r:=public.oasis_mfa_recovery_context();
 if not (r->>'needs_enrollment')::boolean or oasis_private.mfa_ok() then raise exception 'reenrollment not mandatory';end if;
 insert into auth.mfa_factors(id,user_id,friendly_name,factor_type,status,created_at,updated_at) values(f2,u,'synthetic-new','totp','verified',clock_timestamp()+interval '1 second',clock_timestamp()+interval '1 second');
 update auth.sessions set factor_id=f2,aal='aal2' where id=s2;
 perform set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',u,'session_id',s2,'aal','aal2')::text,true);
 if not oasis_private.mfa_ok() then raise exception 'new verified factor rejected';end if;
end $test$;
rollback;