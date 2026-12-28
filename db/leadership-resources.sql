begin;
create table oasis_private.leadership_care(
 id uuid primary key default gen_random_uuid(),
 source_type text not null check(source_type in ('manual','submission','case')),
 source_id uuid,
 category text not null check(category in ('prayer','testimony','visitation','counselling','member follow-up','welfare','other')),
 subject text not null check(length(subject) between 1 and 180),
 summary text not null check(length(summary) between 1 and 6000),
 status text not null default 'new' check(status in ('new','assigned','in progress','completed','closed')),
 due_date date,
 archived boolean not null default false,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 check((source_type='manual' and source_id is null) or (source_type<>'manual' and source_id is not null)),
 unique(source_type,source_id)
);
create table oasis_private.leadership_care_assignments(
 case_id uuid not null references oasis_private.leadership_care(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 status text not null default 'new' check(status in ('new','acknowledged','in progress','completed')),
 note text not null default '' check(length(note)<=2000),
 updated_at timestamptz not null default now(),
 primary key(case_id,user_id)
);
create index leadership_care_assignments_user_idx on oasis_private.leadership_care_assignments(user_id);
create table oasis_private.leadership_documents(
 id uuid primary key default gen_random_uuid(),
 title text not null check(length(title) between 1 and 180),
 category text not null check(category in ('Manual','Policy','Meeting minutes','Official document','Other')),
 description text not null default '' check(length(description)<=1000),
 filename text not null check(length(filename) between 1 and 180),
 mime text not null,
 file_size bigint not null check(file_size between 1 and 6291456),
 ready boolean not null default false,
 archived boolean not null default false,
 created_at timestamptz not null default now()
);
create table oasis_private.leadership_document_grants(
 document_id uuid not null references oasis_private.leadership_documents(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 primary key(document_id,user_id)
);
create index leadership_document_grants_user_idx on oasis_private.leadership_document_grants(user_id);
do $$ declare t text; begin
 foreach t in array array['leadership_care','leadership_care_assignments','leadership_documents','leadership_document_grants'] loop
 execute format('alter table oasis_private.%I enable row level security',t);
 execute format('revoke all on table oasis_private.%I from public,anon,authenticated',t);
 execute format('create trigger ops_activity after insert or update or delete on oasis_private.%I for each row execute function oasis_private.ops_audit_change()',t);
 end loop;
end $$;
-- Authorisation is rechecked for every request, including file downloads.
-- Existing verified staff or an approved linked, active Church Leadership member can be selected.
create function oasis_private.leadership_eligible(p_user uuid) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from auth.users u where u.id=p_user and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false) and (
 exists(select 1 from public.admin_roles a where a.user_id=u.id)
 or exists(select 1 from oasis_private.portal_accounts p join oasis_private.ops_units m on m.member_id=p.member_id where p.user_id=u.id and p.state='approved' and m.unit_slug='church-leadership' and m.status='active')
 ))
$$;
revoke all on function oasis_private.leadership_eligible(uuid) from public,anon,authenticated;
create function oasis_private.leadership_session() returns boolean language sql stable security definer set search_path='' as $$
 select coalesce(auth.uid() is not null and auth.jwt()->>'aal'='aal2' and oasis_private.leadership_eligible(auth.uid()) and exists(select 1 from auth.mfa_factors f where f.user_id=auth.uid() and f.status='verified'),false)
$$;
revoke all on function oasis_private.leadership_session() from public,anon,authenticated;
create function oasis_private.leadership_doc_allowed(p_name text,p_write boolean) returns boolean language sql stable security definer set search_path='' as $$
 select coalesce(oasis_private.leadership_session() and exists(
 select 1 from oasis_private.leadership_documents d where d.id::text=p_name and not d.archived and
 (case when p_write then oasis_private.my_role()='owner' and not d.ready
 else (oasis_private.my_role()='owner' or (d.ready and exists(select 1 from oasis_private.leadership_document_grants a where a.document_id=d.id and a.user_id=auth.uid()))) end)
 ),false)
$$;
revoke all on function oasis_private.leadership_doc_allowed(text,boolean) from public,anon,authenticated;
grant execute on function oasis_private.leadership_doc_allowed(text,boolean) to authenticated;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
 values('leadership-documents','leadership-documents',false,6291456,array['application/pdf','application/vnd.openxmlformats-officedocument.wordprocessingml.document','application/vnd.openxmlformats-officedocument.spreadsheetml.sheet','application/vnd.openxmlformats-officedocument.presentationml.presentation','text/plain']);
