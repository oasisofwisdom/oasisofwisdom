-- Freeze exam conditions after the first attempt and avoid duplicate candidate identifiers per exam.
create unique index if not exists bbc_unique_candidate_idx on public.exam_codes(exam_id,lower(btrim(candidate)));
create or replace function oasis_private.bbc_lock_exam_settings() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if (OLD.opens_at,OLD.closes_at,OLD.duration_minutes,OLD.integrity_enabled,OLD.shuffle_options) is distinct from (NEW.opens_at,NEW.closes_at,NEW.duration_minutes,NEW.integrity_enabled,NEW.shuffle_options)
 and exists(select 1 from public.exam_attempts where exam_id=OLD.id) then
  raise exception 'Exam timing and fairness settings cannot change after a candidate has started';
 end if;
 return NEW;
end $$;
revoke all on function oasis_private.bbc_lock_exam_settings() from public,anon,authenticated;
drop trigger if exists bbc_lock_exam_settings on public.exams;
create trigger bbc_lock_exam_settings before update on public.exams for each row execute function oasis_private.bbc_lock_exam_settings();

-- Answer-by-answer examiner-only marking sheet. Candidates and the public cannot call this.
create or replace function oasis_private.bbc_exam_detail(p_attempt_id uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare a public.exam_attempts%rowtype; result jsonb;
begin
 if not oasis_private.can_manage('bbc') then raise exception 'Not authorised'; end if;
 select * into a from public.exam_attempts where id=p_attempt_id and submitted_at is not null;
 if not found then raise exception 'Submitted attempt not found'; end if;
 select coalesce(jsonb_agg(jsonb_build_object('number',n,'question',q->>'question',
  'candidate_answer',case when a.answers->>(q->>'id') ~ '^[0-5]$' then q->'options'->>((a.answers->>(q->>'id'))::int) else null end,
  'correct_answer',q->'options'->>((q->>'correct')::int),
  'mark',case when a.answers->>(q->>'id')=q->>'correct' then 1 else 0 end) order by n),'[]'::jsonb) into result
 from jsonb_array_elements(a.questions) with ordinality as x(q,n);
 return jsonb_build_object('candidate',a.candidate,'score',a.score,'total',jsonb_array_length(a.questions),'questions',result);
end $$;
revoke all on function oasis_private.bbc_exam_detail(uuid) from public,anon,authenticated;
grant execute on function oasis_private.bbc_exam_detail(uuid) to authenticated;
create or replace function public.bbc_exam_detail(p_attempt_id uuid) returns jsonb language sql security invoker set search_path='' as $$ select oasis_private.bbc_exam_detail(p_attempt_id) $$;
revoke all on function public.bbc_exam_detail(uuid) from public,anon,authenticated;
grant execute on function public.bbc_exam_detail(uuid) to authenticated;
