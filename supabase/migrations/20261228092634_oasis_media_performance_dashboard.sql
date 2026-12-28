-- Extend the existing anonymous daily aggregate (and its existing 400-day retention).
alter table oasis_private.analytics_daily_counts add column duration_seconds bigint not null default 0 check(duration_seconds>=0 and duration_seconds<=hits::bigint*14400);
alter table oasis_private.analytics_daily_counts drop constraint analytics_daily_counts_kind_check, drop constraint analytics_daily_counts_check;
alter table oasis_private.analytics_daily_counts add constraint analytics_daily_counts_kind_check check(kind in ('page_view','video_open','live_open','podcast_play','video_play','live_play','audio_download','audio_save','video_save','audio_duration','video_duration','live_duration')),
add constraint analytics_daily_counts_check check (
(kind='page_view' and item='') or
(kind in ('video_open','live_open','video_play','live_play','video_save','video_duration','live_duration') and page in ('home','media','live') and item ~ '^[A-Za-z0-9_-]{11}$') or
(kind in ('podcast_play','audio_download','audio_save','audio_duration') and page in ('media','live','radio') and item ~ '^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$')
), add constraint analytics_daily_counts_duration_check check ((kind in ('audio_duration','video_duration','live_duration') and duration_seconds>=hits) or (kind not in ('audio_duration','video_duration','live_duration') and duration_seconds=0));
-- No member or device identifier, no URL, no title, no arbitrary fields.
create or replace function oasis_private.media_activity(p_kind text,p_item text,p_seconds integer default 0)
returns boolean language plpgsql security definer set search_path='' as $$
declare d date:=(now() at time zone 'Africa/Lagos')::date;
begin
 if p_kind is null or p_item is null or p_seconds is null
 or p_kind not in ('audio_download','audio_save','video_save','audio_duration','video_duration','live_duration')
 or not ((p_kind in ('audio_download','audio_save','audio_duration') and p_item ~ '^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$') or
 (p_kind in ('video_save','video_duration','live_duration') and p_item ~ '^[A-Za-z0-9_-]{11}$'))
 or (case when p_kind in ('audio_duration','video_duration','live_duration') then p_seconds not between 1 and 14400 else p_seconds<>0 end) then return false;end if;
 perform pg_advisory_xact_lock(6134722,d-date '2000-01-01');
 if (select coalesce(sum(hits),0) from oasis_private.analytics_daily_counts where day=d)>=100000 then return false;end if;
 update oasis_private.analytics_daily_counts set hits=hits+1,duration_seconds=duration_seconds+p_seconds where day=d and kind=p_kind and page='media' and item=p_item and device='unknown' and source='direct';
 if found then return true;end if;
 if (select count(*) from oasis_private.analytics_daily_counts where day=d)>=1500 then return false;end if;
 insert into oasis_private.analytics_daily_counts(day,kind,page,item,device,source,duration_seconds) values(d,p_kind,'media',p_item,'unknown','direct',p_seconds);
 return true;
end $$;
revoke all on function oasis_private.media_activity(text,text,integer) from public,anon,authenticated;
grant execute on function oasis_private.media_activity(text,text,integer) to anon;
create or replace function public.oasis_media_activity(p_kind text,p_item text,p_seconds integer default 0)
returns boolean language sql security invoker set search_path='' as $$select oasis_private.media_activity(p_kind,p_item,p_seconds)$$;
revoke all on function public.oasis_media_activity(text,text,integer) from public,anon,authenticated;
grant execute on function public.oasis_media_activity(text,text,integer) to anon;

