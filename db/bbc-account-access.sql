begin;
-- Retain exam history and participant assignments, even if a login is later deleted.
alter table public.exam_codes add column user_id uuid references auth.users(id) on delete set null, add column revoked_at timestamptz;
create unique index exam_codes_exam_user_unique on public.exam_codes(exam_id,user_id) where user_id is not null;
create index exam_codes_user_index on public.exam_codes(user_id) where user_id is not null;
-- No unbound legacy codes exist in production. Only the controlled RPC issues new codes.
revoke insert,update,delete on public.exam_codes from authenticated,anon;
create or replace function oasis_private.bbc_may_access(p_code_id uuid) returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and oasis_private.mfa_ok() and exists(
 select 1 from public.exam_codes c join oasis_private.portal_accounts a on a.user_id=c.user_id join auth.users u on u.id=a.user_id
 where c.id=p_code_id and c.user_id=auth.uid() and c.revoked_at is null and a.state<>'declined' and u.email_confirmed_at is not null)
$$;
revoke all on function oasis_private.bbc_may_access(uuid) from public,anon,authenticated;
create or replace function oasis_private.bbc_access(action text,p_exam_id uuid default null,p_user_id uuid default null) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); candidate_name text;
begin
 if u is null or not oasis_private.mfa_ok() or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null) then raise exception 'Sign in with your verified account first'; end if;
 if action='mine' then
  return coalesce((select jsonb_agg(jsonb_build_object('exam_id',e.id,'title',e.title,'opens_at',e.opens_at,'closes_at',e.closes_at,'published',e.published,'code',c.code,'submitted_at',x.submitted_at,'score',x.score,'total',case when x.submitted_at is not null then jsonb_array_length(x.questions) end) order by e.opens_at) from public.exam_codes c join public.exams e on e.id=c.exam_id left join public.exam_attempts x on x.code_id=c.id where oasis_private.bbc_may_access(c.id)),'[]'::jsonb);
 end if;
 if not oasis_private.can_manage('bbc') then raise exception 'BBC organiser access required'; end if;
 if not exists(select 1 from public.exams where id=p_exam_id) then raise exception 'Exam not found'; end if;
 if action='accounts' then
  return coalesce((select jsonb_agg(jsonb_build_object('user_id',a.user_id,'name',a.display_name,'email',u.email,'state',a.state,'granted',c.id is not null and c.revoked_at is null,'used',coalesce(c.used,false)) order by a.display_name,u.email) from oasis_private.portal_accounts a join auth.users u on u.id=a.user_id left join public.exam_codes c on c.exam_id=p_exam_id and c.user_id=a.user_id where u.email_confirmed_at is not null and (a.state<>'declined' or c.id is not null)),'[]'::jsonb);
 elsif action='grant' then
  select a.display_name into candidate_name from oasis_private.portal_accounts a join auth.users u on u.id=a.user_id where a.user_id=p_user_id and a.state<>'declined' and u.email_confirmed_at is not null;
  if not found then raise exception 'Candidate needs a verified My Oasis profile'; end if;
  insert into public.exam_codes(exam_id,user_id,candidate) values(p_exam_id,p_user_id,candidate_name)
  on conflict(exam_id,user_id) where user_id is not null do update set revoked_at=null;
 elsif action='revoke' then
  update public.exam_codes set revoked_at=coalesce(revoked_at,now()) where exam_id=p_exam_id and user_id=p_user_id;
 else raise exception 'Unknown BBC access action'; end if;
 return '{"ok":true}'::jsonb;
