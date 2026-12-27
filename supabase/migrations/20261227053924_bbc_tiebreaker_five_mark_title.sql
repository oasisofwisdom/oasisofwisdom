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
 if not found or e.closes_at>now() then raise exception 'Wait until the main round closes';end if;
 if p_opens_at<now() or p_closes_at<=p_opens_at or p_duration not between 1 and 180 then raise exception 'Choose valid future examination dates and duration';end if;
 for a in select id from public.exam_attempts where exam_id=p_exam_id and submitted_at is null loop perform oasis_private.bbc_finalize(a.id,true);end loop;
 select count(*) into n from public.exam_questions where exam_id=p_exam_id and is_reserve;
 if n=0 then raise exception 'No reserve questions selected';end if;
 select count(*) into candidates from public.exam_attempts x join public.exam_codes c on c.id=x.code_id where x.exam_id=p_exam_id and x.submitted_at is not null and x.score=p_score and x.review_state<>'invalidated' and c.user_id is not null and c.revoked_at is null;
 if candidates<2 then raise exception 'At least two eligible participants must have the selected tied score';end if;
 insert into public.exams(title,category,description,opens_at,closes_at,duration_minutes,published,integrity_enabled,shuffle_options,camera_enabled,mic_enabled,source_exam_id,tie_score)
 values(e.title||' — Tie-breaker ('||(p_score*5)||' marks)',e.category,e.description,p_opens_at,p_closes_at,p_duration,false,e.integrity_enabled,e.shuffle_options,e.camera_enabled,e.mic_enabled,e.id,p_score) returning id into child;
 insert into public.exam_questions(exam_id,question,options,correct,is_reserve) select child,question,options,correct,false from public.exam_questions where exam_id=e.id and is_reserve;
 insert into public.exam_codes(exam_id,user_id,candidate) select child,c.user_id,c.candidate from public.exam_attempts x join public.exam_codes c on c.id=x.code_id where x.exam_id=e.id and x.submitted_at is not null and x.score=p_score and x.review_state<>'invalidated' and c.user_id is not null and c.revoked_at is null;
 return jsonb_build_object('exam_id',child,'participants',candidates,'questions',n);
end $function$
;