create or replace function oasis_private.media_performance(p_from date,p_to date)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare today date:=(now() at time zone 'Africa/Lagos')::date;
begin
 if auth.uid() is null or oasis_private.my_role() is distinct from 'owner' then raise exception 'Full access administrator required' using errcode='42501';end if;
 if p_from is null or p_to is null or p_to<p_from or p_to>today or p_from<today-399 or p_to-p_from>365 then raise exception 'Invalid date range' using errcode='22023';end if;
 return (with activity as (
 select day,item,kind,hits,0::bigint seconds from oasis_private.analytics_events where day between p_from and p_to and kind<>'page_view'
 union all
 select day,item,kind,hits,duration_seconds seconds from oasis_private.analytics_daily_counts where day between p_from and p_to and kind<>'page_view'
 ), by_recording as (
 select item,coalesce(sum(hits) filter(where kind='podcast_play'),0) podcast_plays,
 coalesce(sum(hits) filter(where kind='video_play'),0) video_plays,coalesce(sum(hits) filter(where kind='live_play'),0) live_plays,
 coalesce(sum(hits) filter(where kind='video_open'),0) video_opens,coalesce(sum(hits) filter(where kind='live_open'),0) live_opens,
 coalesce(sum(hits) filter(where kind='audio_download'),0) downloads,coalesce(sum(hits) filter(where kind in ('audio_save','video_save')),0) saves,
 coalesce(sum(hits) filter(where kind='audio_duration'),0) audio_samples,coalesce(sum(seconds) filter(where kind='audio_duration'),0) audio_seconds,
 coalesce(sum(hits) filter(where kind in ('video_duration','live_duration')),0) video_samples,coalesce(sum(seconds) filter(where kind in ('video_duration','live_duration')),0) video_seconds
 from activity group by item
 ), daily as (
 select day,coalesce(sum(hits) filter(where kind='podcast_play'),0) podcast_plays,
 coalesce(sum(hits) filter(where kind='video_play'),0) video_plays,coalesce(sum(hits) filter(where kind='live_play'),0) live_plays,
 coalesce(sum(hits) filter(where kind='audio_download'),0) downloads,coalesce(sum(hits) filter(where kind in ('audio_save','video_save')),0) saves
 from activity group by day
 )
 select jsonb_build_object(
 'podcast_plays',coalesce(sum(podcast_plays),0),'video_plays',coalesce(sum(video_plays),0),'live_plays',coalesce(sum(live_plays),0),
 'video_opens',coalesce(sum(video_opens),0),'live_opens',coalesce(sum(live_opens),0),
 'downloads',coalesce(sum(downloads),0),'saves',coalesce(sum(saves),0),
 'audio_samples',coalesce(sum(audio_samples),0),'audio_seconds',coalesce(sum(audio_seconds),0),
 'video_samples',coalesce(sum(video_samples),0),'video_seconds',coalesce(sum(video_seconds),0),
 'new_metrics_from','2026-12-28','recording_count',count(*),
 'recordings',coalesce((select jsonb_agg(to_jsonb(x) order by x.podcast_plays+x.video_plays+x.live_plays+x.downloads+x.saves desc,x.item) from (select * from by_recording order by podcast_plays+video_plays+live_plays+downloads+saves desc,video_opens+live_opens desc,item limit 500)x),'[]'::jsonb),
 'daily',coalesce((select jsonb_agg(to_jsonb(d) order by d.day) from daily d),'[]'::jsonb)
 ) from by_recording);