end $$;
revoke all on function oasis_private.bbc_access(text,uuid,uuid) from public,anon,authenticated;
grant execute on function oasis_private.bbc_access(text,uuid,uuid) to authenticated;
create or replace function public.bbc_access(action text,p_exam_id uuid default null,p_user_id uuid default null) returns jsonb language sql security invoker set search_path='' as $$ select oasis_private.bbc_access(action,p_exam_id,p_user_id) $$;
revoke all on function public.bbc_access(text,uuid,uuid) from public,anon,authenticated;
grant execute on function public.bbc_access(text,uuid,uuid) to authenticated;
CREATE OR REPLACE FUNCTION oasis_private.start_exam(p_code uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare c public.exam_codes%rowtype;e public.exams%rowtype;a public.exam_attempts%rowtype;q jsonb;
begin
 select * into c from public.exam_codes where code=p_code for update;
 if not found then raise exception 'Invalid examination code'; end if;
 if not oasis_private.bbc_may_access(c.id) then raise exception 'BBC access has not been granted to this account'; end if;
 select * into e from public.exams where id=c.exam_id for update;
 if not found then raise exception 'Examination unavailable'; end if;
 if c.used then
  select * into a from public.exam_attempts where code_id=c.id for update;
  if not found then raise exception 'Attempt unavailable'; end if;
  if a.submitted_at is not null or clock_timestamp()>=a.deadline then
   return oasis_private.bbc_finalize(a.id,true)||jsonb_build_object('title',e.title);
  end if;
  if not e.published then raise exception 'Examination is not open'; end if;
  if a.integrity_enabled then
   update public.exam_attempts set integrity_events=oasis_private.bbc_audit(integrity_events,jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'type','resumed'))) where id=a.id returning * into a;
  end if;
 else
  if not e.published or clock_timestamp()<e.opens_at or clock_timestamp()>=e.closes_at then raise exception 'Examination is not open'; end if;
  -- Random question order; optional shuffled choices with the correct index remapped.
  select jsonb_agg(jsonb_build_object('id',s.id,'question',s.question,'options',s.shuffled,'correct',s.correct_index) order by random()) into q
  from (
   select x.id,x.question,
    case when e.shuffle_options then o.opts else x.options end as shuffled,
    case when e.shuffle_options then o.correct_index else x.correct end as correct_index
   from public.exam_questions x
   cross join lateral (
    select jsonb_agg(z.opt order by z.rn) as opts, min(z.rn-1) filter(where z.original_index=x.correct) as correct_index
    from (
     select opt, ord-1 as original_index,row_number() over(order by random()) as rn
     from jsonb_array_elements(x.options) with ordinality as v(opt,ord)
    ) z
   ) o
   where x.exam_id=e.id
  ) s;
  if q is null or jsonb_array_length(q)=0 then raise exception 'No exam questions have been set'; end if;
  if jsonb_array_length(q)>200 then raise exception 'Exam exceeds 200 questions'; end if;
  insert into public.exam_attempts(exam_id,code_id,candidate,deadline,questions,integrity_enabled)
  values(e.id,c.id,c.candidate,least(e.closes_at,clock_timestamp()+make_interval(mins=>e.duration_minutes)),q,e.integrity_enabled) returning * into a;
  update public.exam_codes set used=true where id=c.id;
 end if;
 return jsonb_build_object('attempt',a.secret,'title',e.title,'deadline',a.deadline,'server_time',clock_timestamp(),
  'revision',a.revision,'draft_answers',a.draft_answers,'integrity_enabled',a.integrity_enabled,'flag_count',jsonb_array_length(a.integrity_events),
  'questions',(select jsonb_agg(value-'correct') from jsonb_array_elements(a.questions)));
