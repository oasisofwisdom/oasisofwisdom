do $test$
declare ownerid uuid; uid1 uuid; uid2 uuid; doc uuid; payload jsonb; result jsonb; ts text; fakeid text:='SYNTHETIC_DRIVE_FILE_VALIDATION';
begin
 select user_id into ownerid from public.admin_roles where role='owner' limit 1;
 select q.user_id into uid1 from oasis_private.portal_accounts q join auth.users u on u.id=q.user_id where q.state='approved' and u.email_confirmed_at is not null and not exists(select 1 from public.admin_roles r where r.user_id=q.user_id) and not exists(select 1 from auth.mfa_factors f where f.user_id=q.user_id and f.status='verified') limit 1;
 select q.user_id into uid2 from oasis_private.portal_accounts q join auth.users u on u.id=q.user_id where q.state='approved' and u.email_confirmed_at is not null and q.user_id<>uid1 and not exists(select 1 from public.admin_roles r where r.user_id=q.user_id) and not exists(select 1 from auth.mfa_factors f where f.user_id=q.user_id and f.status='verified') limit 1;
 if ownerid is null or uid1 is null or uid2 is null then raise exception 'Missing eligible accounts for verification';end if;
 begin
  perform set_config('request.jwt.claim.sub',ownerid::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',ownerid,'role','authenticated','aal','aal2')::text,true);
  payload:=jsonb_build_object('title','Synthetic library verification','author','Test minister','category','Sermon notes','drive_id',fakeid,'page_count',20,'state','draft');
  result:=oasis_private.library_dispatch('admin_save',payload);doc:=(result->>'id')::uuid;
  if exists(select 1 from jsonb_array_elements(oasis_private.library_catalog()) x where x->>'id'=doc::text) then raise exception 'Draft was publicly visible';end if;
  select updated_at::text into ts from oasis_private.library_publications where id=doc;
  begin
   perform oasis_private.library_dispatch('admin_save',payload||jsonb_build_object('id',doc,'expected_updated_at',ts,'state','published'));
   raise exception using errcode='ZX002',message='Publish did not require confirmation';
  exception when raise_exception then if sqlerrm<>'Confirm this PDF is approved for public reading and downloading' then raise;end if;end;
  perform oasis_private.library_dispatch('admin_save',payload||jsonb_build_object('id',doc,'expected_updated_at',ts,'state','published','confirmed',true));
  if not exists(select 1 from jsonb_array_elements(oasis_private.library_catalog()) x where x->>'id'=doc::text) then raise exception 'Published item missing';end if;
  perform set_config('request.jwt.claim.sub',uid1::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',uid1,'role','authenticated','aal','aal1')::text,true);
  begin perform oasis_private.library_dispatch('admin_list','{}');raise exception using errcode='ZX003',message='Ordinary member could administer';exception when insufficient_privilege then null;end;
  perform oasis_private.library_dispatch('save',jsonb_build_object('id',doc));
  perform oasis_private.library_dispatch('opened',jsonb_build_object('id',doc));
  perform oasis_private.library_dispatch('progress',jsonb_build_object('id',doc,'page',7,'state','reading'));
  result:=oasis_private.library_dispatch('saved','{}');
  if not exists(select 1 from jsonb_array_elements(result) x where x->>'id'=doc::text and x->>'last_page'='7' and x->>'reading_state'='reading') then raise exception 'Reading progress not saved';end if;
  begin perform oasis_private.library_dispatch('progress',jsonb_build_object('id',doc,'page',30));raise exception using errcode='ZX004',message='Out of range page accepted';exception when raise_exception then if sqlerrm<>'Page number is out of range' then raise;end if;end;
  perform set_config('request.jwt.claim.sub',uid2::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',uid2,'role','authenticated','aal','aal1')::text,true);
  result:=oasis_private.library_dispatch('saved','{}');if exists(select 1 from jsonb_array_elements(result) x where x->>'id'=doc::text) then raise exception 'Other member reading record exposed';end if;
  perform set_config('request.jwt.claim.sub',ownerid::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',ownerid,'role','authenticated','aal','aal2')::text,true);
  perform oasis_private.library_dispatch('archive',jsonb_build_object('id',doc));
  if exists(select 1 from jsonb_array_elements(oasis_private.library_catalog()) x where x->>'id'=doc::text) then raise exception 'Archived item public';end if;
  raise exception using errcode='ZX001',message='Rollback all synthetic library data';
 exception when sqlstate 'ZX001' then null;end;
 if exists(select 1 from oasis_private.library_publications where drive_id=fakeid) then raise exception 'Test records persisted';end if;
end $test$;