end $$;
revoke all on function oasis_private.media_performance(date,date) from public,anon,authenticated;
CREATE OR REPLACE FUNCTION oasis_private.analytics_report(p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare today date:=(now() at time zone 'Africa/Lagos')::date;
 start_at timestamptz; end_at timestamptz; prev date;
begin
 if auth.uid() is null or oasis_private.my_role() is distinct from 'owner' then raise exception 'Full access administrator required' using errcode='42501'; end if;
 if p_from is null or p_to is null or p_to<p_from or p_to>today or p_from<today-399 or p_to-p_from>365 then raise exception 'Choose a date range within the last 400 days (maximum 366 days)' using errcode='22023'; end if;
 start_at:=p_from::timestamp at time zone 'Africa/Lagos';
 end_at:=(p_to+1)::timestamp at time zone 'Africa/Lagos';
 prev:=p_from-(p_to-p_from+1);
 return jsonb_build_object(
 'from',p_from,'to',p_to,'today',today,
 'website',jsonb_build_object(
   'views',coalesce((select sum(hits) from oasis_private.analytics_all_activity where day between p_from and p_to and kind='page_view'),0),
   'browsers',(select count(distinct browser) from oasis_private.analytics_all_activity where day between p_from and p_to and kind='page_view'),
   'anonymous_views',coalesce((select sum(hits) from oasis_private.analytics_all_activity where browser is null and day between p_from and p_to and kind='page_view'),0),
   'opt_in_views',coalesce((select sum(hits) from oasis_private.analytics_all_activity where browser is not null and day between p_from and p_to and kind='page_view'),0),
   'previous_views',case when prev>=today-399 then coalesce((select sum(hits) from oasis_private.analytics_all_activity where day>=prev and day<p_from and kind='page_view'),0) else null end,
   'first_recorded',(select min(day) from oasis_private.analytics_all_activity),
   'daily',coalesce((select jsonb_agg(to_jsonb(x) order by x.day) from (select day,sum(hits) as views,count(distinct browser) as browsers from oasis_private.analytics_all_activity where day between p_from and p_to and kind='page_view' group by day)x),'[]'::jsonb),
   'pages',coalesce((select jsonb_agg(to_jsonb(x) order by x.total desc,x.label) from (select page label,sum(hits) total from oasis_private.analytics_all_activity where day between p_from and p_to and kind='page_view' group by page)x),'[]'::jsonb),
   'devices',coalesce((select jsonb_agg(to_jsonb(x) order by x.total desc,x.label) from (select device label,sum(hits) total from oasis_private.analytics_all_activity where day between p_from and p_to and kind='page_view' group by device)x),'[]'::jsonb),
   'sources',coalesce((select jsonb_agg(to_jsonb(x) order by x.total desc,x.label) from (select source label,sum(hits) total from oasis_private.analytics_all_activity where day between p_from and p_to and kind='page_view' group by source)x),'[]'::jsonb),
   'capped_days',(select count(*) from (select day from oasis_private.analytics_events where day between p_from and p_to group by day having count(*)>=1500 union select day from oasis_private.analytics_daily_counts where day between p_from and p_to group by day having count(*)>=1500 or sum(hits)>=100000)x)
 ),
 'membership',jsonb_build_object(
   'members',(select count(*) from public.members),
   'accounts',(select count(*) from oasis_private.portal_accounts),
   'verified_accounts',(select count(*) from oasis_private.portal_accounts a join auth.users u on u.id=a.user_id where u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)),
   'linked',(select count(*) from oasis_private.portal_accounts where state='approved' and member_id is not null),
   'missing_contact',(select count(*) from public.members where nullif(btrim(phone),'') is null and nullif(btrim(email),'') is null and nullif(btrim(details->>'whatsapp_phone'),'') is null),
   'missing_gender',(select count(*) from public.members where coalesce(details->>'gender','') not in ('Female','Male')),
   'new_accounts',(select count(*) from oasis_private.portal_accounts where created_at>=start_at and created_at<end_at),
   'account_states',coalesce((select jsonb_agg(to_jsonb(x) order by x.total desc,x.label) from (select state label,count(*) total from oasis_private.portal_accounts group by state)x),'[]'::jsonb),
   'gender',coalesce((select jsonb_agg(to_jsonb(x) order by x.total desc,x.label) from (select case when details->>'gender' in ('Female','Male') then details->>'gender' else 'Not recorded' end label,count(*) total from public.members group by 1)x),'[]'::jsonb),
   'groups',coalesce((select jsonb_agg(to_jsonb(x) order by x.total desc,x.label) from (select case when details->>'member_group' in ('Child','Teenager','Adult') then details->>'member_group' else 'Not recorded' end label,count(*) total from public.members group by 1)x),'[]'::jsonb),
   'growth',coalesce((select jsonb_agg(to_jsonb(x) order by x.day) from (select day,total from oasis_private.connect_member_snapshots where day between p_from and p_to)x),'[]'::jsonb),
   'departments',coalesce((select jsonb_agg(to_jsonb(x) order by x.total desc,x.label) from (select c.title label,count(distinct u.member_id) total from public.content c left join oasis_private.ops_units u on u.unit_slug=c.slug and u.status='active' where c.kind='ministry' and c.published group by c.slug,c.title)x),'[]'::jsonb)
 ),
 'church',jsonb_build_object(
   'visitors',(select count(*) from public.submissions where category='visitor' and status<>'archived' and created_at>=start_at and created_at<end_at),
   'membership_forms',(select count(*) from public.submissions where category='membership' and status<>'archived' and created_at>=start_at and created_at<end_at),
   'followup',coalesce((select jsonb_agg(to_jsonb(x) order by x.total desc,x.label) from (select case when f.state in ('new','assigned','contacted','returned','closed','in_progress','responded','resolved') then f.state else coalesce(s.followup_state,'new') end label,count(*) total from public.submissions s left join oasis_private.ops_followups f on f.visitor_id=s.id where s.category='visitor' and s.status<>'archived' and s.created_at>=start_at and s.created_at<end_at group by 1)x),'[]'::jsonb),
   'services',coalesce((select jsonb_agg(to_jsonb(x) order by x.day,x.label) from (select (e.starts_at at time zone 'Africa/Lagos')::date as day,e.title as label,count(p.id) filter(where p.attended_at is not null) total from oasis_private.ops_programmes e left join oasis_private.ops_participants p on p.programme_id=e.id where e.kind='service' and e.published and not e.archived and not e.attendance_test and e.attendance_complete and e.starts_at>=start_at and e.starts_at<end_at and e.starts_at<=now() group by e.id,e.title,e.starts_at)x),'[]'::jsonb),
   'events',coalesce((select jsonb_agg(to_jsonb(x) order by x.day,x.label) from (select (e.starts_at at time zone 'Africa/Lagos')::date as day,e.title as label,count(p.id) registered,count(p.id) filter(where p.attended_at is not null) attended,e.attendance_complete complete from oasis_private.ops_programmes e left join oasis_private.ops_participants p on p.programme_id=e.id where e.kind='event' and e.published and not e.archived and not e.attendance_test and e.starts_at>=start_at and e.starts_at<end_at group by e.id,e.title,e.starts_at,e.attendance_complete)x),'[]'::jsonb)
 ),
 'media',oasis_private.media_performance(p_from,p_to),
 'communication',jsonb_build_object(
   'subscribers',(select count(distinct user_id) from oasis_private.connect_push_devices where enabled),
   'devices',(select count(*) from oasis_private.connect_push_devices where enabled),
   'inbox_notices',(select count(*) from oasis_private.connect_notices where inbox_enabled and manual_cancelled_at is null and created_at>=start_at and created_at<end_at and due_at<=now()),
   'read_notices',(select count(*) from oasis_private.connect_notices where inbox_enabled and manual_cancelled_at is null and created_at>=start_at and created_at<end_at and due_at<=now() and read_at is not null),
   'emails_sent',(select count(*) from oasis_private.connect_notices where email_state='sent' and sent_at>=start_at and sent_at<end_at),
   'email_states',coalesce((select jsonb_agg(to_jsonb(x) order by x.total desc,x.label) from (select email_state label,count(*) total from oasis_private.connect_notices where created_at>=start_at and created_at<end_at and manual_cancelled_at is null group by email_state)x),'[]'::jsonb),
   'push_states',coalesce((select jsonb_agg(to_jsonb(x) order by x.total desc,x.label) from (select state label,count(*) total from oasis_private.connect_push_queue where created_at>=start_at and created_at<end_at group by state)x),'[]'::jsonb)
 ));
end $function$;

