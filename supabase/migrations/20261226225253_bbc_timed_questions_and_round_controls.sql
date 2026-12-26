alter table public.exam_attempts add column if not exists question_slot_seconds numeric check (question_slot_seconds is null or question_slot_seconds>=1);
create or replace function oasis_private.bbc_timed_state(a public.exam_attempts,t timestamptz)
returns jsonb language sql stable set search_path to '' as $$
 select jsonb_build_object('question_timed',true,'question_count',jsonb_array_length(a.questions),'question_index',s.idx,'question_deadline',least(a.deadline,a.started_at+make_interval(secs=>(a.question_slot_seconds*(s.idx+1))::double precision)),'current_question',case when t<a.deadline then (a.questions->s.idx)-'correct' else null end,'draft_answers',a.draft_answers)
 from (select greatest(0,least(jsonb_array_length(a.questions)-1,floor(extract(epoch from (t-a.started_at))/a.question_slot_seconds)::integer)) idx) s
$$;
revoke all on function oasis_private.bbc_timed_state(public.exam_attempts,timestamptz) from public,anon,authenticated;
CREATE OR REPLACE FUNCTION oasis_private.start_exam_v3(p_code uuid, p_current_client boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare c public.exam_codes%rowtype;e public.exams%rowtype;a public.exam_attempts%rowtype;q jsonb; t timestamptz;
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
  if a.question_slot_seconds is not null and not p_current_client then raise exception 'Refresh the BBC page to use the new timed examination';end if;
  update public.exam_attempts set secret=gen_random_uuid() where id=a.id returning * into a;
  if a.integrity_enabled then
   update public.exam_attempts set integrity_events=oasis_private.bbc_audit(integrity_events,jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'type','resumed'))) where id=a.id returning * into a;
  end if;
 else
  if not e.published or clock_timestamp()<e.opens_at or clock_timestamp()>=e.closes_at then raise exception 'Examination is not open'; end if;
  if not p_current_client then raise exception 'Refresh the BBC page to use the new timed examination';end if;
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
   where x.exam_id=e.id and not x.is_reserve
  ) s;
  if q is null or jsonb_array_length(q)=0 then raise exception 'No exam questions have been set'; end if;
  if jsonb_array_length(q)>200 then raise exception 'Exam exceeds 200 questions'; end if;
  t:=clock_timestamp();
  if e.closes_at<t+make_interval(mins=>e.duration_minutes) then raise exception 'Not enough time remains before the examination closes. Contact an organiser.';end if;
  if e.duration_minutes*60<jsonb_array_length(q) then raise exception 'Exam duration is too short for the selected main questions';end if;
  insert into public.exam_attempts(exam_id,code_id,candidate,started_at,deadline,questions,integrity_enabled,question_slot_seconds)
  values(e.id,c.id,c.candidate,t,t+make_interval(mins=>e.duration_minutes),q,e.integrity_enabled,e.duration_minutes*60.0/jsonb_array_length(q)) returning * into a;
  update public.exam_codes set used=true where id=c.id;
 end if;
 return jsonb_build_object('attempt',a.secret,'attempt_id',a.id,'camera_enabled',e.camera_enabled,'mic_enabled',e.mic_enabled,'title',e.title,'deadline',a.deadline,'server_time',clock_timestamp(),
  'revision',a.revision,'draft_answers',a.draft_answers,'integrity_enabled',a.integrity_enabled,'flag_count',jsonb_array_length(a.integrity_events),
  'questions',case when a.question_slot_seconds is null then (select jsonb_agg(value-'correct' order by ord) from jsonb_array_elements(a.questions) with ordinality as z(value,ord)) else '[]'::jsonb end)
  ||case when a.question_slot_seconds is not null then oasis_private.bbc_timed_state(a,clock_timestamp()) else '{}'::jsonb end;
