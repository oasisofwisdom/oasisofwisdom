begin;
alter table public.exams add column camera_enabled boolean not null default false, add column mic_enabled boolean not null default false, add column results_released boolean not null default false, add column source_exam_id uuid references public.exams(id) on delete restrict, add column tie_score integer check(tie_score>=0);
alter table public.exams add constraint bbc_tie_reference check((source_exam_id is null)=(tie_score is null));
drop index if exists public.bbc_unique_candidate_idx;
create unique index bbc_unique_tie_round on public.exams(source_exam_id,tie_score) where source_exam_id is not null;
alter table public.exam_questions add column is_reserve boolean not null default false;
alter table public.exam_attempts add column review_state text not null default 'pending' check(review_state in ('pending','cleared','invalidated')), add column review_note text not null default '',add column reviewed_by uuid references auth.users(id) on delete set null,add column reviewed_at timestamptz;
create table oasis_private.bbc_photos(attempt_id uuid not null references public.exam_attempts(id) on delete cascade, phase text not null check(phase in ('start','submit')),jpeg text not null check(length(jpeg)<=50000),created_at timestamptz not null default now(),primary key(attempt_id,phase));
alter table oasis_private.bbc_photos enable row level security;
revoke all on oasis_private.bbc_photos from public,anon,authenticated;
create index bbc_photos_retention on oasis_private.bbc_photos(created_at);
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
  update public.exam_attempts set secret=gen_random_uuid() where id=a.id returning * into a;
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
   where x.exam_id=e.id and not x.is_reserve
  ) s;
  if q is null or jsonb_array_length(q)=0 then raise exception 'No exam questions have been set'; end if;
  if jsonb_array_length(q)>200 then raise exception 'Exam exceeds 200 questions'; end if;
  insert into public.exam_attempts(exam_id,code_id,candidate,deadline,questions,integrity_enabled)
  values(e.id,c.id,c.candidate,least(e.closes_at,clock_timestamp()+make_interval(mins=>e.duration_minutes)),q,e.integrity_enabled) returning * into a;
  update public.exam_codes set used=true where id=c.id;
 end if;
 return jsonb_build_object('attempt',a.secret,'attempt_id',a.id,'camera_enabled',e.camera_enabled,'mic_enabled',e.mic_enabled,'title',e.title,'deadline',a.deadline,'server_time',clock_timestamp(),
  'revision',a.revision,'draft_answers',a.draft_answers,'integrity_enabled',a.integrity_enabled,'flag_count',jsonb_array_length(a.integrity_events),
  'questions',(select jsonb_agg(value-'correct') from jsonb_array_elements(a.questions)));
