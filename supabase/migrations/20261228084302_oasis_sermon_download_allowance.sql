create schema if not exists oasis_private;
create table if not exists oasis_private.sermon_download_allowance (
 day date primary key, bytes bigint not null check (bytes>=0)
);
alter table oasis_private.sermon_download_allowance enable row level security;
revoke all on oasis_private.sermon_download_allowance from public,anon,authenticated;
create or replace function public.oasis_reserve_sermon_download(p_bytes bigint)
returns boolean language plpgsql security invoker set search_path = '' as $$
declare d date := (now() at time zone 'UTC')::date; monthly bigint; daily bigint;
begin
 if p_bytes is null or p_bytes<1 or p_bytes>100000000 then return false; end if;
 perform pg_advisory_xact_lock(738912645);
 select coalesce(sum(bytes),0) into monthly from oasis_private.sermon_download_allowance where day>=date_trunc('month',d)::date and day<=d;
 select coalesce(sum(bytes),0) into daily from oasis_private.sermon_download_allowance where day=d;
 if monthly+p_bytes>1000000000 or daily+p_bytes>200000000 then return false; end if;
 insert into oasis_private.sermon_download_allowance(day,bytes) values(d,p_bytes)
 on conflict(day) do update set bytes=oasis_private.sermon_download_allowance.bytes+excluded.bytes;
 return true;
end $$;
revoke all on function public.oasis_reserve_sermon_download(bigint) from public,anon,authenticated;
grant usage on schema oasis_private to service_role;
grant select,insert,update on oasis_private.sermon_download_allowance to service_role;
grant execute on function public.oasis_reserve_sermon_download(bigint) to service_role;
