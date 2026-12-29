-- Bounded relay for approved, publicly published library PDFs only.
create table if not exists oasis_private.library_pdf_budget (
 day date primary key, bytes bigint not null default 0 check (bytes >= 0),
 requests integer not null default 0 check (requests >= 0)
);
alter table oasis_private.library_pdf_budget enable row level security;
revoke all on oasis_private.library_pdf_budget from public, anon, authenticated;
create or replace function oasis_private.library_pdf_reserve(p_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare p record; today date := (now() at time zone 'UTC')::date;
 size_limit bigint; day_bytes bigint; day_requests bigint; month_bytes bigint; month_requests bigint;
begin
 select drive_id,resource_key,file_bytes into p from oasis_private.library_publications
 where id=p_id and state='published';
 if not found or p.drive_id !~ '^[A-Za-z0-9_-]{10,150}$' then
  return jsonb_build_object('ok',false,'reason','unavailable');
 end if;
 if coalesce(p.file_bytes,0)>20971520 then return jsonb_build_object('ok',false,'reason','too_large'); end if;
 size_limit:=case when coalesce(p.file_bytes,0)>0 then least(20971520,greatest(65536,p.file_bytes+65536)) else 8388608 end;
 perform pg_catalog.pg_advisory_xact_lock(6134730,0);
 select coalesce(sum(bytes),0),coalesce(sum(requests),0) into month_bytes,month_requests
 from oasis_private.library_pdf_budget where day>=date_trunc('month',today)::date and day<=today;
 select coalesce(sum(bytes),0),coalesce(sum(requests),0) into day_bytes,day_requests
 from oasis_private.library_pdf_budget where day=today;
 if day_bytes+size_limit>50331648 or month_bytes+size_limit>402653184 or day_requests>=500 or month_requests>=5000 then
  return jsonb_build_object('ok',false,'reason','quota');
 end if;
 insert into oasis_private.library_pdf_budget(day,bytes,requests) values(today,size_limit,1)
 on conflict(day) do update set bytes=library_pdf_budget.bytes+excluded.bytes,requests=library_pdf_budget.requests+1;
 delete from oasis_private.library_pdf_budget where day<today-60;
 return jsonb_build_object('ok',true,'drive_id',p.drive_id,'resource_key',p.resource_key,'limit',size_limit);
end $$;
revoke all on function oasis_private.library_pdf_reserve(uuid) from public, anon, authenticated;
grant execute on function oasis_private.library_pdf_reserve(uuid) to service_role;
create or replace function public.oasis_library_pdf_reserve(p_id uuid)
returns jsonb language sql security invoker set search_path='' as $$ select oasis_private.library_pdf_reserve(p_id) $$;
revoke all on function public.oasis_library_pdf_reserve(uuid) from public, anon, authenticated;
grant execute on function public.oasis_library_pdf_reserve(uuid) to service_role;
notify pgrst, 'reload schema';