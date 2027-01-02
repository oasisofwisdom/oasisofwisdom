-- Preserve the deployed worker definition; alter only the polling lease threshold.
do $$
declare f text; updated text;
begin
 select pg_get_functiondef('oasis_private.push_worker(text,text,jsonb)'::regprocedure) into f;
 updated:=replace(f, 'last_poll<now()-interval ''1 minute 45 seconds''', 'last_poll<now()-interval ''45 seconds''');
 if f=updated then raise exception 'Expected polling lease not found; inspect current function before changing it';end if;
 execute updated;
end $$;
select cron.alter_job(job_id:=jobid, schedule:='* * * * *') from cron.job where jobname='oasis-media-check-3m' and active;
