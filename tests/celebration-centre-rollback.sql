begin;
do $t$
declare graphics_id uuid:=gen_random_uuid(); media_id uuid:=gen_random_uuid(); comm_id uuid:=gen_random_uuid(); d date; j jsonb; denied boolean:=false;
begin
 if oasis_private.celebration_next('02-29','2027-02-27') <> '2027-02-28'::date or oasis_private.celebration_next('02-29','2027-03-01') <> '2028-02-29'::date or oasis_private.celebration_next('12-30','2026-12-30') <> '2026-12-30'::date or oasis_private.celebration_next('01-02','2026-12-30') <> '2027-01-02'::date or oasis_private.celebration_next('02-31','2026-12-30') is not null then raise exception 'Date calculation incorrect';end if;
 insert into auth.users(id,email,email_confirmed_at,created_at,updated_at,aud,role)
 values(graphics_id,'graphics-test-'||graphics_id||'@example.invalid',now(),now(),now(),'authenticated','authenticated'),
 (media_id,'media-test-'||media_id||'@example.invalid',now(),now(),now(),'authenticated','authenticated'),
 (comm_id,'comm-test-'||comm_id||'@example.invalid',now(),now(),now(),'authenticated','authenticated');
 insert into public.admin_roles(user_id,role,assigned_roles) values(graphics_id,'graphics',array['graphics']),(media_id,'media',array['media']),(comm_id,'communications',array['communications']);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',graphics_id,'role','authenticated','aal','aal1')::text,true);
 perform set_config('request.jwt.claim.sub',graphics_id::text,true);
 j:=public.oasis_celebration_overview();
 if not (j#>>'{roles,graphics}')::boolean or (j#>>'{roles,contact}')::boolean or (j#>>'{roles,notice}')::boolean then raise exception 'Graphics scope incorrect';end if;
 if exists(select 1 from jsonb_array_elements(j->'items') i cross join jsonb_array_elements(i->'people') p where p->>'phone' is not null or p->>'whatsapp' is not null or p->>'notice_user' is not null) then raise exception 'Graphics staff received contact details';end if;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',comm_id,'role','authenticated','aal','aal1')::text,true);
 perform set_config('request.jwt.claim.sub',comm_id::text,true);
 j:=public.oasis_celebration_overview();
 if (j#>>'{roles,graphics}')::boolean or (j#>>'{roles,contact}')::boolean or not (j#>>'{roles,notice}')::boolean then raise exception 'Communications scope incorrect';end if;
 if exists(select 1 from jsonb_array_elements(j->'items') i cross join jsonb_array_elements(i->'people') p where p->>'notice_user' is null or p->>'phone' is not null or p->>'whatsapp' is not null or (p->>'has_photo')::boolean) then raise exception 'Communications details exceeded existing scope';end if;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',media_id,'role','authenticated','aal','aal1')::text,true);
 perform set_config('request.jwt.claim.sub',media_id::text,true);
 begin perform public.oasis_celebration_overview();exception when insufficient_privilege then denied:=true;end;
 if not denied then raise exception 'Unrelated role allowed';end if;
 select min(due) into d from oasis_private.celebration_schedule(current_date);
 if d is not null then
  perform oasis_private.staff_celebration_reminders(d);perform oasis_private.staff_celebration_reminders(d);
  if (select count(*) from oasis_private.connect_notices where key='staff-celebration:'||graphics_id||':'||d and email_state='not_requested' and visitor_id is null)<>1 then raise exception 'Digest not deduplicated';end if;
  if exists(select 1 from oasis_private.connect_notices where user_id=media_id and key like 'staff-celebration:%') then raise exception 'Ineligible staff notified';end if;
 end if;
 if has_function_privilege('anon','public.oasis_celebration_overview()','execute') or has_function_privilege('authenticated','oasis_private.staff_celebration_reminders(date)','execute') then raise exception 'Excess privileges';end if;
end $t$;
select true as celebration_rollback_test_passed;
rollback;
