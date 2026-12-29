begin;
do $$
declare p uuid; d uuid; u uuid; today date:=(now() at time zone 'Africa/Lagos')::date; before_count bigint; report jsonb;
begin
 select id into p from oasis_private.library_publications where state='published' limit 1;
 if p is null then raise exception 'No published PDF available for rollback test';end if;
 select coalesce(sum(hits),0) into before_count from oasis_private.library_daily_activity where publication_id=p and kind='open' and day=today;
 if not public.oasis_library_count('open',p::text) or not public.oasis_library_count('engaged',p::text) or not public.oasis_library_count('download',p::text) or not public.oasis_library_count('catalog','') then raise exception 'Valid activity denied';end if;
 if public.oasis_library_count('open','invalid') or public.oasis_library_count('fake',p::text) or public.oasis_library_count('catalog',p::text) then raise exception 'Invalid activity accepted';end if;
 insert into oasis_private.library_publications(title,author,category,drive_id,state) values('Rollback only','Test','Sermon notes','rollback_reader_test_12345','draft') returning id into d;
 if public.oasis_library_count('open',d::text) then raise exception 'Draft activity accepted';end if;
 if not public.oasis_analytics_count('page_view','library','','mobile','direct') then raise exception 'Library page view failed';end if;
 select user_id into u from public.admin_roles where role='owner' limit 1;
 if u is null then raise exception 'Owner role missing';end if;
 perform set_config('request.jwt.claim.sub',u::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'role','authenticated','aal','aal2')::text,true);
 report:=public.oasis_analytics_report(today,today);
 if not (report ? 'website' and report ? 'media' and report ? 'library') then raise exception 'Incomplete report';end if;
 if (select (x->>'opens')::bigint from jsonb_array_elements(report->'library'->'publications') x where x->>'id'=p::text)<>before_count+1 then raise exception 'Publication counters incorrect';end if;
 if exists(select 1 from jsonb_array_elements(report->'library'->'publications') x where x->>'id'=d::text) then raise exception 'Draft exposed in report';end if;
 if has_table_privilege('anon','oasis_private.library_daily_activity','select') or has_function_privilege('anon','oasis_private.library_analytics(date,date)','execute') or has_function_privilege('anon','public.oasis_library_reader_configure(text)','execute') then raise exception 'Anonymous access too broad';end if;
 if not public.oasis_library_reader_configure('') then raise exception 'Owner reader settings access incorrect';end if;
end $$;
rollback;