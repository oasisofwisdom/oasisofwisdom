-- Permanent deletion is a separate, owner-only operation. Existing unused-exam
-- deletion and archive rules remain in force for direct requests and organisers.
-- Use an exact exam-scoped transaction marker, set only after the typed
-- confirmation and preview have been validated. Do not disable any triggers.
create or replace function oasis_private.bbc_exam_lifecycle_guard()
returns trigger language plpgsql security definer set search_path='' as $$
declare confirmed_delete boolean;
begin
 if tg_op='DELETE' then
  confirmed_delete:=coalesce(oasis_private.my_role()='owner' and auth.uid() is not null
    and current_setting('oasis.bbc_permanent_delete_exam',true)=old.id::text,false);
  if exists(select 1 from public.exams c where c.source_exam_id=old.id) then
   raise exception 'Delete linked tie-breaker rounds individually before deleting this examination';
  end if;
  if old.published and old.closes_at>clock_timestamp() then
   raise exception 'Unpublish, archive or close the exam before deleting';
  end if;
  if not confirmed_delete and (old.results_released
   or exists(select 1 from public.exam_attempts a where a.exam_id=old.id)
   or exists(select 1 from public.exam_codes c where c.exam_id=old.id and c.used)) then
   raise exception 'This exam has attempts or results. Archive it, or use the full-access permanent-delete confirmation';
  end if;
  if confirmed_delete and exists(select 1 from public.exam_attempts a where a.exam_id=old.id and a.submitted_at is null and a.deadline>clock_timestamp()) then
   raise exception 'Close the examination before deleting active attempts';
  end if;
  return old;
 end if;
 if new.archived_at is not null and old.archived_at is null then
  if old.published and clock_timestamp()>=old.opens_at and clock_timestamp()<old.closes_at then raise exception 'Close the examination before archiving';end if;
  if exists(select 1 from public.exam_attempts a where a.exam_id=old.id and a.submitted_at is null) then raise exception 'Finalize attempts before archiving';end if;
 end if;
 return new;
end $$;
revoke all on function oasis_private.bbc_exam_lifecycle_guard() from public,anon,authenticated;

create or replace function oasis_private.bbc_permanent_delete(
 p_exam_id uuid,p_confirmation text default null,p_expected jsonb default null
) returns jsonb language plpgsql security definer set search_path='' as $$
declare
 e public.exams%rowtype;
 preview jsonb;
 blocked text;
 linked integer;
 previous_marker text;
 removed integer;
begin
 if auth.uid() is null or oasis_private.my_role() is distinct from 'owner' or not oasis_private.mfa_ok() then
  raise exception 'Full-access administrator verification required' using errcode='42501';
 end if;
 -- Match the participant-start lock order (code first, exam second).
 if p_confirmation is not null then
  if p_confirmation<>'DELETE' or p_expected is null or jsonb_typeof(p_expected)<>'object' then
   raise exception 'Review the deletion preview and type DELETE to confirm';
  end if;
  perform 1 from public.exam_codes where exam_id=p_exam_id order by id for update;
  select * into e from public.exams where id=p_exam_id for update;
 else
  select * into e from public.exams where id=p_exam_id;
 end if;
 if not found then raise exception 'Examination not found. Refresh the list.';end if;
 if p_confirmation is not null then
  perform 1 from public.exam_attempts where exam_id=e.id order by id for update;
 end if;
 select count(*) into linked from public.exams where source_exam_id=e.id;
 if linked>0 then
  blocked:='Delete the linked tie-breaker rounds individually first.';
 elsif e.published and e.closes_at>clock_timestamp() then
  blocked:='Close an open examination, or archive/unpublish a scheduled one, before permanently deleting it.';
 elsif exists(select 1 from public.exam_attempts where exam_id=e.id and submitted_at is null and deadline>clock_timestamp()) then
  blocked:='Close the examination and finalize active attempts before permanently deleting it.';
 end if;
 preview:=jsonb_build_object(
  'exam_id',e.id,'title',e.title,'published',e.published,'archived',e.archived_at is not null,
  'results_released',e.results_released,'linked_rounds',linked,'blocked_reason',blocked,
  'questions',(select count(*) from public.exam_questions where exam_id=e.id),
  'access_grants',(select count(*) from public.exam_codes where exam_id=e.id),
  'attempts',(select count(*) from public.exam_attempts where exam_id=e.id),
  'submitted_results',(select count(*) from public.exam_attempts where exam_id=e.id and submitted_at is not null),
  'linked_results',(select count(*) from oasis_private.ops_bbc_links l join public.exam_attempts a on a.id=l.attempt_id where a.exam_id=e.id),
  'integrity_photos',(select count(*) from oasis_private.bbc_photos b join public.exam_attempts a on a.id=b.attempt_id where a.exam_id=e.id),
  'notices',(select count(*) from oasis_private.connect_notices n where n.kind='bbc' and (n.key like 'bbc-reminder:'||e.id::text||':%' or n.key in (select 'bbc-result:'||a.id::text from public.exam_attempts a where a.exam_id=e.id)))
 );
 if p_confirmation is null then return preview;end if;
 if blocked is not null then raise exception '%',blocked;end if;
 if p_expected is distinct from preview then raise exception 'The examination or its associated records changed. Close this dialog and review the new deletion preview.';end if;
 -- Clear only this exam's reminders and linked-result notices. Their queued
 -- deliveries cascade; previously delivered external messages cannot be recalled.
 delete from oasis_private.connect_notices n
 where n.kind='bbc' and (
  n.key like 'bbc-reminder:'||e.id::text||':%'
  or n.key in (select 'bbc-result:'||a.id::text from public.exam_attempts a where a.exam_id=e.id)
 );
 -- Remove attempts first so their result links and integrity photos cascade and
 -- the question-bank fairness guard no longer sees attempts during exam deletion.
 delete from public.exam_attempts where exam_id=e.id;
 previous_marker:=current_setting('oasis.bbc_permanent_delete_exam',true);
 perform set_config('oasis.bbc_permanent_delete_exam',e.id::text,true);
 delete from public.exams where id=e.id;
 get diagnostics removed=row_count;
 perform set_config('oasis.bbc_permanent_delete_exam',coalesce(previous_marker,''),true);
 if removed<>1 then raise exception 'Examination could not be deleted';end if;
 -- Existing exam audit trigger records the actor, exam ID and DELETE, not the
 -- deleted score/answers. No other exam, account or registration is removed.
 return jsonb_build_object('exam_id',e.id,'status','permanently_deleted');
end $$;
revoke all on function oasis_private.bbc_permanent_delete(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function oasis_private.bbc_permanent_delete(uuid,text,jsonb) to authenticated;

create or replace function public.bbc_permanent_delete(
 p_exam_id uuid,p_confirmation text default null,p_expected jsonb default null
) returns jsonb language sql security invoker set search_path='' as $$
 select oasis_private.bbc_permanent_delete(p_exam_id,p_confirmation,p_expected)
$$;
revoke all on function public.bbc_permanent_delete(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.bbc_permanent_delete(uuid,text,jsonb) to authenticated;
