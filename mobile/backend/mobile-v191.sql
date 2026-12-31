-- Allow the maintenance release while preserving existing private metrics authorization.
create or replace function oasis_private.app_metric_dispatch(a text,p jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare d date:=(now() at time zone 'Africa/Lagos')::date;cl text:=p->>'client';ver text:=p->>'version';ev text:=p->>'event';f date;
begin
 if jsonb_typeof(p) is distinct from 'object' or octet_length(p::text)>500 then raise exception 'Invalid request';end if;
 if a='record' then
  if cl not in ('android','ios','pwa') or ver is null or ver not in ('1.9.0','1.9.1') or ev not in ('launch','home','media','grow','events','profile','search','notes','bible','calendar','resume','js_error') or cl is null or ev is null then raise exception 'Invalid metric';end if;
  insert into oasis_private.app_daily_metrics(day,client,version,event) values(d,cl,ver,ev)
   on conflict(day,client,version,event) do update set total=least(oasis_private.app_daily_metrics.total+1,100000);
  return '{"ok":true}';
 elsif a='report' then
  if auth.uid() is null or oasis_private.my_role() is distinct from 'owner' or not oasis_private.mfa_ok() then raise exception 'Full access administrator required' using errcode='42501';end if;
  f:=greatest(d-89,coalesce((p->>'from')::date,d-29));
  return coalesce((select jsonb_agg(to_jsonb(j) order by j.client,j.event) from (select client,event,sum(total) total from oasis_private.app_daily_metrics where day between f and d group by client,event)j),'[]'::jsonb);
 end if;
 raise exception 'Unknown analytics action';
end $$;
