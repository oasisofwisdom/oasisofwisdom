begin;
do $t$
declare u uuid:=gen_random_uuid(); o uuid:=gen_random_uuid(); p uuid:=gen_random_uuid(); s uuid:=gen_random_uuid(); so uuid:=gen_random_uuid(); sp uuid:=gen_random_uuid(); f uuid:=gen_random_uuid(); fo uuid:=gen_random_uuid(); fp uuid:=gen_random_uuid(); h text:=repeat('a',64); r jsonb; id uuid; protected_id uuid; d jsonb; od jsonb; pd jsonb;
begin
 insert into auth.users(id,email,email_confirmed_at,created_at,updated_at,aud,role) select v,'mfa-rollback-'||v||'@example.invalid',now(),now(),now(),'authenticated','authenticated' from unnest(array[u,o,p]) v;
 insert into public.admin_roles(user_id,role,protected_owner,assigned_roles) values(o,'owner',false,array['owner']),(p,'editor',false,array['editor']);
 insert into auth.mfa_factors(id,user_id,friendly_name,factor_type,status,created_at,updated_at) values(f,u,'test','totp','verified',now(),now()),(fo,o,'test','totp','verified',now(),now()),(fp,p,'test','totp','verified',now(),now());
 insert into auth.sessions(id,user_id,created_at,updated_at,aal,factor_id) values(s,u,now(),now(),'aal1',null),(so,o,now(),now(),'aal2',fo),(sp,p,now(),now(),'aal1',null);
 insert into auth.mfa_amr_claims(id,session_id,created_at,updated_at,authentication_method) values(gen_random_uuid(),s,now(),now(),'password'),(gen_random_uuid(),so,now(),now(),'totp'),(gen_random_uuid(),sp,now(),now(),'password');
 d:=jsonb_build_object('uid',u,'session',s);od:=jsonb_build_object('uid',o,'session',so);pd:=jsonb_build_object('uid',p,'session',sp);
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 r:=public.oasis_mfa_recovery_service('start',d||jsonb_build_object('mode','assisted','hash',h));id:=(r->>'id')::uuid;
 r:=public.oasis_mfa_recovery_service('confirm',d||jsonb_build_object('id',id,'hash',h));
 if r->>'status'<>'pending_review' then raise exception 'Ordinary request not pending %',r;end if;
 r:=public.oasis_mfa_recovery_service('start',pd||jsonb_build_object('mode','assisted','hash',h));protected_id:=(r->>'id')::uuid;
 r:=public.oasis_mfa_recovery_service('confirm',pd||jsonb_build_object('id',protected_id,'hash',h));
 if r->>'status'<>'provider_only' then raise exception 'Protected request not escalated %',r;end if;
 r:=public.oasis_mfa_recovery_service('approve',od||jsonb_build_object('id',protected_id,'note','Independent identity verified in person','identity_confirmed',true));
 if (r->>'ok')::boolean then raise exception 'Protected account approved';end if;
 r:=public.oasis_mfa_recovery_service('approve',od||jsonb_build_object('id',id,'note','Independent identity verified in person','identity_confirmed',false));
 if (r->>'ok')::boolean then raise exception 'Approved without independent verification';end if;
 r:=public.oasis_mfa_recovery_service('approve',od||jsonb_build_object('id',id,'note','Independent identity verified in person','identity_confirmed',true));
 if r->>'status'<>'resetting' or r->>'target'<>u::text then raise exception 'Ordinary reviewed reset failed %',r;end if;
 if not exists(select 1 from oasis_private.mfa_recovery_audit where target=u and actor=o and event='reset_authorized') then raise exception 'Audit missing';end if;
end $t$;
rollback;