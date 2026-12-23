-- BBC 8.0: additive examination upgrade. All scoring/answer keys stay behind server functions.
alter table public.exams add column if not exists category text not null default '';
alter table public.exams add column if not exists integrity_enabled boolean not null default true;
alter table public.exams add column if not exists shuffle_options boolean not null default false;
alter table public.exam_attempts add column if not exists draft_answers jsonb not null default '{}';
alter table public.exam_attempts add column if not exists revision bigint not null default 0;
alter table public.exam_attempts add column if not exists last_saved_at timestamptz;
alter table public.exam_attempts add column if not exists integrity_enabled boolean not null default true;
alter table public.exam_attempts add column if not exists integrity_events jsonb not null default '[]';
alter table public.exam_attempts add column if not exists auto_submitted boolean not null default false;
-- Never expose answer keys, attempts, codes or audit logs to anonymous direct reads.
revoke all on public.exam_questions,public.exam_codes,public.exam_attempts from anon;
create index if not exists exam_attempts_pending_deadline_idx on public.exam_attempts(exam_id,deadline) where submitted_at is null;

-- Validate and canonicalise answers against the immutable question snapshot, not browser-supplied keys.
create or replace function oasis_private.bbc_valid_answers(p_questions jsonb,p_answers jsonb)
returns jsonb language plpgsql immutable security invoker set search_path='' as $$
declare result jsonb;
begin
 if p_answers is null or jsonb_typeof(p_answers) is distinct from 'object' or octet_length(p_answers::text)>40000 then raise exception 'Invalid answer payload'; end if;
 select coalesce(jsonb_object_agg(q->>'id',p_answers->>(q->>'id')),'{}'::jsonb) into result
 from jsonb_array_elements(p_questions) q
 where case when p_answers->>(q->>'id') ~ '^[0-5]$' then (p_answers->>(q->>'id'))::int < jsonb_array_length(q->'options') else false end;
 return result;
end $$;

-- Audit events contain only a UUID, permitted category, and server timestamp; no audio, video, URLs or clipboard contents.
create or replace function oasis_private.bbc_audit(p_previous jsonb,p_events jsonb)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare result jsonb:=coalesce(p_previous,'[]'::jsonb); ev jsonb; evt_id text; evt_type text;
begin
 if p_events is null or jsonb_typeof(p_events) is distinct from 'array' or octet_length(p_events::text)>10000 then return result; end if;
 for ev in select value from jsonb_array_elements(p_events) limit 30 loop
  exit when jsonb_array_length(result)>=100;
  evt_id:=ev->>'id'; evt_type:=ev->>'type';
  if evt_id ~ '^[0-9a-fA-F-]{36}$' and evt_type in ('tab_hidden','fullscreen_exit','copy_attempt','paste_attempt','context_menu','resumed','connection_lost') and not exists(select 1 from jsonb_array_elements(result) a where a->>'id'=evt_id) then
   result:=result||jsonb_build_array(jsonb_build_object('id',evt_id,'type',evt_type,'at',clock_timestamp()));
  end if;
 end loop;
 return result;
end $$;

create or replace function oasis_private.bbc_finalize(p_id uuid,p_auto boolean default false)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare a public.exam_attempts%rowtype; points int;
begin
 select * into a from public.exam_attempts where id=p_id for update;
 if not found then raise exception 'Attempt not found'; end if;
 if a.submitted_at is null then
  select count(*) into points from jsonb_array_elements(a.questions) q where a.draft_answers->>(q->>'id')=q->>'correct';
  update public.exam_attempts set answers=draft_answers,score=points,submitted_at=least(clock_timestamp(),deadline),auto_submitted=p_auto where id=a.id returning * into a;
 end if;
 return jsonb_build_object('submitted',true,'score',a.score,'total',jsonb_array_length(a.questions),'auto_submitted',a.auto_submitted,'answered', (select count(*) from jsonb_object_keys(coalesce(a.answers,'{}'::jsonb))));
end $$;