-- Restrictive guard protects the private bucket even if a separate broad legacy policy exists.
create policy leadership_doc_read on storage.objects for select to authenticated using(bucket_id='leadership-documents' and oasis_private.leadership_doc_allowed(name,false));
create policy leadership_doc_read_guard on storage.objects as restrictive for select to authenticated using(bucket_id<>'leadership-documents' or oasis_private.leadership_doc_allowed(name,false));
create policy leadership_doc_insert on storage.objects for insert to authenticated with check(bucket_id='leadership-documents' and oasis_private.leadership_doc_allowed(name,true));
create policy leadership_doc_insert_guard on storage.objects as restrictive for insert to authenticated with check(bucket_id<>'leadership-documents' or oasis_private.leadership_doc_allowed(name,true));
create policy leadership_doc_anon_guard on storage.objects as restrictive for all to anon using(bucket_id<>'leadership-documents') with check(bucket_id<>'leadership-documents');
create policy leadership_doc_update_guard on storage.objects as restrictive for update to authenticated using(bucket_id<>'leadership-documents') with check(bucket_id<>'leadership-documents');
create policy leadership_doc_delete_guard on storage.objects as restrictive for delete to authenticated using(bucket_id<>'leadership-documents');
create function oasis_private.leadership_resources(a text,p jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); owner boolean; v_id uuid; v_source uuid; v_source_type text; chosen uuid[]; n bigint; result jsonb;
begin
 if u is null or not oasis_private.leadership_eligible(u) then
  if a='availability' then return '{"eligible":false,"secure":false,"owner":false}'::jsonb; end if;
  raise exception 'Leadership access is not available' using errcode='42501';
 end if;
 owner:=coalesce(oasis_private.my_role()='owner',false);
 if a='availability' then return jsonb_build_object('eligible',true,'secure',oasis_private.leadership_session(),'owner',owner); end if;
 if not oasis_private.leadership_session() then raise exception 'Set up and verify your authenticator before opening private leadership records' using errcode='42501'; end if;
 if a='inbox' then
  return jsonb_build_object('care',coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (
   select c.id,c.category,c.subject,c.summary,c.status as case_status,c.due_date,c.created_at,z.status,z.note from oasis_private.leadership_care c join oasis_private.leadership_care_assignments z on z.case_id=c.id where z.user_id=u and not c.archived order by c.created_at desc limit 300) x),'[]'::jsonb),
   'documents',coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (
   select d.id,d.title,d.category,d.description,d.filename,d.file_size,d.created_at from oasis_private.leadership_documents d join oasis_private.leadership_document_grants z on z.document_id=d.id where z.user_id=u and d.ready and not d.archived order by d.created_at desc limit 300) x),'[]'::jsonb));
 elsif a='respond' then
  update oasis_private.leadership_care_assignments z set status=p->>'status',note=coalesce(p->>'note',''),updated_at=now() where z.case_id=(p->>'id')::uuid and z.user_id=u and exists(select 1 from oasis_private.leadership_care c where c.id=z.case_id and not c.archived and c.status not in ('closed','completed'));
  if not found then raise exception 'This case is no longer open or assigned to you'; end if;
  return '{"ok":true}'::jsonb;
 end if;
 if not owner then raise exception 'Full-access administrator required' using errcode='42501'; end if;
 if a='manage' then
  return jsonb_build_object('leaders',coalesce((select jsonb_agg(jsonb_build_object('id',x.id,'name',coalesce(nullif(m.full_name,''),nullif(q.display_name,''),x.email),'email',x.email,'role',coalesce(r.role,'Church Leadership')) order by coalesce(m.full_name,q.display_name,x.email)) from auth.users x left join oasis_private.portal_accounts q on q.user_id=x.id left join public.members m on m.id=q.member_id left join public.admin_roles r on r.user_id=x.id where oasis_private.leadership_eligible(x.id)),'[]'::jsonb),
  'care',coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select c.*,coalesce((select jsonb_agg(jsonb_build_object('id',z.user_id,'status',z.status,'note',z.note,'updated_at',z.updated_at)) from oasis_private.leadership_care_assignments z where z.case_id=c.id),'[]'::jsonb) assignments from oasis_private.leadership_care c order by c.created_at desc limit 500) x),'[]'::jsonb),
  'documents',coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select d.*,coalesce((select jsonb_agg(z.user_id) from oasis_private.leadership_document_grants z where z.document_id=d.id),'[]'::jsonb) grants from oasis_private.leadership_documents d order by d.created_at desc limit 500) x),'[]'::jsonb),
  'sources',coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select s.id,'submission'::text as source_type,s.category,coalesce(nullif(s.data->>'full_name',''),'Anonymous') name,s.data->>'message' summary,s.created_at from public.submissions s where s.category in ('prayer','testimony') and s.status<>'archived' union all select c.id,'case',case when c.category='pastoral visit' then 'visitation' else c.category end,c.display_name,c.request,c.created_at from oasis_private.ops_care c order by created_at desc limit 300) x),'[]'::jsonb),
  'reserved_bytes',(select coalesce(sum(d.file_size),0) from oasis_private.leadership_documents d));
 end if;
 if a in ('save_care','doc_prepare','doc_grants') then
  select coalesce(array_agg(distinct x::uuid),'{}'::uuid[]) into chosen from jsonb_array_elements_text(coalesce(p->'recipients','[]'::jsonb)) x;
  if cardinality(chosen)>100 or exists(select 1 from unnest(chosen) x where not oasis_private.leadership_eligible(x)) then raise exception 'One or more recipients are not eligible for leadership access'; end if;
 end if;
 if a='save_care' then
  v_id:=nullif(p->>'id','')::uuid; v_source:=nullif(p->>'source_id','')::uuid; v_source_type:=coalesce(p->>'source_type','manual');
  if v_id is null then
   if v_source_type='submission' and not exists(select 1 from public.submissions s where s.id=v_source and s.category in ('prayer','testimony') and s.status<>'archived') then raise exception 'Source form is not available'; end if;
   if v_source_type='case' and not exists(select 1 from oasis_private.ops_care c where c.id=v_source) then raise exception 'Source case is not available'; end if;
   insert into oasis_private.leadership_care(source_type,source_id,category,subject,summary,status,due_date) values(v_source_type,v_source,p->>'category',trim(p->>'subject'),trim(p->>'summary'),p->>'status',nullif(p->>'due_date','')::date) returning leadership_care.id into v_id;
  else
   update oasis_private.leadership_care c set category=p->>'category',subject=trim(p->>'subject'),summary=trim(p->>'summary'),status=p->>'status',due_date=nullif(p->>'due_date','')::date,updated_at=now() where c.id=v_id and not c.archived;
   if not found then raise exception 'Case not found or archived'; end if;
  end if;
  delete from oasis_private.leadership_care_assignments z where z.case_id=v_id and not(z.user_id=any(chosen));
  insert into oasis_private.leadership_care_assignments(case_id,user_id) select v_id,x from unnest(chosen) x on conflict do nothing;
  return jsonb_build_object('id',v_id);
 elsif a='archive_care' then
  update oasis_private.leadership_care c set archived=true,updated_at=now() where c.id=(p->>'id')::uuid;
  return '{"ok":true}'::jsonb;
 elsif a='doc_prepare' then
  n:=(p->>'file_size')::bigint;
  if n is null or n<1 or n>6291456 or not coalesce(p->>'mime' in ('application/pdf','application/vnd.openxmlformats-officedocument.wordprocessingml.document','application/vnd.openxmlformats-officedocument.spreadsheetml.sheet','application/vnd.openxmlformats-officedocument.presentationml.presentation','text/plain'),false) then raise exception 'Unsupported file type or size'; end if;
  perform pg_advisory_xact_lock(81802274);
  if (select coalesce(sum(d.file_size),0)+n>104857600 or count(*)>=500 from oasis_private.leadership_documents d) then raise exception 'Document centre storage allowance reached. Contact the administrator.'; end if;
  insert into oasis_private.leadership_documents(title,category,description,filename,mime,file_size) values(trim(p->>'title'),p->>'category',coalesce(p->>'description',''),p->>'filename',p->>'mime',n) returning leadership_documents.id into v_id;
  insert into oasis_private.leadership_document_grants(document_id,user_id) select v_id,x from unnest(chosen) x;
  return jsonb_build_object('id',v_id);
 elsif a='doc_confirm' then
  v_id:=(p->>'id')::uuid;
  update oasis_private.leadership_documents d set ready=true where d.id=v_id and not d.archived and exists(select 1 from storage.objects o where o.bucket_id='leadership-documents' and o.name=d.id::text and (o.metadata->>'size')::bigint=d.file_size);
  if not found then raise exception 'Upload has not been verified; file is not shared'; end if;
  return '{"ok":true}'::jsonb;
 elsif a='doc_grants' then
  v_id:=(p->>'id')::uuid;
  if not exists(select 1 from oasis_private.leadership_documents d where d.id=v_id and not d.archived) then raise exception 'Document not found or archived'; end if;
  delete from oasis_private.leadership_document_grants z where z.document_id=v_id;
  insert into oasis_private.leadership_document_grants(document_id,user_id) select v_id,x from unnest(chosen) x;
  return '{"ok":true}'::jsonb;
 elsif a='doc_archive' then
  update oasis_private.leadership_documents d set archived=true where d.id=(p->>'id')::uuid;
  return '{"ok":true}'::jsonb;
 end if;
 raise exception 'Unsupported leadership action';
end $$;
revoke all on function oasis_private.leadership_resources(text,jsonb) from public,anon,authenticated;
grant execute on function oasis_private.leadership_resources(text,jsonb) to authenticated;
create function public.oasis_leadership_resources(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$ select oasis_private.leadership_resources(p_action,p_data) $$;
revoke all on function public.oasis_leadership_resources(text,jsonb) from public,anon,authenticated;
grant execute on function public.oasis_leadership_resources(text,jsonb) to authenticated;
commit;
