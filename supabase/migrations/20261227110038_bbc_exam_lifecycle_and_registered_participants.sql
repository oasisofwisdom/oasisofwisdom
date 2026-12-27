alter table public.exams add column if not exists archived_at timestamptz;
alter table public.exams add constraint bbc_archived_not_published check (archived_at is null or not published);
create or replace function oasis_private.bbc_registered(p_uid uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from auth.users u join oasis_private.portal_accounts a on a.user_id=u.id
 where u.id=p_uid and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false) and a.state<>'declined'
 and exists(select 1 from public.submissions s where s.form_slug='bbc-registration' and s.category='event' and s.status<>'archived' and lower(trim(s.data->>'email'))=lower(trim(u.email)) and nullif(trim(s.data->>'email'),'') is not null))
$$;
revoke all on function oasis_private.bbc_registered(uuid) from public,anon,authenticated;
create or replace function oasis_private.bbc_exam_lifecycle_guard()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if tg_op='DELETE' then
  if old.results_released or exists(select 1 from public.exam_attempts a where a.exam_id=old.id) or exists(select 1 from public.exam_codes c where c.exam_id=old.id and c.used) or exists(select 1 from public.exams c where c.source_exam_id=old.id) then
   raise exception 'This exam has attempts, results or a linked round. Archive it instead';
  end if;
  if old.published and old.closes_at>clock_timestamp() then raise exception 'Unpublish or close the exam before deleting';end if;
  return old;
 end if;
 if new.archived_at is not null and old.archived_at is null then
  if old.published and clock_timestamp()>=old.opens_at and clock_timestamp()<old.closes_at then raise exception 'Close the examination before archiving';end if;
  if exists(select 1 from public.exam_attempts a where a.exam_id=old.id and a.submitted_at is null) then raise exception 'Finalize attempts before archiving';end if;
 end if;
 return new;
end $$;
revoke all on function oasis_private.bbc_exam_lifecycle_guard() from public,anon,authenticated;
create trigger bbc_exam_lifecycle_guard before delete or update on public.exams for each row execute function oasis_private.bbc_exam_lifecycle_guard();
create or replace function oasis_private.bbc_new_grant_guard()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if tg_op='UPDATE' then
  if (new.exam_id,new.user_id) is not distinct from (old.exam_id,old.user_id) and not (old.revoked_at is not null and new.revoked_at is null) then return new;end if;
 end if;
 if new.user_id is null or not oasis_private.bbc_registered(new.user_id) then raise exception 'BBC form registration and a verified matching account are required';end if;
 if exists(select 1 from public.exams where id=new.exam_id and archived_at is not null) then raise exception 'Restore the archived exam before granting access';end if;
 return new;
