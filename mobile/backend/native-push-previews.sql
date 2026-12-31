CREATE OR REPLACE FUNCTION oasis_private.native_push_worker(worker text, a text, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare result jsonb; qid uuid; st text;
begin
 if worker is null or not exists(select 1 from oasis_private.connect_settings where worker_token=worker) then raise exception 'Worker denied' using errcode='42501';end if;
 if a='ready' then insert into oasis_private.native_push_health(id,ready_at) values(true,now()) on conflict(id) do update set ready_at=excluded.ready_at;return '{"ok":true}';
 elsif a='claim' then
  insert into oasis_private.native_push_queue(notice_id,token,recipient)
   select n.id,d.token,n.user_id from oasis_private.connect_notices n join oasis_private.native_push_devices d on d.user_id=n.user_id
   where n.due_at>now()-interval '24 hours' and n.push_enabled and d.enabled and oasis_private.native_push_eligible(n,d) on conflict do nothing;
  update oasis_private.native_push_queue q set state='skipped' where q.state in ('queued','sending') and (q.created_at<now()-interval '24 hours' or not exists(select 1 from oasis_private.connect_notices n join oasis_private.native_push_devices d on d.token=q.token and d.user_id=q.recipient where n.id=q.notice_id and oasis_private.native_push_eligible(n,d)));
  update oasis_private.native_push_queue set state=case when tries>=3 then 'failed' else 'queued' end where state='sending' and attempted_at<now()-interval '5 minutes';
  with selected as (
   select q.id,q.token,q.notice_id,n.kind,n.due_at,n.key like 'live-video:%' as live,
    case when n.kind='test' and n.key like 'push-test:%' then 'My Oasis notification test' when d.previews then left(n.title,180) else 'My Oasis' end as title,
    case when n.kind='test' and n.key like 'push-test:%' then 'Your church notification test has arrived.' when d.previews then left(n.body,250) else 'You have a new church notification. Open My Oasis to read it.' end as body
   from oasis_private.native_push_queue q join oasis_private.connect_notices n on n.id=q.notice_id join oasis_private.native_push_devices d on d.token=q.token and d.user_id=q.recipient
   where q.state='queued' and q.tries<3 and (q.attempted_at is null or q.attempted_at<now()-interval '1 minute') and oasis_private.native_push_eligible(n,d)
   order by (n.key like 'live-video:%') desc,q.created_at limit 40 for update of q skip locked
  ), claimed as (
   update oasis_private.native_push_queue q set state='sending',attempted_at=now(),tries=q.tries+1 from selected s where q.id=s.id returning q.id,q.tries,s.token,s.notice_id,s.kind,s.due_at,s.live,s.title,s.body
  ) select coalesce(jsonb_agg(to_jsonb(c)),'[]') into result from claimed c;
  return result;
 elsif a='finish' then
  qid:=(p->>'id')::uuid;st:=p->>'state';
  if st not in ('sent','gone','retry','failed') then raise exception 'Invalid result';end if;
  if st='gone' then update oasis_private.native_push_devices d set enabled=false,previews=false,invalidated_at=now() from oasis_private.native_push_queue q where q.id=qid and q.token=d.token and q.recipient=d.user_id and q.state='sending' and q.tries=(p->>'attempt')::int;end if;
  update oasis_private.native_push_queue set last_result=st,state=case when st='sent' then 'sent' when st='retry' and tries<3 then 'queued' else 'failed' end where id=qid and state='sending' and tries=(p->>'attempt')::int;
  return '{"ok":true}';
 end if;raise exception 'Unsupported action';
end $function$