create or replace function oasis_private.start_exam(p_code uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare c public.exam_codes%rowtype;e public.exams%rowtype;a public.exam_attempts%rowtype;q jsonb;
begin
 select * into c from public.exam_codes where code=p_code for update;
 if not found then raise exception 'Invalid examination code'; end if;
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
end $$;

create or replace function oasis_private.save_exam(p_attempt uuid,p_answers jsonb,p_revision bigint,p_events jsonb default '[]')
returns jsonb language plpgsql security definer set search_path='' as $$
declare a public.exam_attempts%rowtype; clean jsonb;
begin
 select * into a from public.exam_attempts where secret=p_attempt for update;
 if not found then raise exception 'Attempt not found'; end if;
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
end $$;

create or replace function oasis_private.finish_exam_v2(p_attempt uuid,p_answers jsonb,p_revision bigint,p_events jsonb default '[]')
returns jsonb language plpgsql security definer set search_path='' as $$
declare a public.exam_attempts%rowtype; r jsonb;
begin
 r:=oasis_private.save_exam(p_attempt,p_answers,p_revision,p_events);
 if (r->>'submitted')::boolean then return r; end if;
 select * into a from public.exam_attempts where secret=p_attempt for update;
 return oasis_private.bbc_finalize(a.id,false);
end $$;

-- Old clients still submit via the original function, without any score calculation in the browser.
create or replace function oasis_private.finish_exam(p_attempt uuid,p_answers jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare rev bigint;
begin
 select revision into rev from public.exam_attempts where secret=p_attempt for update;
 if not found then raise exception 'Attempt not found'; end if;
 return oasis_private.finish_exam_v2(p_attempt,p_answers,rev+1,'[]');
end $$;

-- Prevent changing the question bank once candidates have started: all attempts use the same bank.
create or replace function oasis_private.bbc_lock_questions() returns trigger
language plpgsql security definer set search_path='' as $$
declare eid uuid;
begin
 eid:=case when TG_OP='DELETE' then OLD.exam_id else NEW.exam_id end;
 if TG_OP='UPDATE' and OLD.exam_id<>NEW.exam_id then raise exception 'Moving questions between exams is not allowed'; end if;
 perform 1 from public.exams where id=eid for update;
 if exists(select 1 from public.exam_attempts where exam_id=eid) then raise exception 'Question bank locked because candidates have started'; end if;
 return case when TG_OP='DELETE' then OLD else NEW end;
end $$;
drop trigger if exists bbc_lock_questions on public.exam_questions;
create trigger bbc_lock_questions before insert or update or delete on public.exam_questions for each row execute function oasis_private.bbc_lock_questions();

-- Organisers get the private, calculated leaderboard; expired in-progress attempts are finalised from last saved answers.
create or replace function oasis_private.bbc_exam_results(p_exam_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare pending record; result jsonb;
begin
 if not oasis_private.can_manage('bbc') then raise exception 'Not authorised'; end if;
 for pending in select id from public.exam_attempts where exam_id=p_exam_id and submitted_at is null and deadline<=clock_timestamp() loop
  perform oasis_private.bbc_finalize(pending.id,true);
 end loop;
 with rows as (
  select a.id,a.candidate,a.score,jsonb_array_length(a.questions) total,a.started_at,a.deadline,a.submitted_at,a.last_saved_at,a.auto_submitted,
   a.integrity_events,jsonb_array_length(a.integrity_events) flag_count,
   (select count(*) from jsonb_object_keys(case when a.submitted_at is null then a.draft_answers else coalesce(a.answers,'{}'::jsonb) end)) answered
  from public.exam_attempts a where exam_id=p_exam_id
 ), ranked as (
  select *, case when submitted_at is not null then rank() over(order by case when submitted_at is not null then score::numeric/nullif(total,0) end desc nulls last) end as rank,
   case when submitted_at is not null then round(100.0*score/nullif(total,0),2) end as percentage
  from rows
 )
 select coalesce(jsonb_agg(to_jsonb(r) order by rank nulls last,candidate),'[]'::jsonb) into result from ranked r;
 return result;
end $$;

-- Private helpers are not directly callable from the browser. The public RPCs are invoker wrappers.
revoke all on function oasis_private.bbc_valid_answers(jsonb,jsonb),oasis_private.bbc_audit(jsonb,jsonb),oasis_private.bbc_finalize(uuid,boolean),oasis_private.bbc_lock_questions() from public,anon,authenticated;
revoke all on function oasis_private.save_exam(uuid,jsonb,bigint,jsonb),oasis_private.finish_exam_v2(uuid,jsonb,bigint,jsonb),oasis_private.bbc_exam_results(uuid) from public,anon,authenticated;
grant execute on function oasis_private.save_exam(uuid,jsonb,bigint,jsonb),oasis_private.finish_exam_v2(uuid,jsonb,bigint,jsonb) to anon,authenticated;
grant execute on function oasis_private.bbc_exam_results(uuid) to authenticated;
create or replace function public.save_exam(p_attempt uuid,p_answers jsonb,p_revision bigint,p_events jsonb default '[]') returns jsonb language sql security invoker set search_path='' as $$ select oasis_private.save_exam(p_attempt,p_answers,p_revision,p_events) $$;
create or replace function public.finish_exam_v2(p_attempt uuid,p_answers jsonb,p_revision bigint,p_events jsonb default '[]') returns jsonb language sql security invoker set search_path='' as $$ select oasis_private.finish_exam_v2(p_attempt,p_answers,p_revision,p_events) $$;
create or replace function public.bbc_exam_results(p_exam_id uuid) returns jsonb language sql security invoker set search_path='' as $$ select oasis_private.bbc_exam_results(p_exam_id) $$;
revoke all on function public.save_exam(uuid,jsonb,bigint,jsonb),public.finish_exam_v2(uuid,jsonb,bigint,jsonb),public.bbc_exam_results(uuid) from public,anon,authenticated;
grant execute on function public.save_exam(uuid,jsonb,bigint,jsonb),public.finish_exam_v2(uuid,jsonb,bigint,jsonb) to anon,authenticated;
grant execute on function public.bbc_exam_results(uuid) to authenticated;

-- Correct the existing live diary entries without altering dates or other content.
update public.content set title=replace(title,'BBC 5.0','BBC 8.0') where kind='event' and slug in ('bbc-weekend-one','bbc-weekend-two') and title like '%BBC 5.0%';
update public.forms set title='BBC 8.0 registration' where slug='bbc-registration';