end $function$
;
revoke all on function oasis_private.start_exam_v3(uuid,boolean) from public,anon,authenticated;
grant execute on function oasis_private.start_exam_v3(uuid,boolean) to authenticated;
create or replace function oasis_private.start_exam(p_code uuid) returns jsonb language sql security definer set search_path to '' as $$ select oasis_private.start_exam_v3(p_code,false) $$;
create or replace function public.start_exam_v3(p_code uuid) returns jsonb language sql security invoker set search_path to '' as $$ select oasis_private.start_exam_v3(p_code,true) $$;
revoke all on function public.start_exam_v3(uuid) from public,anon,authenticated;
grant execute on function public.start_exam_v3(uuid) to authenticated;
CREATE OR REPLACE FUNCTION oasis_private.save_exam(p_attempt uuid, p_answers jsonb, p_revision bigint, p_events jsonb DEFAULT '[]'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a public.exam_attempts%rowtype; clean jsonb; t timestamptz; current_id text; idx integer; late boolean:=false;
begin
 select * into a from public.exam_attempts where secret=p_attempt for update;
 if not found then raise exception 'Attempt not found'; end if;
 if not oasis_private.bbc_may_access(a.code_id) then raise exception 'BBC access has not been granted to this account'; end if;
 t:=clock_timestamp();
 if a.submitted_at is not null or t>=a.deadline then return oasis_private.bbc_finalize(a.id,true); end if;
 if p_revision is null or p_revision<0 or p_revision>10000000 then raise exception 'Invalid save revision'; end if;
 if p_revision>=a.revision then
  clean:=oasis_private.bbc_valid_answers(a.questions,p_answers);
  if a.question_slot_seconds is not null then
   idx:=greatest(0,least(jsonb_array_length(a.questions)-1,floor(extract(epoch from (t-a.started_at))/a.question_slot_seconds)::integer));
   current_id:=a.questions->idx->>'id';
   late:=exists(select 1 from jsonb_each_text(clean) z where z.key<>current_id and z.value is distinct from a.draft_answers->>z.key);
   clean:=a.draft_answers||case when clean ? current_id then jsonb_build_object(current_id,clean->>current_id) else '{}'::jsonb end;
  end if;
  update public.exam_attempts set draft_answers=clean,revision=p_revision,last_saved_at=t where id=a.id returning * into a;
 end if;
 if a.integrity_enabled then
  update public.exam_attempts set integrity_events=oasis_private.bbc_audit(integrity_events,p_events) where id=a.id returning * into a;
 end if;
 return jsonb_build_object('submitted',false,'revision',a.revision,'server_time',clock_timestamp(),'deadline',a.deadline,'flag_count',jsonb_array_length(a.integrity_events),'saved_at',a.last_saved_at,'late_answer',late)
 ||case when a.question_slot_seconds is not null then oasis_private.bbc_timed_state(a,clock_timestamp()) else '{}'::jsonb end;
end $function$
;
CREATE OR REPLACE FUNCTION oasis_private.bbc_lock_exam_settings()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if (OLD.opens_at,OLD.closes_at,OLD.duration_minutes,OLD.integrity_enabled,OLD.shuffle_options,OLD.camera_enabled,OLD.mic_enabled,OLD.source_exam_id,OLD.tie_score) is distinct from (NEW.opens_at,NEW.closes_at,NEW.duration_minutes,NEW.integrity_enabled,NEW.shuffle_options,NEW.camera_enabled,NEW.mic_enabled,NEW.source_exam_id,NEW.tie_score)
 and exists(select 1 from public.exam_attempts where exam_id=OLD.id) then
  if NEW.closes_at<OLD.closes_at and NEW.closes_at<=clock_timestamp() and NEW.closes_at>OLD.opens_at
  and (OLD.opens_at,OLD.duration_minutes,OLD.integrity_enabled,OLD.shuffle_options,OLD.camera_enabled,OLD.mic_enabled,OLD.source_exam_id,OLD.tie_score) is not distinct from (NEW.opens_at,NEW.duration_minutes,NEW.integrity_enabled,NEW.shuffle_options,NEW.camera_enabled,NEW.mic_enabled,NEW.source_exam_id,NEW.tie_score) then
   -- An authorised early close ends active attempts using their already saved answers.
   update public.exam_attempts set deadline=least(deadline,NEW.closes_at) where exam_id=OLD.id and submitted_at is null;
   perform oasis_private.bbc_finalize(id,true) from public.exam_attempts where exam_id=OLD.id and submitted_at is null;
  else raise exception 'Exam timing and fairness settings cannot change after a candidate has started; use Close now or create a fresh mock';end if;
 end if;
 if OLD.results_released and not NEW.results_released then raise exception 'Released results cannot be hidden again';end if;
 if NEW.results_released and not OLD.results_released then
  if NEW.closes_at>now() then raise exception 'Release results only after the examination closes';end if;
  if exists(select 1 from public.exam_attempts where exam_id=OLD.id and (submitted_at is null or (jsonb_array_length(integrity_events)>0 and review_state='pending'))) then raise exception 'Finalize expired attempts and review flagged results before release';end if;
 end if;
 return NEW;
end $function$
;
create or replace function oasis_private.bbc_control(p_exam_id uuid,p_action text,p_closes_at timestamptz default null)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare e public.exams%rowtype; t timestamptz; n int; child uuid;
begin
 if auth.uid() is null or not oasis_private.can_manage('bbc') then raise exception 'BBC organiser access required';end if;
 select * into e from public.exams where id=p_exam_id for update;
 if not found then raise exception 'Exam not found';end if;
 t:=clock_timestamp();
 if p_action='open' then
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
end $$;
revoke all on function oasis_private.bbc_control(uuid,text,timestamptz) from public,anon,authenticated;
grant execute on function oasis_private.bbc_control(uuid,text,timestamptz) to authenticated;
create or replace function public.bbc_control(p_exam_id uuid,p_action text,p_closes_at timestamptz default null)
returns jsonb language sql security invoker set search_path to '' as $$ select oasis_private.bbc_control(p_exam_id,p_action,p_closes_at) $$;
revoke all on function public.bbc_control(uuid,text,timestamptz) from public,anon,authenticated;
grant execute on function public.bbc_control(uuid,text,timestamptz) to authenticated;