end $$;
revoke all on function oasis_private.bbc_new_grant_guard() from public,anon,authenticated;
create trigger bbc_new_grant_guard before insert or update on public.exam_codes for each row execute function oasis_private.bbc_new_grant_guard();
CREATE OR REPLACE FUNCTION oasis_private.bbc_access(action text, p_exam_id uuid DEFAULT NULL::uuid, p_user_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); candidate_name text;
begin
 if u is null or not oasis_private.mfa_ok() or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null) then raise exception 'Sign in with your verified account first'; end if;
 if action='mine' then
  return coalesce((select jsonb_agg(jsonb_build_object('exam_id',e.id,'title',e.title,'opens_at',e.opens_at,'closes_at',e.closes_at,'published',e.published,'code',c.code,'submitted_at',x.submitted_at,'score',case when e.results_released and x.review_state<>'invalidated' then x.score end,'released',e.results_released,'review_state',x.review_state,'camera_enabled',e.camera_enabled,'mic_enabled',e.mic_enabled,'total',case when x.submitted_at is not null then jsonb_array_length(x.questions) end) order by e.opens_at) from public.exam_codes c join public.exams e on e.id=c.exam_id left join public.exam_attempts x on x.code_id=c.id where oasis_private.bbc_may_access(c.id)),'[]'::jsonb);
 end if;
 if not oasis_private.can_manage('bbc') then raise exception 'BBC organiser access required'; end if;
 if not exists(select 1 from public.exams where id=p_exam_id) then raise exception 'Exam not found'; end if;
 if action in ('accounts','legacy_accounts') then
  return coalesce((select jsonb_agg(jsonb_build_object('user_id',a.user_id,'name',a.display_name,'email',u.email,'state',a.state,'granted',c.id is not null and c.revoked_at is null,'used',coalesce(c.used,false)) order by a.display_name,u.email) from oasis_private.portal_accounts a join auth.users u on u.id=a.user_id left join public.exam_codes c on c.exam_id=p_exam_id and c.user_id=a.user_id where u.email_confirmed_at is not null and (a.state<>'declined' or c.id is not null) and ((action='accounts' and oasis_private.bbc_registered(a.user_id)) or (action='legacy_accounts' and c.id is not null and (c.revoked_at is null or c.used) and not oasis_private.bbc_registered(a.user_id)))),'[]'::jsonb);
 elsif action='grant' then
  perform 1 from public.exams where id=p_exam_id and archived_at is null for update;
  if not found then raise exception 'Restore the archived exam before granting access';end if;
  if not oasis_private.bbc_registered(p_user_id) then raise exception 'Candidate must register using the BBC registration form and the same verified email';end if;
  if exists(select 1 from public.exams e where e.id=p_exam_id and e.source_exam_id is not null and not exists(select 1 from public.exam_attempts x join public.exam_codes c on c.id=x.code_id where x.exam_id=e.source_exam_id and c.user_id=p_user_id and x.submitted_at is not null and x.score=e.tie_score and x.review_state<>'invalidated' and c.revoked_at is null)) then raise exception 'Only eligible tied participants may enter this round';end if;
  select a.display_name into candidate_name from oasis_private.portal_accounts a join auth.users u on u.id=a.user_id where a.user_id=p_user_id and a.state<>'declined' and u.email_confirmed_at is not null;
  if not found then raise exception 'Candidate needs a verified My Oasis profile'; end if;
  insert into public.exam_codes(exam_id,user_id,candidate) values(p_exam_id,p_user_id,candidate_name)
  on conflict(exam_id,user_id) where user_id is not null do update set revoked_at=null;
 elsif action='revoke' then
  update public.exam_codes set revoked_at=coalesce(revoked_at,now()) where exam_id=p_exam_id and user_id=p_user_id;
 else raise exception 'Unknown BBC access action'; end if;
 return '{"ok":true}'::jsonb;