end $function$
;
CREATE OR REPLACE FUNCTION oasis_private.bbc_finalize(p_id uuid, p_auto boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare a public.exam_attempts%rowtype; points int;
begin
 select * into a from public.exam_attempts where id=p_id for update;
 if not found then raise exception 'Attempt not found'; end if;
 if a.submitted_at is null then
  select count(*) into points from jsonb_array_elements(a.questions) q where a.draft_answers->>(q->>'id')=q->>'correct';
  update public.exam_attempts set answers=draft_answers,score=points,submitted_at=least(clock_timestamp(),deadline),auto_submitted=p_auto where id=a.id returning * into a;
 end if;
 return jsonb_build_object('submitted',true,'score',case when exists(select 1 from public.exams e where e.id=a.exam_id and e.results_released) and a.review_state<>'invalidated' then a.score end,'review_state',a.review_state,'released',exists(select 1 from public.exams e where e.id=a.exam_id and e.results_released),'total',jsonb_array_length(a.questions),'auto_submitted',a.auto_submitted,'answered', (select count(*) from jsonb_object_keys(coalesce(a.answers,'{}'::jsonb))));
end $function$
;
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
 if action='accounts' then
  return coalesce((select jsonb_agg(jsonb_build_object('user_id',a.user_id,'name',a.display_name,'email',u.email,'state',a.state,'granted',c.id is not null and c.revoked_at is null,'used',coalesce(c.used,false)) order by a.display_name,u.email) from oasis_private.portal_accounts a join auth.users u on u.id=a.user_id left join public.exam_codes c on c.exam_id=p_exam_id and c.user_id=a.user_id where u.email_confirmed_at is not null and (a.state<>'declined' or c.id is not null)),'[]'::jsonb);
 elsif action='grant' then
  if exists(select 1 from public.exams e where e.id=p_exam_id and e.source_exam_id is not null and not exists(select 1 from public.exam_attempts x join public.exam_codes c on c.id=x.code_id where x.exam_id=e.source_exam_id and c.user_id=p_user_id and x.submitted_at is not null and x.score=e.tie_score and x.review_state<>'invalidated' and c.revoked_at is null)) then raise exception 'Only eligible tied participants may enter this round';end if;
  select a.display_name into candidate_name from oasis_private.portal_accounts a join auth.users u on u.id=a.user_id where a.user_id=p_user_id and a.state<>'declined' and u.email_confirmed_at is not null;
  if not found then raise exception 'Candidate needs a verified My Oasis profile'; end if;
  insert into public.exam_codes(exam_id,user_id,candidate) values(p_exam_id,p_user_id,candidate_name)
  on conflict(exam_id,user_id) where user_id is not null do update set revoked_at=null;
 elsif action='revoke' then
  update public.exam_codes set revoked_at=coalesce(revoked_at,now()) where exam_id=p_exam_id and user_id=p_user_id;
 else raise exception 'Unknown BBC access action'; end if;
 return '{"ok":true}'::jsonb;
end $function$
;
CREATE OR REPLACE FUNCTION oasis_private.bbc_audit(p_previous jsonb, p_events jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare result jsonb:=coalesce(p_previous,'[]'::jsonb); ev jsonb; evt_id text; evt_type text;
begin
 if p_events is null or jsonb_typeof(p_events) is distinct from 'array' or octet_length(p_events::text)>10000 then return result; end if;
 for ev in select value from jsonb_array_elements(p_events) limit 30 loop
  exit when jsonb_array_length(result)>=100;
  evt_id:=ev->>'id'; evt_type:=ev->>'type';
  if evt_id ~ '^[0-9a-fA-F-]{36}$' and evt_type in ('tab_hidden','fullscreen_exit','copy_attempt','paste_attempt','context_menu','resumed','connection_lost','camera_lost','microphone_lost','noise_activity','snapshot_missing') and not exists(select 1 from jsonb_array_elements(result) a where a->>'id'=evt_id) then
   result:=result||jsonb_build_array(jsonb_build_object('id',evt_id,'type',evt_type,'at',clock_timestamp()));
  end if;
 end loop;
 return result;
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
  raise exception 'Exam timing and fairness settings cannot change after a candidate has started';
 end if;
 if OLD.results_released and not NEW.results_released then raise exception 'Released results cannot be hidden again';end if;
 if NEW.results_released and not OLD.results_released then
  if NEW.closes_at>now() then raise exception 'Release results only after the examination closes';end if;
  if exists(select 1 from public.exam_attempts where exam_id=OLD.id and (submitted_at is null or (jsonb_array_length(integrity_events)>0 and review_state='pending'))) then raise exception 'Finalize expired attempts and review flagged results before release';end if;
 end if;
 return NEW;
end $function$
;
CREATE OR REPLACE FUNCTION oasis_private.bbc_exam_results(p_exam_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare pending record; result jsonb;
begin
 if not oasis_private.can_manage('bbc') then raise exception 'Not authorised'; end if;
 for pending in select id from public.exam_attempts where exam_id=p_exam_id and submitted_at is null and deadline<=clock_timestamp() loop
  perform oasis_private.bbc_finalize(pending.id,true);
 end loop;
 with rows as (
  select a.id,a.candidate,a.score,jsonb_array_length(a.questions) total,a.started_at,a.deadline,a.submitted_at,a.last_saved_at,a.auto_submitted,
   a.review_state,a.review_note,a.integrity_events,jsonb_array_length(a.integrity_events) flag_count,
   (select count(*) from jsonb_object_keys(case when a.submitted_at is null then a.draft_answers else coalesce(a.answers,'{}'::jsonb) end)) answered
  from public.exam_attempts a where exam_id=p_exam_id
 ), ranked as (
  select *, case when submitted_at is not null and review_state<>'invalidated' then rank() over(order by case when submitted_at is not null and review_state<>'invalidated' then score::numeric/nullif(total,0) end desc nulls last) end as rank,
   case when submitted_at is not null then round(100.0*score/nullif(total,0),2) end as percentage
  from rows
 )
 select coalesce(jsonb_agg(to_jsonb(r) order by rank nulls last,candidate),'[]'::jsonb) into result from ranked r;
 return result;
end $function$
;
CREATE OR REPLACE FUNCTION oasis_private.connect_prepare()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare today date:=(now() at time zone 'Africa/Lagos')::date;
begin
 delete from oasis_private.bbc_photos where created_at<now()-interval '30 days';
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
-- Old result-link endpoint cannot expose scores before release.
create or replace function oasis_private.bbc_link_owner() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if not exists(select 1 from public.exam_attempts x join public.exam_codes c on c.id=x.code_id join public.exams e on e.id=x.exam_id where x.id=new.attempt_id and c.user_id=new.user_id and c.revoked_at is null and e.results_released and x.review_state<>'invalidated') then raise exception 'Result is not released or is unavailable to this account'; end if;
 return new;
end $$;
-- No recording; only two small snapshots after an explicit browser permission and consent.
create or replace function oasis_private.bbc_photo(p_attempt uuid,p_phase text,p_jpeg text) returns jsonb language plpgsql security definer set search_path='' as $$
declare a public.exam_attempts%rowtype; b bytea;
begin
 select * into a from public.exam_attempts where secret=p_attempt;
 if not found or not oasis_private.bbc_may_access(a.code_id) then raise exception 'BBC session unavailable';end if;
 if not exists(select 1 from public.exams e where e.id=a.exam_id and e.camera_enabled) then raise exception 'Camera snapshots are disabled';end if;
 if p_phase not in ('start','submit') or p_jpeg is null or length(p_jpeg)>50000 or length(p_jpeg)<100 then raise exception 'Invalid snapshot';end if;
 if p_phase='start' and (a.submitted_at is not null or clock_timestamp()>a.deadline) then raise exception 'Start capture window closed';end if;
 if p_phase='submit' and (a.submitted_at is null or clock_timestamp()>a.submitted_at+interval '5 minutes') then raise exception 'Submission capture window closed';end if;
 b:=decode(p_jpeg,'base64');if substring(b from 1 for 3)<>decode('ffd8ff','hex') then raise exception 'JPEG required';end if;
 insert into oasis_private.bbc_photos(attempt_id,phase,jpeg) values(a.id,p_phase,p_jpeg) on conflict do nothing;
 return '{"ok":true}';
end $$;
create or replace function oasis_private.bbc_photo_review(p_attempt_id uuid) returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if not oasis_private.can_manage('bbc') then raise exception 'Not authorised';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('phase',phase,'jpeg',jpeg,'created_at',created_at) order by created_at) from oasis_private.bbc_photos where attempt_id=p_attempt_id and created_at>=now()-interval '30 days'),'[]'::jsonb);
end $$;
create or replace function oasis_private.bbc_review_attempt(p_attempt_id uuid,p_state text,p_note text) returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if not oasis_private.can_manage('bbc') then raise exception 'Not authorised';end if;
 if p_state not in ('cleared','invalidated','pending') or length(coalesce(p_note,''))>1000 or (p_state='invalidated' and length(trim(coalesce(p_note,'')))<5) then raise exception 'Provide a valid review decision and reason';end if;
 update public.exam_attempts set review_state=p_state,review_note=coalesce(p_note,''),reviewed_by=auth.uid(),reviewed_at=now() where id=p_attempt_id and submitted_at is not null;
 if not found then raise exception 'Submitted attempt not found';end if;
 return '{"ok":true}';
