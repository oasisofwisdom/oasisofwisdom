begin;
do $test$
declare u uuid:=gen_random_uuid(); v uuid:=gen_random_uuid(); sess uuid:=gen_random_uuid(); other_sess uuid:=gen_random_uuid(); expired uuid:=gen_random_uuid(); r jsonb; original_count bigint;
begin
  select count(*) into original_count from public.admin_roles;
  if has_function_privilege('anon','public.oasis_mfa_recovery_context()','EXECUTE') or has_function_privilege('anon','oasis_private.oasis_mfa_recovery_context()','EXECUTE') or has_function_privilege('authenticated','public.oasis_mfa_recovery_service(text,jsonb)','EXECUTE') then raise exception 'Unwanted recovery privilege'; end if;
  if (select prosecdef from pg_proc where oid='public.oasis_mfa_recovery_context()'::regprocedure) then raise exception 'Public wrapper uses definer rights'; end if;
  insert into auth.users(id,email,email_confirmed_at,created_at,updated_at,aud,role)
  values(u,'oasis-maintenance-'||u||'@example.invalid',now(),now(),now(),'authenticated','authenticated'),
        (v,'oasis-maintenance-'||v||'@example.invalid',now(),now(),now(),'authenticated','authenticated');
  insert into auth.sessions(id,user_id,created_at,updated_at,aal,not_after)
  values(sess,u,now(),now(),'aal1',now()+interval '1 day'),(other_sess,v,now(),now(),'aal1',now()+interval '1 day'),(expired,u,now(),now(),'aal1',now()-interval '1 day');
  perform set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',u,'session_id',sess,'aal','aal1')::text,true);
  execute 'set local role authenticated';
  r:=public.oasis_mfa_recovery_context();
  if r->>'uid'<>u::text or r->>'session'<>sess::text or (r->>'aal2')::boolean or (r->>'owner')::boolean then raise exception 'Incorrect caller scope'; end if;
  perform set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',u,'session_id',other_sess,'aal','aal1')::text,true);
  begin perform public.oasis_mfa_recovery_context(); raise exception 'Foreign session accepted'; exception when insufficient_privilege then null; end;
  perform set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',u,'session_id',expired,'aal','aal1')::text,true);
  begin perform public.oasis_mfa_recovery_context(); raise exception 'Expired session accepted'; exception when insufficient_privilege then null; end;
  execute 'reset role';
  -- Explicitly validate arbitrary multi-workspace and owner-only compulsory MFA.
  insert into public.admin_roles(user_id,role,assigned_roles) values(u,'records',array['records','library']);
  perform set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',u,'session_id',sess,'aal','aal1')::text,true);
  execute 'set local role authenticated';
  r:=public.oasis_staff_workspaces('library');
  if r->>'active_role'<>'library' or not (r->'roles' ? 'records') then raise exception 'Multi-role workspace switching failed'; end if;
  begin perform public.oasis_staff_workspaces('owner');raise exception 'Unassigned workspace accepted';exception when insufficient_privilege then null;end;
  execute 'reset role';
  if oasis_private.staff_mfa_required('records') or oasis_private.staff_mfa_required('editor') or not oasis_private.staff_mfa_required('owner') then raise exception 'Wrong MFA role requirement'; end if;
end $test$;

rollback;
