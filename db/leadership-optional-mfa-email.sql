-- Keep leadership recipient access verified and assignment-scoped. Optional MFA remains enforced if enabled.
-- Full-access administrators and staff continue to satisfy their existing role-specific MFA policy.
alter table oasis_private.leadership_care add column if not exists email_reviewed_message boolean not null default false;
alter table oasis_private.connect_notices add column if not exists leadership_case_id uuid;
alter table oasis_private.connect_notices add column if not exists leadership_email_summary_hash text;
CREATE OR REPLACE FUNCTION oasis_private.leadership_session()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select coalesce(auth.uid() is not null and oasis_private.leadership_eligible(auth.uid()) and oasis_private.mfa_ok()
  and (not exists(select 1 from public.admin_roles r where r.user_id=auth.uid()) or oasis_private.my_role() is not null),false)
$function$;

CREATE OR REPLACE FUNCTION oasis_private.leadership_resources(a text, p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); owner boolean; v_id uuid; v_source uuid; v_source_type text; chosen uuid[]; n bigint; result jsonb;
begin
 if u is null or not oasis_private.leadership_eligible(u) then
  if a='availability' then return '{"eligible":false,"secure":false,"owner":false}'::jsonb; end if;
  raise exception 'Leadership access is not available' using errcode='42501';
 end if;
 owner:=coalesce(oasis_private.my_role()='owner',false);
 if a='availability' then return jsonb_build_object('eligible',true,'secure',oasis_private.leadership_session(),'owner',owner); end if;
 if not oasis_private.leadership_session() then raise exception 'Complete the required account security verification before opening private leadership records' using errcode='42501'; end if;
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
   insert into oasis_private.leadership_care(source_type,source_id,category,subject,summary,status,due_date,email_reviewed_message) values(v_source_type,v_source,p->>'category',trim(p->>'subject'),trim(p->>'summary'),p->>'status',nullif(p->>'due_date','')::date,coalesce(p->>'email_reviewed_message'='true',false)) returning leadership_care.id into v_id;
  else
   update oasis_private.leadership_care c set category=p->>'category',subject=trim(p->>'subject'),summary=trim(p->>'summary'),status=p->>'status',due_date=nullif(p->>'due_date','')::date,email_reviewed_message=coalesce(p->>'email_reviewed_message'='true',false),updated_at=now() where c.id=v_id and not c.archived;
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
end $function$;

CREATE OR REPLACE FUNCTION oasis_private.leadership_share_notice()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare recipient uuid; item uuid; k text; care oasis_private.leadership_care%rowtype;
begin
 if tg_table_name='leadership_care_assignments' then
  select * into care from oasis_private.leadership_care c where c.id=new.case_id and not c.archived;
  if not found or not oasis_private.leadership_eligible(new.user_id) then return new; end if;
  -- Generic notice is safe for inbox and push. The mail worker may append a
  -- reviewed message only when the administrator explicitly allows it.
  insert into oasis_private.connect_notices(key,user_id,kind,title,body,email_state,leadership_case_id,leadership_email_summary_hash)
  values('leadership:care:'||new.case_id::text||':'||new.user_id::text||':'||txid_current(),new.user_id,'account','Private leadership update',
   'A pastoral assignment has been shared with you. Sign in and open Private leadership inbox to review it.','queued',new.case_id,
   case when care.email_reviewed_message then encode(sha256(convert_to(care.summary,'UTF8')),'hex') end)
  on conflict(key) do nothing;
  return new;
 elsif tg_table_name='leadership_document_grants' then
  if not exists(select 1 from oasis_private.leadership_documents d where d.id=new.document_id and d.ready and not d.archived) then return new; end if;
  recipient:=new.user_id; item:=new.document_id; k:='document';
 elsif tg_table_name='leadership_documents' then
  if not new.ready or old.ready or new.archived then return new;end if;
  for recipient in select dg.user_id from oasis_private.leadership_document_grants dg where dg.document_id=new.id loop
   if oasis_private.leadership_eligible(recipient) then
    perform oasis_private.connect_notice('leadership:document:'||new.id::text||':'||recipient::text,recipient,null,'account','Private leadership update','A private item has been shared with you. Sign in and open Private leadership inbox to review it.',false);
   end if;
  end loop;
  return new;
 else return new;
 end if;
 if oasis_private.leadership_eligible(recipient) then
  perform oasis_private.connect_notice('leadership:'||k||':'||item::text||':'||recipient::text,recipient,null,'account','Private leadership update','A private item has been shared with you. Sign in and open Private leadership inbox to review it.',false);
 end if;
 return new;