end $function$
;
CREATE OR REPLACE FUNCTION oasis_private.save_exam(p_attempt uuid, p_answers jsonb, p_revision bigint, p_events jsonb DEFAULT '[]'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a public.exam_attempts%rowtype; clean jsonb;
begin
 select * into a from public.exam_attempts where secret=p_attempt for update;
 if not found then raise exception 'Attempt not found'; end if;
 if not oasis_private.bbc_may_access(a.code_id) then raise exception 'BBC access has not been granted to this account'; end if;
 if a.submitted_at is not null or clock_timestamp()>=a.deadline then return oasis_private.bbc_finalize(a.id,true); end if;
 if p_revision is null or p_revision<0 or p_revision>10000000 then raise exception 'Invalid save revision'; end if;
 if p_revision>=a.revision then
  clean:=oasis_private.bbc_valid_answers(a.questions,p_answers);
  update public.exam_attempts set draft_answers=clean,revision=p_revision,last_saved_at=clock_timestamp() where id=a.id returning * into a;
 end if;
 if a.integrity_enabled then
  update public.exam_attempts set integrity_events=oasis_private.bbc_audit(integrity_events,p_events) where id=a.id returning * into a;
 end if;
 return jsonb_build_object('submitted',false,'revision',a.revision,'server_time',clock_timestamp(),'deadline',a.deadline,'flag_count',jsonb_array_length(a.integrity_events),'saved_at',a.last_saved_at);
end $function$
;
-- Original finish functions both call save_exam, so they inherit the account check.
revoke execute on function public.start_exam(uuid),public.save_exam(uuid,jsonb,bigint,jsonb),public.finish_exam(uuid,jsonb),public.finish_exam_v2(uuid,jsonb,bigint,jsonb) from public,anon;
revoke execute on function oasis_private.start_exam(uuid),oasis_private.save_exam(uuid,jsonb,bigint,jsonb),oasis_private.finish_exam(uuid,jsonb),oasis_private.finish_exam_v2(uuid,jsonb,bigint,jsonb) from public,anon;
-- Prevent a result token from being linked to a different profile.
create or replace function oasis_private.bbc_link_owner() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if not exists(select 1 from public.exam_attempts x join public.exam_codes c on c.id=x.code_id where x.id=new.attempt_id and c.user_id=new.user_id and c.revoked_at is null) then raise exception 'Result belongs to a different or unapproved account'; end if;
 return new;
end $$;
revoke all on function oasis_private.bbc_link_owner() from public,anon,authenticated;
create trigger bbc_link_owner before insert or update on oasis_private.ops_bbc_links for each row execute function oasis_private.bbc_link_owner();
CREATE OR REPLACE FUNCTION oasis_private.connect_prepare()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare today date:=(now() at time zone 'Africa/Lagos')::date;
begin
 insert into oasis_private.connect_member_snapshots(day,total) select today,count(*) from public.members on conflict(day) do update set total=excluded.total;
 perform oasis_private.connect_notice('birthday:'||a.user_id||':'||today,a.user_id,null,'birthday','Happy birthday from Oasis!','Happy birthday! May the Lord bless and strengthen you in this new year of your life.',oasis_private.push_email_reminder_allowed(a.user_id,'birthday'))
 from oasis_private.portal_accounts a join public.members m on m.id=a.member_id
 where a.state='approved' and m.details->>'birthday_month_day'=to_char(today,'MM-DD') and (oasis_private.push_email_reminder_allowed(a.user_id,'birthday') or oasis_private.push_device_reminder_allowed(a.user_id));
 perform oasis_private.connect_notice('programme:'||e.id||':'||a.user_id,a.user_id,null,'programme','An upcoming church programme',left(e.title||' begins '||to_char(e.starts_at at time zone 'Africa/Lagos','Dy, DD Mon YYYY, HH12:MI AM')||'. Open My Oasis for your programme details.',1400),oasis_private.push_email_reminder_allowed(a.user_id,'programme'))
 from oasis_private.ops_participants t join oasis_private.ops_programmes e on e.id=t.programme_id join oasis_private.portal_accounts a on (a.user_id=t.user_id or (a.state='approved' and a.member_id=t.member_id))
 where a.state<>'declined' and e.published and not e.archived and e.starts_at between now() and now()+interval '24 hours' and (oasis_private.push_email_reminder_allowed(a.user_id,'programme') or oasis_private.push_device_reminder_allowed(a.user_id));
 perform oasis_private.connect_notice('bbc-reminder:'||e.id||':'||a.user_id,a.user_id,null,'bbc','An upcoming Bible Challenge','A published Bible Challenge examination opens soon. Sign in to My Oasis or visit the BBC page for details.',oasis_private.push_email_reminder_allowed(a.user_id,'bbc'))
 from public.exams e join public.exam_codes c on c.exam_id=e.id and c.revoked_at is null join oasis_private.portal_accounts a on a.user_id=c.user_id
 where a.state<>'declined' and e.published and e.opens_at between now() and now()+interval '24 hours' and (oasis_private.push_email_reminder_allowed(a.user_id,'bbc') or oasis_private.push_device_reminder_allowed(a.user_id));
 update oasis_private.connect_notices set email_state='skipped' where email_state in ('queued','sending') and created_at<now()-interval '48 hours';
end $function$
;
commit;
