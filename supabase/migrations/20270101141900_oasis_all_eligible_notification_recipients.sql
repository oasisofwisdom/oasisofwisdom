CREATE OR REPLACE FUNCTION oasis_private.manual_message(action text, p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); r text:=oasis_private.my_role(); ids uuid[]; batch uuid; notify boolean; mail boolean; preview boolean; enabled boolean; title text; msg text; n integer; account_count bigint; result jsonb; rec record; scheduled timestamptz;
begin
 if u is null or coalesce(r,'') not in ('owner','communications') or not oasis_private.mfa_ok() then raise exception 'Membership communications access required' using errcode='42501';end if;
 if p is null or jsonb_typeof(p)<>'object' then raise exception 'Invalid request';end if;
 select count(*) into account_count from oasis_private.portal_accounts;
 if length(p::text)>18000+(case when action in ('preview','send') then 45*(account_count+200) else 0 end) then raise exception 'Invalid request';end if;
 select email_enabled into enabled from oasis_private.connect_settings;
 if action='recipients' then
  return jsonb_build_object('email_enabled',enabled,'recipients',coalesce((select jsonb_agg(to_jsonb(x) order by x.name) from (
   select m.id member_id,a.user_id,m.full_name name,coalesce(a.display_name,'') account_name,coalesce(oasis_private.manual_recipient_ok(a.user_id,m.id),false) eligible,coalesce(a.contact_opt_in,false) consent,coalesce(a.state,'no_account') state,(exists(select 1 from oasis_private.connect_push_devices d where d.user_id=a.user_id and d.enabled) or exists(select 1 from oasis_private.native_push_devices d where d.user_id=a.user_id and d.enabled and d.invalidated_at is null)) device,case when r='owner' and a.user_id is not null then au.email else null end email, coalesce((select array_agg(distinct c.title order by c.title) from oasis_private.ops_units ou join public.content c on c.kind='ministry' and c.slug=ou.unit_slug where ou.member_id=m.id and ou.status='active'),'{}'::text[]) departments
   from public.members m left join oasis_private.portal_accounts a on a.member_id=m.id left join auth.users au on au.id=a.user_id where r='owner' or coalesce(oasis_private.manual_recipient_ok(a.user_id,m.id),false)
   union all select null,a.user_id,a.display_name,a.display_name,oasis_private.manual_recipient_ok(a.user_id,null),a.contact_opt_in,a.state,(exists(select 1 from oasis_private.connect_push_devices d where d.user_id=a.user_id and d.enabled) or exists(select 1 from oasis_private.native_push_devices d where d.user_id=a.user_id and d.enabled and d.invalidated_at is null)),case when r='owner' then au.email else null end,'{}'::text[] from oasis_private.portal_accounts a join auth.users au on au.id=a.user_id where a.member_id is null and a.state='approved' and (r='owner' or oasis_private.manual_recipient_ok(a.user_id,null))
  ) x),'[]'::jsonb));
 elsif action='history' then
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select manual_batch batch,min(n.title) title,min(n.created_at) created_at,min(n.due_at) due_at,bool_and(n.manual_cancelled_at is not null) cancelled,count(*) recipients,count(*) filter(where inbox_enabled) inbox_count,count(*) filter(where email_state='sent') email_sent,count(*) filter(where email_state in ('queued','sending')) email_queued,count(*) filter(where email_state in ('failed','skipped')) email_failed,count(*) filter(where email_state<>'not_requested') email_requested,count(*) filter(where exists(select 1 from oasis_private.connect_push_queue q where q.notice_id=n.id and q.state='sent')) push_sent,count(*) filter(where exists(select 1 from oasis_private.connect_push_queue q where q.notice_id=n.id and q.state in ('queued','sending'))) push_queued,count(*) filter(where exists(select 1 from oasis_private.connect_push_queue q where q.notice_id=n.id and q.state in ('skipped','failed')) and not exists(select 1 from oasis_private.connect_push_queue q where q.notice_id=n.id and q.state='sent')) push_failed,count(*) filter(where exists(select 1 from oasis_private.native_push_queue q where q.notice_id=n.id and q.state='sent')) native_sent,count(*) filter(where exists(select 1 from oasis_private.native_push_queue q where q.notice_id=n.id and q.state in ('queued','sending'))) native_queued,count(*) filter(where exists(select 1 from oasis_private.native_push_queue q where q.notice_id=n.id and q.state in ('failed','skipped')) and not exists(select 1 from oasis_private.native_push_queue q where q.notice_id=n.id and q.state='sent')) native_failed from oasis_private.connect_notices n where kind='manual' and (r='owner' or manual_sender=u) group by manual_batch order by min(n.created_at) desc limit 50) x),'[]'::jsonb);
 elsif action='cancel' then
  batch:=(p->>'batch')::uuid;
  update oasis_private.connect_notices set manual_cancelled_at=now(),inbox_enabled=false,push_enabled=false,email_state=case when email_state='queued' then 'skipped' else email_state end
  where kind='manual' and manual_batch=batch and (r='owner' or manual_sender=u) and due_at>now() and manual_cancelled_at is null;
  if not found then raise exception 'No future scheduled message to cancel';end if;
  return '{"ok":true}';
 elsif action='details' then
  batch:=(p->>'batch')::uuid;
  return coalesce((select jsonb_agg(jsonb_build_object('name',coalesce(a.display_name,'Account removed'),'email_state',n.email_state,'inbox',n.inbox_enabled and n.due_at<=now(), 'scheduled',n.due_at>now() and n.manual_cancelled_at is null,'cancelled',n.manual_cancelled_at is not null,'read',n.read_at is not null,'push_states',coalesce((select jsonb_agg(q.state) from oasis_private.connect_push_queue q where q.notice_id=n.id),'[]')) order by a.display_name) from oasis_private.connect_notices n left join oasis_private.portal_accounts a on a.user_id=n.user_id where n.kind='manual' and n.manual_batch=batch and (r='owner' or n.manual_sender=u)),'[]');
 end if;
 if action not in ('preview','send') then raise exception 'Unknown communication action';end if;
 if jsonb_typeof(p->'recipients') is distinct from 'array' then raise exception 'Select eligible recipients';end if;
 if jsonb_array_length(p->'recipients')<1 then raise exception 'Select at least one eligible recipient';end if;
 if jsonb_array_length(p->'recipients')>account_count+200 then raise exception 'Selection exceeds the current account directory; refresh and try again';end if;
 select array_agg(distinct v::uuid) into ids from jsonb_array_elements_text(p->'recipients') v;
 notify:=coalesce((p->>'notify')::boolean,false);mail:=coalesce((p->>'email')::boolean,false);preview:=coalesce((p->>'preview_on_phone')::boolean,false);
 if not notify and not mail then raise exception 'Select at least one delivery method';end if;
 if mail and not enabled then raise exception 'Automatic email is disabled. Enable the existing email service first.';end if;
 select count(*) into n from oasis_private.portal_accounts a where a.user_id=any(ids) and oasis_private.manual_recipient_ok(a.user_id,a.member_id);
 select jsonb_build_object('selected',cardinality(ids),'eligible',n,'skipped',cardinality(ids)-n,'inbox',case when notify then n else 0 end,'push',case when notify then (select count(*) from oasis_private.portal_accounts a where a.user_id=any(ids) and oasis_private.manual_recipient_ok(a.user_id,a.member_id) and (exists(select 1 from oasis_private.connect_push_devices d where d.user_id=a.user_id and d.enabled) or exists(select 1 from oasis_private.native_push_devices d where d.user_id=a.user_id and d.enabled and d.invalidated_at is null))) else 0 end,'email',case when mail then n else 0 end) into result;
 scheduled:=coalesce(nullif(p->>'schedule_at','')::timestamptz,now());
 if nullif(p->>'schedule_at','') is not null and (scheduled<=now() or scheduled>now()+interval '90 days') then raise exception 'Schedule a future time within 90 days';end if;
 result:=result||jsonb_build_object('due_at',scheduled,'scheduled',scheduled>now());
 if action='preview' then return result;end if;
 title:=trim(coalesce(p->>'title',''));msg:=trim(coalesce(p->>'body',''));batch:=(p->>'batch')::uuid;
 if batch is null or length(title) not between 1 and 160 or length(msg) not between 1 and 1400 then raise exception 'Enter a title and message (maximum 160 and 1400 characters)';end if;
 perform pg_advisory_xact_lock(hashtextextended(u::text,0));
 if exists(select 1 from oasis_private.connect_notices where manual_batch=batch) then
  if exists(select 1 from oasis_private.connect_notices where manual_batch=batch and manual_sender is distinct from u) then raise exception 'Message reference unavailable';end if;
  return jsonb_build_object('batch',batch,'already_created',true);
 end if;
 if n=0 then raise exception 'No selected recipients are eligible';end if;
 if (select count(distinct manual_batch) from oasis_private.connect_notices where manual_sender=u and created_at>now()-interval '1 hour')>=10 then raise exception 'Hourly message limit reached';end if;
 -- Only selected verified, approved, consented accounts. Never send to an arbitrary email address.
 insert into oasis_private.connect_notices(key,user_id,kind,title,body,email_state,inbox_enabled,push_enabled,manual_batch,manual_sender,manual_member_id,manual_preview,due_at)
 select 'manual:'||batch||':'||a.user_id,a.user_id,'manual',title,msg,case when mail then 'queued' else 'not_requested' end,notify,notify,batch,u,a.member_id,notify and preview,scheduled
 from oasis_private.portal_accounts a where a.user_id=any(ids) and oasis_private.manual_recipient_ok(a.user_id,a.member_id);
 return result||jsonb_build_object('batch',batch);
end; $function$;