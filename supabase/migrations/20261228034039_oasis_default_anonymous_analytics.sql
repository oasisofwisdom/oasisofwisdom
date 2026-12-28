-- Default first-party analytics: store only daily aggregate counters.
-- No visitor/browser ID, cookie, IP address, raw URL, full referrer or user account.
create table if not exists oasis_private.analytics_daily_counts (
 day date not null,
 kind text not null check(kind in ('page_view','video_open','live_open','podcast_play')),
 page text not null check(page in ('home','about','ministries','calendar','media','live','gallery','news','prophecy','resources','bible-plan','bible','connect','giving','search','radio','programs','prayer','updates','article')),
 item text not null,
 device text not null check(device in ('mobile','tablet','desktop','unknown')),
 source text not null check(source in ('direct','internal','google','facebook','instagram','whatsapp','youtube','other_search','other_referral')),
 hits integer not null default 1 check(hits between 1 and 100000),
 primary key(day,kind,page,item,device,source),
 check ((kind='page_view' and item='') or (kind in ('video_open','live_open') and page in ('home','media','live') and item ~ '^[A-Za-z0-9_-]{11}$') or (kind='podcast_play' and page in ('media','live','radio') and item ~ '^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$'))
);
alter table oasis_private.analytics_daily_counts enable row level security;
revoke all on oasis_private.analytics_daily_counts from public,anon,authenticated;

create or replace function oasis_private.analytics_count(p_kind text,p_page text,p_item text,p_device text,p_source text)
returns boolean language plpgsql security definer set search_path='' as $$
declare d date:=(now() at time zone 'Africa/Lagos')::date;
begin
 if p_kind is null or p_page is null or p_item is null or p_device is null or p_source is null
   or p_kind not in ('page_view','video_open','live_open','podcast_play')
   or p_page not in ('home','about','ministries','calendar','media','live','gallery','news','prophecy','resources','bible-plan','bible','connect','giving','search','radio','programs','prayer','updates','article')
   or p_device not in ('mobile','tablet','desktop','unknown')
   or p_source not in ('direct','internal','google','facebook','instagram','whatsapp','youtube','other_search','other_referral')
   or not ((p_kind='page_view' and p_item='') or (p_kind in ('video_open','live_open') and p_page in ('home','media','live') and p_item ~ '^[A-Za-z0-9_-]{11}$') or (p_kind='podcast_play' and p_page in ('media','live','radio') and p_item ~ '^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$')) then return false; end if;
 -- Limit automated abuse and database size without storing IPs or visitor IDs.
 perform pg_advisory_xact_lock(6134722,d-date '2000-01-01');
 if (select coalesce(sum(hits),0) from oasis_private.analytics_daily_counts where day=d)>=100000 then return false;end if;
 update oasis_private.analytics_daily_counts set hits=hits+1 where day=d and kind=p_kind and page=p_page and item=p_item and device=p_device and source=p_source;
 if found then return true;end if;
 if (select count(*) from oasis_private.analytics_daily_counts where day=d)>=1500 then return false;end if;
 insert into oasis_private.analytics_daily_counts(day,kind,page,item,device,source) values(d,p_kind,p_page,p_item,p_device,p_source);
 return true;
end $$;
revoke all on function oasis_private.analytics_count(text,text,text,text,text) from public,anon,authenticated;
grant execute on function oasis_private.analytics_count(text,text,text,text,text) to anon;
create or replace function public.oasis_analytics_count(p_kind text,p_page text,p_item text,p_device text,p_source text)
returns boolean language sql security invoker set search_path='' as $$
 select oasis_private.analytics_count(p_kind,p_page,p_item,p_device,p_source)
$$;
revoke all on function public.oasis_analytics_count(text,text,text,text,text) from public,anon,authenticated;
grant execute on function public.oasis_analytics_count(text,text,text,text,text) to anon;

-- Only the guarded report can read both sources; anonymous counts carry a null browser.
create or replace view oasis_private.analytics_all_activity with (security_invoker=true) as
 select day,browser,kind,page,item,device,source,hits from oasis_private.analytics_events
 union all
 select day,null::uuid as browser,kind,page,item,device,source,hits from oasis_private.analytics_daily_counts;
revoke all on oasis_private.analytics_all_activity from public,anon,authenticated;
create or replace function oasis_private.analytics_report(p_from date,p_to date)
returns jsonb language plpgsql stable security definer set search_path='' as $$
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
 'media',jsonb_build_object(
   'podcast_plays',coalesce((select sum(hits) from oasis_private.analytics_all_activity where day between p_from and p_to and kind='podcast_play'),0),
   'video_opens',coalesce((select sum(hits) from oasis_private.analytics_all_activity where day between p_from and p_to and kind='video_open'),0),
   'live_opens',coalesce((select sum(hits) from oasis_private.analytics_all_activity where day between p_from and p_to and kind='live_open'),0),
   'top',coalesce((select jsonb_agg(to_jsonb(x) order by x.total desc,x.item) from (select kind,item,sum(hits) total from oasis_private.analytics_all_activity where day between p_from and p_to and kind<>'page_view' group by kind,item order by total desc,item limit 20)x),'[]'::jsonb)
 ),
 'communication',jsonb_build_object(
   'subscribers',(select count(distinct user_id) from oasis_private.connect_push_devices where enabled),
   'devices',(select count(*) from oasis_private.connect_push_devices where enabled),
   'inbox_notices',(select count(*) from oasis_private.connect_notices where inbox_enabled and manual_cancelled_at is null and created_at>=start_at and created_at<end_at and due_at<=now()),
   'read_notices',(select count(*) from oasis_private.connect_notices where inbox_enabled and manual_cancelled_at is null and created_at>=start_at and created_at<end_at and due_at<=now() and read_at is not null),
   'emails_sent',(select count(*) from oasis_private.connect_notices where email_state='sent' and sent_at>=start_at and sent_at<end_at),
   'email_states',coalesce((select jsonb_agg(to_jsonb(x) order by x.total desc,x.label) from (select email_state label,count(*) total from oasis_private.connect_notices where created_at>=start_at and created_at<end_at and manual_cancelled_at is null group by email_state)x),'[]'::jsonb),
   'push_states',coalesce((select jsonb_agg(to_jsonb(x) order by x.total desc,x.label) from (select state label,count(*) total from oasis_private.connect_push_queue where created_at>=start_at and created_at<end_at group by state)x),'[]'::jsonb)
 ));
end $$;
revoke all on function oasis_private.analytics_report(date,date) from public, anon, authenticated;
grant execute on function oasis_private.analytics_report(date,date) to authenticated;
create or replace function public.oasis_analytics_report(p_from date,p_to date)
returns jsonb language sql stable security invoker set search_path='' as $$
 select oasis_private.analytics_report(p_from,p_to)
$$;
revoke all on function public.oasis_analytics_report(date,date) from public, anon, authenticated;
grant execute on function public.oasis_analytics_report(date,date) to authenticated;


select cron.schedule('oasis-analytics-retention','25 3 * * *',$job$delete from oasis_private.analytics_events where day < (now() at time zone 'Africa/Lagos')::date-399; delete from oasis_private.analytics_daily_counts where day < (now() at time zone 'Africa/Lagos')::date-399$job$);
