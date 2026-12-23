-- pg_net/pg_cron are used exclusively by the server-side scheduler, never by public clients.
begin;
revoke all on schema net,cron from public,anon,authenticated;
revoke all on all functions in schema net,cron from public,anon,authenticated;
revoke all on all tables in schema net,cron from public,anon,authenticated;
revoke all on all sequences in schema net,cron from public,anon,authenticated;
commit;