end $function$;

CREATE OR REPLACE FUNCTION oasis_private.connect_claim(worker text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare cfg oasis_private.connect_settings%rowtype; slots integer; outbox jsonb;
begin
 select * into cfg from oasis_private.connect_settings for update;
 if worker is null or worker<>cfg.worker_token then raise exception 'Worker denied' using errcode='42501';end if;
 -- Reclaim interrupted leases; Resend idempotency key is stable for every notice.
 update oasis_private.connect_notices set email_state=case when tries>=3 then 'failed' else 'queued' end
 where email_state='sending' and last_attempt_at<now()-interval '15 minutes';
 slots:=least(8,60-(select count(*) from oasis_private.connect_attempts where attempted_at>=date_trunc('day',now())),1800-(select count(*) from oasis_private.connect_attempts where attempted_at>=date_trunc('month',now())));
 if slots<=0 then return '[]';end if;
 -- Skip revoked opt-ins/links, but retain in-app notices.
 update oasis_private.connect_notices n set email_state='skipped' where n.email_state='queued' and
 ((n.kind in ('birthday','programme') or (n.kind='bbc' and n.key like 'bbc-reminder:%')) and not exists(
  select 1 from oasis_private.portal_accounts a join oasis_private.connect_preferences f on f.user_id=a.user_id where a.user_id=n.user_id and a.state<>'declined' and a.contact_opt_in
  and case n.kind when 'birthday' then f.birthdays when 'programme' then f.programmes else f.bbc end
 )) or (n.email_state='queued' and n.kind='welcome' and not exists(select 1 from public.submissions s where s.id=n.visitor_id and s.data->>'follow_up'='Yes'));
 update oasis_private.connect_notices n set email_state='skipped' where n.kind='manual' and n.email_state='queued' and n.due_at<=now() and not oasis_private.manual_recipient_ok(n.user_id,n.manual_member_id);
 -- An email must still be authorised at delivery time.
 update oasis_private.connect_notices n set email_state='skipped' where n.email_state='queued' and n.leadership_case_id is not null and not (
    oasis_private.leadership_eligible(n.user_id) and exists(select 1 from oasis_private.leadership_care c join oasis_private.leadership_care_assignments a on a.case_id=c.id where c.id=n.leadership_case_id and not c.archived and a.user_id=n.user_id)
 );
 with picked as (
  select n.id,coalesce(a.email,s.data->>'email') recipient from oasis_private.connect_notices n
  left join auth.users a on a.id=n.user_id and a.email_confirmed_at is not null
  left join public.submissions s on s.id=n.visitor_id
  where n.email_state='queued' and n.due_at<=now() and n.due_at>=now()-interval '48 hours' and (cfg.email_enabled or n.kind='test') and n.tries<3
    and (n.leadership_case_id is null or (oasis_private.leadership_eligible(n.user_id) and exists(select 1 from oasis_private.leadership_care c join oasis_private.leadership_care_assignments la on la.case_id=c.id where c.id=n.leadership_case_id and not c.archived and la.user_id=n.user_id)))
    and coalesce(a.email,s.data->>'email','') ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
  order by case when n.kind='test' then 0 else 1 end,n.created_at limit slots for update of n skip locked
 ), claimed as (
  update oasis_private.connect_notices n set email_state='sending',tries=n.tries+1,last_attempt_at=now() from picked p where n.id=p.id
  returning n.id,n.title,coalesce(
   (select n.body||E'\n\nReviewed message:\n'||c.summary from oasis_private.leadership_care c join oasis_private.leadership_care_assignments a on a.case_id=c.id
    where c.id=n.leadership_case_id and not c.archived and a.user_id=n.user_id and oasis_private.leadership_eligible(n.user_id)
      and n.leadership_email_summary_hash=encode(sha256(convert_to(c.summary,'UTF8')),'hex')),n.body) as body,n.tries,p.recipient
 ), ledger as (insert into oasis_private.connect_attempts(notice_id) select id from claimed returning id)
 select coalesce(jsonb_agg(to_jsonb(c)),'[]') into outbox from claimed c;
 return outbox;
end $function$;
