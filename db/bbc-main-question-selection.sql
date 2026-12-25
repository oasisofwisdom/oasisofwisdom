begin;
alter table public.exams add constraint bbc_device_checks_integrity check(integrity_enabled or (not camera_enabled and not mic_enabled));
create or replace function oasis_private.bbc_select_main(p_exam_id uuid,p_main_ids uuid[]) returns jsonb language plpgsql security definer set search_path='' as $$
declare n integer;
begin
 if not oasis_private.can_manage('bbc') then raise exception 'Not authorised';end if;
 if p_main_ids is null or cardinality(p_main_ids) not between 1 and 200 then raise exception 'Choose 1–200 main questions';end if;
 perform id from public.exams where id=p_exam_id for update;
 if not found then raise exception 'Exam not found';end if;
 if exists(select 1 from public.exam_attempts where exam_id=p_exam_id) then raise exception 'Question selection is locked after the first attempt';end if;
 select count(*) into n from public.exam_questions where exam_id=p_exam_id and id=any(p_main_ids);
 if n<>cardinality(p_main_ids) then raise exception 'Invalid question selection';end if;
 update public.exam_questions set is_reserve=not(id=any(p_main_ids)) where exam_id=p_exam_id;
 return jsonb_build_object('main',n,'reserve',(select count(*) from public.exam_questions where exam_id=p_exam_id and is_reserve));
end $$;
revoke all on function oasis_private.bbc_select_main(uuid,uuid[]) from public,anon,authenticated;
grant execute on function oasis_private.bbc_select_main(uuid,uuid[]) to authenticated;
create or replace function public.bbc_select_main(p_exam_id uuid,p_main_ids uuid[]) returns jsonb language sql security invoker set search_path='' as $$ select oasis_private.bbc_select_main(p_exam_id,p_main_ids) $$;
revoke all on function public.bbc_select_main(uuid,uuid[]) from public,anon,authenticated;
grant execute on function public.bbc_select_main(uuid,uuid[]) to authenticated;
commit;
