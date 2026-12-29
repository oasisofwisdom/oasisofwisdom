create or replace function public.oasis_mfa_recovery_service(p_action text,p_data jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare u uuid:=(p_data->>'uid')::uuid; sid uuid:=(p_data->>'session')::uuid; rid uuid; req oasis_private.mfa_recovery_requests%rowtype; em text; target uuid; m text; note text; hashes jsonb; fs jsonb; outcome text; verified boolean;
begin
 if auth.role() is distinct from 'service_role' then raise exception 'Service only' using errcode='42501';end if;
 if p_action<>'finish' and not exists(select 1 from auth.sessions where id=sid and user_id=u and (not_after is null or not_after>now())) then return jsonb_build_object('ok',false,'message','Sign in again.');end if;
 select email into em from auth.users where id=u and email_confirmed_at is not null and not coalesce(is_anonymous,false);
 if em is null and p_action<>'finish' then return jsonb_build_object('ok',false,'message','Verified email required.');end if;
 -- Serialize all recovery attempts for this identity.
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(u::text,19021));
 if p_action='generate' then
  if not exists(select 1 from auth.sessions s join auth.mfa_factors f on f.id=s.factor_id and f.user_id=u and f.status='verified' join auth.mfa_amr_claims c on c.session_id=s.id and c.authentication_method='totp' and c.updated_at>now()-interval '10 minutes' where s.id=sid and s.aal='aal2') then return jsonb_build_object('ok',false,'message','Verify your authenticator again.');end if;
  hashes:=p_data->'hashes';
  if jsonb_typeof(hashes)<>'array' or jsonb_array_length(hashes)<>8 then raise exception 'Invalid code set';end if;
  delete from oasis_private.mfa_recovery_codes where user_id=u;
  insert into oasis_private.mfa_recovery_codes(user_id,code_hash) select u,value from jsonb_array_elements_text(hashes);
  insert into oasis_private.mfa_recovery_audit(actor,target,event) values(u,u,'codes_generated');
  return jsonb_build_object('ok',true);
 elsif p_action='start' then
  if not exists(select 1 from auth.mfa_amr_claims where session_id=sid and authentication_method='password' and updated_at>now()-interval '20 minutes') then return jsonb_build_object('ok',false,'message','Sign out and sign in with your password again before starting recovery.');end if;
  m:=p_data->>'mode';
  if m not in ('code','assisted') or coalesce(p_data->>'hash','')!~'^[a-f0-9]{64}$' then raise exception 'Invalid request';end if;
  if not exists(select 1 from auth.mfa_factors where user_id=u and status='verified') then return jsonb_build_object('ok',false,'message','No verified authenticator is enrolled. Sign in and set one up.');end if;
  if exists(select 1 from oasis_private.mfa_recovery_requests where user_id=u and status='resetting') then return jsonb_build_object('ok',false,'message','A reset is already being processed. Contact the church office if it does not complete.');end if;
  if exists(select 1 from oasis_private.mfa_recovery_requests where user_id=u and created_at>now()-interval '1 minute') or (select count(*) from oasis_private.mfa_recovery_requests where user_id=u and created_at>now()-interval '24 hours')>=5 then return jsonb_build_object('ok',false,'message','Too many recovery requests. Please wait before trying again.');end if;
  update oasis_private.mfa_recovery_requests set status='expired',email_hash=null where user_id=u and status='challenge';
  insert into oasis_private.mfa_recovery_requests(user_id,session_id,email,mode,email_hash) values(u,sid,em,m,p_data->>'hash') returning id into rid;
  insert into oasis_private.mfa_recovery_audit(actor,target,request_id,event) values(u,u,rid,'email_challenge_started');
  return jsonb_build_object('ok',true,'id',rid,'email',em);
 elsif p_action='confirm' then
  if not exists(select 1 from auth.mfa_amr_claims where session_id=sid and authentication_method='password' and updated_at>now()-interval '20 minutes') then return jsonb_build_object('ok',false,'message','Sign in with your password again.');end if;
  select * into req from oasis_private.mfa_recovery_requests where id=(p_data->>'id')::uuid and user_id=u and session_id=sid for update;
  if not found or req.email<>em or req.status<>'challenge' or req.expires_at<=now() or req.attempts>=5 then return jsonb_build_object('ok',false,'message','This request has expired or cannot be used. Start a new request.');end if;
  verified:=req.email_hash is not null and req.email_hash=p_data->>'hash';
  if req.mode='code' then verified:=verified and exists(select 1 from oasis_private.mfa_recovery_codes where user_id=u and code_hash=p_data->>'code_hash');end if;
  if not coalesce(verified,false) then
   update oasis_private.mfa_recovery_requests set attempts=attempts+1,status=case when attempts+1>=5 then 'expired' else status end,email_hash=case when attempts+1>=5 then null else email_hash end where id=req.id;
   insert into oasis_private.mfa_recovery_audit(actor,target,request_id,event) values(u,u,req.id,'verification_failed');
   return jsonb_build_object('ok',false,'message','The verification or recovery code is incorrect. Attempts are limited.');
  end if;
  if req.mode='assisted' then
   outcome:=case when oasis_private.recovery_protected(u) then 'provider_only' else 'pending_review' end;
   update oasis_private.mfa_recovery_requests set status=outcome,email_hash=null,expires_at=now()+interval '72 hours' where id=req.id;
   insert into oasis_private.mfa_recovery_audit(actor,target,request_id,event) values(u,u,req.id,outcome);
   if outcome='pending_review' then
    perform oasis_private.connect_notice('mfa-review-'||req.id||'-'||a.user_id,a.user_id,null,'account','Authenticator recovery awaiting review','An email-verified recovery request is awaiting independent identity review in Admin → Account recovery. Do not approve based on email alone.',true)
    from public.admin_roles a where (a.role='owner' or a.protected_owner or 'owner'=any(a.assigned_roles)) and a.user_id<>u;
   end if;
   return jsonb_build_object('ok',true,'status',outcome);
  end if;
  target:=u; rid:=req.id;
 elsif p_action in ('list','approve','deny') then
  if not oasis_private.recovery_owner(u) or not exists(select 1 from auth.sessions s join auth.mfa_factors f on f.id=s.factor_id and f.user_id=u and f.status='verified' join auth.mfa_amr_claims c on c.session_id=s.id and c.authentication_method='totp' and c.updated_at>now()-interval '10 minutes' where s.id=sid and s.aal='aal2') then return jsonb_build_object('ok',false,'message','Owner access and a current authenticator verification are required.');end if;
  if p_action='list' then
   return jsonb_build_object('ok',true,'requests',coalesce((select jsonb_agg(to_jsonb(r)) from (select id,user_id,email,mode,status,created_at,expires_at,reviewed_at,review_note,finished_at from oasis_private.mfa_recovery_requests where status not in ('challenge','expired') order by created_at desc limit 100) r),'[]'::jsonb),'audit',coalesce((select jsonb_agg(to_jsonb(a)) from (select x.occurred_at,x.event,x.request_id,coalesce(actor.email,'Removed account') as actor,coalesce(target.email,'Removed account') as target from oasis_private.mfa_recovery_audit x left join auth.users actor on actor.id=x.actor left join auth.users target on target.id=x.target order by x.id desc limit 100) a),'[]'::jsonb));
  end if;
  -- A request is never approved on the basis of email alone.
  select * into req from oasis_private.mfa_recovery_requests where id=(p_data->>'id')::uuid for update;
  note:=trim(coalesce(p_data->>'note',''));
  if not found or req.status<>'pending_review' or req.expires_at<=now() or req.user_id=u or oasis_private.recovery_protected(req.user_id) or length(note)<12 or length(note)>500 or not exists(select 1 from auth.users where id=req.user_id and email=req.email and email_confirmed_at is not null) then return jsonb_build_object('ok',false,'message','This request cannot be reviewed online. Check the identity, role, expiry and verification note.');end if;
  if p_action='deny' then
   update oasis_private.mfa_recovery_requests set status='denied',reviewed_by=u,reviewed_at=now(),review_note=note,finished_at=now() where id=req.id;
   insert into oasis_private.mfa_recovery_audit(actor,target,request_id,event) values(u,req.user_id,req.id,'denied');
   perform oasis_private.connect_notice('mfa-denied-'||req.id,req.user_id,null,'account','Authenticator recovery request declined','Your recovery request was not approved. Contact the church office if you still need help.',true);
   return jsonb_build_object('ok',true,'status','denied');
  end if;
  if coalesce(p_data->>'identity_confirmed','false')<>'true' then return jsonb_build_object('ok',false,'message','Independently verify the person’s identity first.');end if;
  target:=req.user_id; rid:=req.id;
  if not pg_catalog.pg_try_advisory_xact_lock(pg_catalog.hashtextextended(target::text,19021)) then return jsonb_build_object('ok',false,'message','Recovery is busy. Try again.');end if;
 elsif p_action='finish' then
  select * into req from oasis_private.mfa_recovery_requests where id=(p_data->>'id')::uuid and status='resetting' for update;
  if not found or not (req.user_id=u or req.reviewed_by=u) then return jsonb_build_object('ok',false,'message','Reset operation unavailable.');end if;
  outcome:=case when p_data->>'success'='true' and not exists(select 1 from auth.mfa_factors where user_id=req.user_id and status='verified') then 'completed' else 'failed' end;
  update oasis_private.mfa_recovery_requests set status=outcome,finished_at=now() where id=req.id;
  insert into oasis_private.mfa_recovery_audit(actor,target,request_id,event) values(u,req.user_id,req.id,outcome);
  if outcome='completed' then
   perform oasis_private.connect_notice('mfa-reset-'||req.id,req.user_id,null,'account','Authenticator reset completed','Your old authenticator was removed. Sign in using your password and set up a new authenticator before continuing. If you did not request this, contact the church office immediately.',true);
  end if;
  return jsonb_build_object('ok',outcome='completed','status',outcome,'email',req.email);
 else raise exception 'Unknown action';
 end if;
 -- Reserve one reset atomically; all old codes become invalid. A genuine new factor is mandatory.
 if exists(select 1 from oasis_private.mfa_recovery_requests where user_id=target and status='resetting') then return jsonb_build_object('ok',false,'message','A reset is already in progress.');end if;
 if p_action='approve' and oasis_private.recovery_protected(target) then return jsonb_build_object('ok',false,'message','Protected account: provider recovery only.');end if;
 select coalesce(jsonb_agg(id),'[]'::jsonb) into fs from auth.mfa_factors where user_id=target;
 if jsonb_array_length(fs)=0 then return jsonb_build_object('ok',false,'message','No authenticator remains; sign in again or contact the church office.');end if;
 update oasis_private.mfa_recovery_requests set status='resetting',email_hash=null,reviewed_by=case when p_action='approve' then u else null end,reviewed_at=now(),review_note=note where id=rid;
 update oasis_private.mfa_recovery_requests set status='expired',email_hash=null where user_id=target and id<>rid and status in ('challenge','pending_review');
 delete from oasis_private.mfa_recovery_codes where user_id=target;
 insert into oasis_private.mfa_recovery_lock(user_id,locked_at) values(target,now()) on conflict(user_id) do update set locked_at=excluded.locked_at;
 insert into oasis_private.mfa_recovery_audit(actor,target,request_id,event) values(u,target,rid,'reset_authorized');
 return jsonb_build_object('ok',true,'status','resetting','id',rid,'target',target,'email',req.email,'factors',fs);
end $$;
revoke all on function public.oasis_mfa_recovery_service(text,jsonb) from public,anon,authenticated;
grant execute on function public.oasis_mfa_recovery_service(text,jsonb) to service_role;
