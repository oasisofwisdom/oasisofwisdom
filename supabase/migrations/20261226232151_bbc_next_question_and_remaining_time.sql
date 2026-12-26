alter table public.exam_attempts add column question_offset_seconds numeric not null default 0 check (question_offset_seconds>=0);
CREATE OR REPLACE FUNCTION oasis_private.bbc_timed_state(a exam_attempts, t timestamp with time zone)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select jsonb_build_object('question_timed',true,'question_count',jsonb_array_length(a.questions),'question_index',s.idx,'question_deadline',least(a.deadline,a.started_at+make_interval(secs=>(a.question_slot_seconds*(s.idx+1)-a.question_offset_seconds)::double precision)),'current_question',case when t<a.deadline then (a.questions->s.idx)-'correct' else null end,'draft_answers',a.draft_answers)
 from (select greatest(0,least(jsonb_array_length(a.questions)-1,floor((extract(epoch from (t-a.started_at))+a.question_offset_seconds)/a.question_slot_seconds)::integer)) idx) s
$function$
;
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
   idx:=greatest(0,least(jsonb_array_length(a.questions)-1,floor((extract(epoch from (t-a.started_at))+a.question_offset_seconds)/a.question_slot_seconds)::integer));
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
create or replace function oasis_private.bbc_next(p_attempt uuid,p_question_index integer,p_answers jsonb,p_revision bigint,p_events jsonb default '[]'::jsonb)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare a public.exam_attempts%rowtype; r jsonb; t timestamptz; idx integer; next_offset numeric;
begin
 select * into a from public.exam_attempts where secret=p_attempt for update;
 if not found then raise exception 'Attempt not found';end if;
 if auth.uid() is null or not oasis_private.bbc_may_access(a.code_id) then raise exception 'BBC access has not been granted to this account';end if;
 if a.question_slot_seconds is null then raise exception 'This examination does not use individually timed questions';end if;
 t:=clock_timestamp();
 if a.submitted_at is not null or t>=a.deadline then return oasis_private.bbc_finalize(a.id,true);end if;
 idx:=greatest(0,least(jsonb_array_length(a.questions)-1,floor((extract(epoch from (t-a.started_at))+a.question_offset_seconds)/a.question_slot_seconds)::integer));
 if p_question_index is distinct from idx then
  -- Timer already advanced or this request was retried. Do not skip another question.
  return oasis_private.save_exam(p_attempt,a.draft_answers,greatest(a.revision,p_revision),p_events)||jsonb_build_object('late_answer',true);
 end if;
 r:=oasis_private.save_exam(p_attempt,p_answers,p_revision,p_events);
 if coalesce((r->>'submitted')::boolean,false) then return r;end if;
 select * into a from public.exam_attempts where secret=p_attempt;
 t:=clock_timestamp();
 if t>=a.deadline then return oasis_private.bbc_finalize(a.id,true);end if;
 idx:=greatest(0,least(jsonb_array_length(a.questions)-1,floor((extract(epoch from (t-a.started_at))+a.question_offset_seconds)/a.question_slot_seconds)::integer));
 if idx<>p_question_index or idx>=jsonb_array_length(a.questions)-1 or p_revision<a.revision then
  return r||jsonb_build_object('server_time',t)||oasis_private.bbc_timed_state(a,t);
 end if;
 next_offset:=greatest(a.question_offset_seconds,a.question_slot_seconds*(idx+1)-extract(epoch from (t-a.started_at)));
 update public.exam_attempts set question_offset_seconds=next_offset,
  deadline=least(deadline,started_at+make_interval(secs=>(question_slot_seconds*jsonb_array_length(questions)-next_offset)::double precision))
 where id=a.id returning * into a;
 return r||jsonb_build_object('server_time',t,'deadline',a.deadline)||oasis_private.bbc_timed_state(a,t);
end $$;
revoke all on function oasis_private.bbc_next(uuid,integer,jsonb,bigint,jsonb) from public,anon,authenticated;
grant execute on function oasis_private.bbc_next(uuid,integer,jsonb,bigint,jsonb) to authenticated;
create or replace function public.bbc_next(p_attempt uuid,p_question_index integer,p_answers jsonb,p_revision bigint,p_events jsonb default '[]'::jsonb)
returns jsonb language sql security invoker set search_path to '' as $$ select oasis_private.bbc_next(p_attempt,p_question_index,p_answers,p_revision,p_events) $$;
revoke all on function public.bbc_next(uuid,integer,jsonb,bigint,jsonb) from public,anon,authenticated;
grant execute on function public.bbc_next(uuid,integer,jsonb,bigint,jsonb) to authenticated;
