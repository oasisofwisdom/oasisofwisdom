-- Supervised database regression test: all synthetic writes and mail claims are rolled back. No external email is sent.
do $verify$
declare lead uuid; admin uuid; cid uuid; notice_id uuid; ids uuid[]:='{}'; i integer; payload jsonb; n oasis_private.connect_notices%rowtype; summary_text text:='Synthetic reviewed message -- verification only'; worker_token_local text; got jsonb; remaining integer; test_message text;
begin
 select u.id into lead from auth.users u where oasis_private.leadership_eligible(u.id) and not exists(select 1 from public.admin_roles a where a.user_id=u.id) and not exists(select 1 from auth.mfa_factors f where f.user_id=u.id and f.status='verified') limit 1;
 if lead is null then raise exception 'No eligible ordinary leader for verification';end if;
 select r.user_id into admin from public.admin_roles r where r.role='owner' limit 1;
 if admin is null then raise exception 'No administrator for verification';end if;
 perform set_config('request.jwt.claim.sub',lead::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',lead,'aal','aal1','role','authenticated')::text,true);
 if not oasis_private.leadership_session() then raise exception 'Ordinary leader denied at aal1';end if;
 payload:=oasis_private.leadership_resources('availability','{}');
 if payload->>'secure'<>'true' or payload->>'owner'<>'false' then raise exception 'Incorrect leader scope';end if;
 begin
  perform oasis_private.leadership_resources('manage','{}');
  raise exception using errcode='ZX002',message='Leader unexpectedly has manage permission';
 exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',admin::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',admin,'aal','aal1','role','authenticated')::text,true);
 if oasis_private.leadership_session() then raise exception 'Owner unexpectedly bypasses MFA';end if;
 -- No synthetic assignment, notice, audit trail or claim can survive this subtransaction.
 begin
  for i in 1..4 loop
   insert into oasis_private.leadership_care(source_type,category,subject,summary,status,email_reviewed_message) values('manual','prayer','Synthetic leadership check',summary_text,'assigned',i<>1) returning id into cid;
   insert into oasis_private.leadership_care_assignments(case_id,user_id) values(cid,lead);
   select * into n from oasis_private.connect_notices where leadership_case_id=cid and user_id=lead;
   if not found or n.email_state<>'queued' or n.body like '%'||summary_text||'%' then raise exception 'Email queue or notification privacy failed';end if;
   if (i=1 and n.leadership_email_summary_hash is not null) or (i<>1 and n.leadership_email_summary_hash is distinct from encode(sha256(convert_to(summary_text,'UTF8')),'hex')) then raise exception 'Explicit reviewed message choice failed';end if;
   ids:=array_append(ids,n.id);
   if i=3 then delete from oasis_private.leadership_care_assignments where case_id=cid and user_id=lead;
   elsif i=4 then update oasis_private.leadership_care set summary='Changed since assignment' where id=cid;end if;
  end loop;
  select least(8,60-(select count(*) from oasis_private.connect_attempts where attempted_at>=date_trunc('day',now())),1800-(select count(*) from oasis_private.connect_attempts where attempted_at>=date_trunc('month',now()))) - (select count(*) from oasis_private.connect_notices where email_state='queued' and not(id=any(ids))) into remaining;
  if remaining<3 then raise exception 'Insufficient empty email queue capacity for isolated verification';end if;
  select worker_token into worker_token_local from oasis_private.connect_settings;
  got:=oasis_private.connect_claim(worker_token_local);
  if not exists(select 1 from jsonb_array_elements(got) j where j->>'id'=ids[1]::text and j->>'body' not like '%'||summary_text||'%') then raise exception 'Generic delivery failed';end if;
  if not exists(select 1 from jsonb_array_elements(got) j where j->>'id'=ids[2]::text and j->>'body' like '%'||summary_text||'%') then raise exception 'Reviewed message delivery failed';end if;
  if exists(select 1 from jsonb_array_elements(got) j where j->>'id'=ids[3]::text) or not exists(select 1 from oasis_private.connect_notices where id=ids[3] and email_state='skipped') then raise exception 'Revoked assignment not skipped';end if;
  if not exists(select 1 from jsonb_array_elements(got) j where j->>'id'=ids[4]::text and j->>'body' not like '%'||summary_text||'%' and j->>'body' not like '%Changed since assignment%') then raise exception 'Stale email detail not suppressed';end if;
  raise exception using errcode='ZX001',message='Rollback all synthetic verification data';
 exception when sqlstate 'ZX001' then null;end;
 if exists(select 1 from oasis_private.connect_notices where id=any(ids)) then raise exception 'Synthetic email persisted';end if;
end $verify$;
