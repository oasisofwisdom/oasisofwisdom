begin;
-- Private evidence is intentionally not directly readable or writable through the Data API.
create policy bbc_photos_deny_direct on oasis_private.bbc_photos for all to authenticated using (false) with check(false);
-- Daily deletion, independent of notification jobs; no additional external service.
select cron.schedule('oasis-bbc-photo-retention','15 3 * * *',$job$delete from oasis_private.bbc_photos where created_at<now()-interval '30 days'$job$);
commit;