end $$;
create or replace function oasis_private.bbc_tiebreaker(p_exam_id uuid,p_score integer,p_opens_at timestamptz,p_closes_at timestamptz,p_duration integer) returns jsonb language plpgsql security definer set search_path='' as $$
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
 values(e.title||' — Tie-breaker ('||p_score||' marks)',e.category,e.description,p_opens_at,p_closes_at,p_duration,false,e.integrity_enabled,e.shuffle_options,e.camera_enabled,e.mic_enabled,e.id,p_score) returning id into child;
 insert into public.exam_questions(exam_id,question,options,correct,is_reserve) select child,question,options,correct,false from public.exam_questions where exam_id=e.id and is_reserve;
 insert into public.exam_codes(exam_id,user_id,candidate) select child,c.user_id,c.candidate from public.exam_attempts x join public.exam_codes c on c.id=x.code_id where x.exam_id=e.id and x.submitted_at is not null and x.score=p_score and x.review_state<>'invalidated' and c.user_id is not null and c.revoked_at is null;
 return jsonb_build_object('exam_id',child,'participants',candidates,'questions',n);
end $$;
revoke all on function oasis_private.bbc_photo(uuid,text,text) from public,anon,authenticated;
grant execute on function oasis_private.bbc_photo(uuid,text,text) to authenticated;
create or replace function public.bbc_photo(p_attempt uuid,p_phase text,p_jpeg text) returns jsonb language sql security invoker set search_path='' as $$ select oasis_private.bbc_photo(p_attempt,p_phase,p_jpeg) $$;
revoke all on function public.bbc_photo(uuid,text,text) from public,anon,authenticated;
grant execute on function public.bbc_photo(uuid,text,text) to authenticated;
revoke all on function oasis_private.bbc_photo_review(uuid) from public,anon,authenticated;
grant execute on function oasis_private.bbc_photo_review(uuid) to authenticated;
create or replace function public.bbc_photo_review(p_attempt_id uuid) returns jsonb language sql security invoker set search_path='' as $$ select oasis_private.bbc_photo_review(p_attempt_id) $$;
revoke all on function public.bbc_photo_review(uuid) from public,anon,authenticated;
grant execute on function public.bbc_photo_review(uuid) to authenticated;
revoke all on function oasis_private.bbc_review_attempt(uuid,text,text) from public,anon,authenticated;
grant execute on function oasis_private.bbc_review_attempt(uuid,text,text) to authenticated;
create or replace function public.bbc_review_attempt(p_attempt_id uuid,p_state text,p_note text) returns jsonb language sql security invoker set search_path='' as $$ select oasis_private.bbc_review_attempt(p_attempt_id,p_state,p_note) $$;
revoke all on function public.bbc_review_attempt(uuid,text,text) from public,anon,authenticated;
grant execute on function public.bbc_review_attempt(uuid,text,text) to authenticated;
revoke all on function oasis_private.bbc_tiebreaker(uuid,integer,timestamptz,timestamptz,integer) from public,anon,authenticated;
grant execute on function oasis_private.bbc_tiebreaker(uuid,integer,timestamptz,timestamptz,integer) to authenticated;
create or replace function public.bbc_tiebreaker(p_exam_id uuid,p_score integer,p_opens_at timestamptz,p_closes_at timestamptz,p_duration integer) returns jsonb language sql security invoker set search_path='' as $$ select oasis_private.bbc_tiebreaker(p_exam_id,p_score,p_opens_at,p_closes_at,p_duration) $$;
revoke all on function public.bbc_tiebreaker(uuid,integer,timestamptz,timestamptz,integer) from public,anon,authenticated;
grant execute on function public.bbc_tiebreaker(uuid,integer,timestamptz,timestamptz,integer) to authenticated;
commit;

