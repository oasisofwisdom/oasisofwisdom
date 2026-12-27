create or replace function oasis_private.bbc_portal_rounds()
returns jsonb language plpgsql security definer set search_path='' as $$
declare allowed jsonb;
begin
 if auth.uid() is null then raise exception 'Verified sign-in required' using errcode='42501';end if;
 allowed:=oasis_private.bbc_access('mine',null,null);
 return coalesce((select jsonb_agg((a-'code')||jsonb_build_object('category',e.category,'tie_breaker',e.source_exam_id is not null,'practice',e.category='Mock / practice','score_marks',case when a->>'score' is not null then (a->>'score')::int*5 end,'maximum_marks',case when a->>'total' is not null then (a->>'total')::int*5 end) order by e.opens_at,e.id)
 from jsonb_array_elements(allowed) a join public.exams e on e.id=(a->>'exam_id')::uuid
 where (e.published and e.closes_at>now() and a->>'submitted_at' is null) or a->>'submitted_at' is not null),'[]'::jsonb);
end $$;
create or replace function public.oasis_bbc_rounds() returns jsonb language sql set search_path='' as $$select oasis_private.bbc_portal_rounds()$$;
revoke all on function oasis_private.bbc_portal_rounds(),public.oasis_bbc_rounds() from public,anon,authenticated;
grant execute on function oasis_private.bbc_portal_rounds(),public.oasis_bbc_rounds() to authenticated;