end $function$;
CREATE OR REPLACE FUNCTION oasis_private.bbc_control(p_exam_id uuid, p_action text, p_closes_at timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare e public.exams%rowtype; t timestamptz; n int; child uuid;
begin
 if auth.uid() is null or not oasis_private.can_manage('bbc') then raise exception 'BBC organiser access required';end if;
 select * into e from public.exams where id=p_exam_id for update;
 if not found then raise exception 'Exam not found';end if;
 t:=clock_timestamp();
 if p_action='archive' then
  if e.archived_at is not null then return jsonb_build_object('exam_id',e.id,'status','archived');end if;
  if e.published and t>=e.opens_at and t<e.closes_at then raise exception 'Close the examination before archiving';end if;
  if exists(select 1 from public.exam_attempts where exam_id=e.id and submitted_at is null and deadline>t) then raise exception 'Wait for active attempts to finish or close the exam first';end if;
  perform oasis_private.bbc_finalize(id,true) from public.exam_attempts where exam_id=e.id and submitted_at is null;
  update public.exams set archived_at=t,published=false where id=e.id;
 elsif p_action='restore' then
  update public.exams set archived_at=null,published=false where id=e.id and archived_at is not null;
 elsif p_action='delete' then
  delete from public.exams where id=e.id;
 elsif e.archived_at is not null then raise exception 'Restore the archived examination first';
 elsif p_action='open' then
  if exists(select 1 from public.exam_attempts where exam_id=e.id) then raise exception 'An attempt already exists. Create a fresh mock instead.';end if;
  if p_closes_at is null or p_closes_at<t+make_interval(mins=>e.duration_minutes) then raise exception 'Choose a closing time that leaves the full examination duration.';end if;
  select count(*) into n from public.exam_questions where exam_id=e.id and not is_reserve;
  if n<1 or n>200 or n>e.duration_minutes*60 or (select count(*) from public.exam_questions where exam_id=e.id)>200 then raise exception 'Select valid main questions and a sufficient exam duration first.';end if;
  update public.exams set opens_at=t,closes_at=p_closes_at,published=true where id=e.id;
 elsif p_action='close' then
  if t<=e.opens_at or t>=e.closes_at then raise exception 'This examination is not currently within its open window';end if;
  update public.exams set closes_at=t where id=e.id;
 elsif p_action='mock' then
  insert into public.exams(title,category,description,opens_at,closes_at,duration_minutes,published,integrity_enabled,shuffle_options,camera_enabled,mic_enabled)
  values('Mock — '||e.title,'Mock / practice',e.description,t,t+make_interval(mins=>e.duration_minutes+60),e.duration_minutes,false,e.integrity_enabled,e.shuffle_options,e.camera_enabled,e.mic_enabled) returning id into child;
  insert into public.exam_questions(exam_id,question,options,correct,is_reserve) select child,question,options,correct,is_reserve from public.exam_questions where exam_id=e.id;
  return jsonb_build_object('exam_id',child,'status','draft');
 else raise exception 'Invalid examination action';end if;
 return jsonb_build_object('exam_id',e.id,'status',p_action);
end $function$;
CREATE OR REPLACE FUNCTION oasis_private.bbc_tiebreaker(p_exam_id uuid, p_score integer, p_opens_at timestamp with time zone, p_closes_at timestamp with time zone, p_duration integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare e public.exams%rowtype; child uuid; candidates integer; n integer; a record;
begin
 if not oasis_private.can_manage('bbc') then raise exception 'Not authorised';end if;
 select * into e from public.exams where id=p_exam_id for update;
 if not found or e.closes_at>now() or e.archived_at is not null then raise exception 'Wait until the main round closes';end if;
 if p_opens_at<now() or p_closes_at<=p_opens_at or p_duration not between 1 and 180 then raise exception 'Choose valid future examination dates and duration';end if;
 for a in select id from public.exam_attempts where exam_id=p_exam_id and submitted_at is null loop perform oasis_private.bbc_finalize(a.id,true);end loop;
 select count(*) into n from public.exam_questions where exam_id=p_exam_id and is_reserve;
 if n=0 then raise exception 'No reserve questions selected';end if;
 select count(*) into candidates from public.exam_attempts x join public.exam_codes c on c.id=x.code_id where x.exam_id=p_exam_id and x.submitted_at is not null and x.score=p_score and x.review_state<>'invalidated' and c.user_id is not null and c.revoked_at is null and oasis_private.bbc_registered(c.user_id);
 if candidates<2 then raise exception 'At least two eligible participants must have the selected tied score';end if;
 insert into public.exams(title,category,description,opens_at,closes_at,duration_minutes,published,integrity_enabled,shuffle_options,camera_enabled,mic_enabled,source_exam_id,tie_score)
 values(e.title||' — Tie-breaker ('||(p_score*5)||' marks)',e.category,e.description,p_opens_at,p_closes_at,p_duration,false,e.integrity_enabled,e.shuffle_options,e.camera_enabled,e.mic_enabled,e.id,p_score) returning id into child;
 insert into public.exam_questions(exam_id,question,options,correct,is_reserve) select child,question,options,correct,false from public.exam_questions where exam_id=e.id and is_reserve;
 insert into public.exam_codes(exam_id,user_id,candidate) select child,c.user_id,c.candidate from public.exam_attempts x join public.exam_codes c on c.id=x.code_id where x.exam_id=e.id and x.submitted_at is not null and x.score=p_score and x.review_state<>'invalidated' and c.user_id is not null and c.revoked_at is null and oasis_private.bbc_registered(c.user_id);
 return jsonb_build_object('exam_id',child,'participants',candidates,'questions',n);
end $function$;