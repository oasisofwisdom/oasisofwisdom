-- A single small scheduled job prepares in-app notices and hands queued email to the protected Edge Function.
begin;
create extension if not exists pg_cron;
create extension if not exists pg_net;
create or replace function oasis_private.connect_tick() returns void language plpgsql security definer set search_path='' as $$
declare cfg oasis_private.connect_settings%rowtype;
begin
 perform oasis_private.connect_prepare();
 select * into cfg from oasis_private.connect_settings;
 if exists(select 1 from oasis_private.connect_notices n where n.email_state in ('queued','sending') and n.due_at<=now() and n.created_at>=now()-interval '48 hours' and (cfg.email_enabled or n.kind='test')) then
  perform net.http_post(
   url:='https://tltsqzyrznlbeblruxno.supabase.co/functions/v1/oasis-notifications',
   headers:=jsonb_build_object('Content-Type','application/json','x-oasis-worker',cfg.worker_token),
   body:='{}'::jsonb,timeout_milliseconds:=10000);
 end if;
end $$;
revoke all on function oasis_private.connect_tick() from public,anon,authenticated;
-- Job is harmless during setup: actual emails remain disabled until explicit owner activation.
select cron.schedule('oasis-connect-15m','*/15 * * * *','select oasis_private.connect_tick()');
commit;
