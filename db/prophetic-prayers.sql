-- Today in Prophecy: public published reels; staff-only publishing and member preferences.
create table if not exists oasis_private.prophetic_prayer_member (
 user_id uuid primary key references auth.users(id) on delete cascade,
 notifications_enabled boolean not null default true,
 saved text[] not null default '{}'
);
alter table oasis_private.prophetic_prayer_member enable row level security;
revoke all on oasis_private.prophetic_prayer_member from public,anon,authenticated;
alter table oasis_private.connect_notices drop constraint connect_notices_kind_check;
alter table oasis_private.connect_notices add constraint connect_notices_kind_check check
 (kind in ('account','profile','welcome','registration','programme','birthday','bbc','unit','test','sermon','manual','devotional','prophetic-prayer'));
create or replace function oasis_private.prophetic_prayer(a text,p jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid(); role_name text; local_day date:=(now() at time zone 'Africa/Lagos')::date;
 slug_value text; reel text; prayer_date date; prayer_title text; note text; old_row public.content%rowtype; inserted boolean:=false; n int:=0;
 pref oasis_private.prophetic_prayer_member%rowtype;
begin
 if uid is null or not exists(select 1 from auth.users u where u.id=uid and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)) then raise exception 'Sign in to My Oasis first.';end if;
 if a in ('preferences','notify','save_toggle') then
  insert into oasis_private.prophetic_prayer_member(user_id) values(uid) on conflict(user_id) do nothing;
  select * into pref from oasis_private.prophetic_prayer_member where user_id=uid for update;
  if a='notify' then update oasis_private.prophetic_prayer_member set notifications_enabled=coalesce((p->>'enabled')::boolean,true) where user_id=uid returning * into pref;
  elsif a='save_toggle' then
   slug_value:=p->>'slug';
   if not exists(select 1 from public.content where kind='daily-prayer' and slug=slug_value and published and payload?'facebook_url') then raise exception 'Prayer unavailable.';end if;
   if slug_value=any(pref.saved) then update oasis_private.prophetic_prayer_member set saved=array_remove(saved,slug_value) where user_id=uid returning * into pref;
   else update oasis_private.prophetic_prayer_member set saved=array_append(saved,slug_value) where user_id=uid returning * into pref;end if;
  end if;
  return jsonb_build_object('enabled',pref.notifications_enabled,'saved',to_jsonb(pref.saved));
 end if;
 role_name:=oasis_private.my_role();
 if role_name is null or role_name not in ('owner','editor','media','devotional') then raise exception 'This staff role cannot manage prophetic prayers.';end if;
 if a='list' then return coalesce((select jsonb_agg(to_jsonb(c) order by c.payload->>'date' desc,c.payload->>'added_at' desc) from public.content c where kind='daily-prayer' and payload?'facebook_url'),'[]'::jsonb);end if;
 if a='hide' then
  update public.content set published=false,updated_at=now() where kind='daily-prayer' and slug=p->>'slug' and payload?'facebook_url';
  if not found then raise exception 'Prayer not found.';end if;
  return jsonb_build_object('ok',true);
 end if;
 if a<>'publish' then raise exception 'Unknown action';end if;
 reel:=substring(trim(coalesce(p->>'url','')) from '^https://(?:www\.|m\.)?facebook\.com/reel/([0-9]{5,30})(?:[/?#].*)?$');
 if reel is null then raise exception 'Use the full public Facebook Reel URL (https://www.facebook.com/reel/...). Open a short Share link in Facebook first, then copy its full address.';end if;
 slug_value:='facebook-'||reel;
 prayer_title:=left(coalesce(nullif(trim(p->>'title'),''),'Today In Prophecy Prayer Altar'),200);
 prayer_date:=coalesce(nullif(p->>'date','')::date,local_day);
 if prayer_date>local_day then raise exception 'Prayer date cannot be in the future.';end if;
 note:=left(coalesce(p->>'description',''),20000);
 -- Serialise duplicates; the canonical reel ID is the primary identity.
 perform pg_advisory_xact_lock(hashtextextended(slug_value,0));
 select * into old_row from public.content where kind='daily-prayer' and slug=slug_value for update;
 inserted:=not found;
 if inserted then
  insert into public.content(kind,slug,title,description,payload,published)
   values('daily-prayer',slug_value,prayer_title,note,jsonb_build_object('facebook_url','https://www.facebook.com/reel/'||reel,'date',prayer_date,'date_source','prayer','added_at',now(),'author','Comfort Lola Fawenu'),true);
 else
  update public.content set title=prayer_title,description=note,payload=payload||jsonb_build_object('date',prayer_date,'date_source','prayer'),published=true,updated_at=now() where kind='daily-prayer' and slug=slug_value;
 end if;
 if inserted and prayer_date=local_day and coalesce((p->>'notify')::boolean,true) then
  insert into oasis_private.connect_notices(key,user_id,kind,title,body,email_state)
  select 'prophetic-prayer:'||slug_value||':'||a.user_id,a.user_id,'prophetic-prayer','Today in Prophecy: Daily Prayer',
  'Join Mummy G.O. at the Today In Prophecy Prayer Altar. Watch today’s prayer in My Oasis.','not_requested'
  from oasis_private.portal_accounts a join auth.users u on u.id=a.user_id and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)
  left join oasis_private.prophetic_prayer_member m on m.user_id=a.user_id
  where a.state='approved' and coalesce(m.notifications_enabled,true)
  on conflict(key) do nothing;
  get diagnostics n=row_count;
 end if;
 return jsonb_build_object('slug',slug_value,'new',inserted,'notifications_queued',n);
end $$;
revoke all on function oasis_private.prophetic_prayer(text,jsonb) from public,anon;
grant usage on schema oasis_private to authenticated;
grant execute on function oasis_private.prophetic_prayer(text,jsonb) to authenticated;
create or replace function public.oasis_prophetic_prayer(action text,payload jsonb default '{}'::jsonb)
returns jsonb language sql security invoker set search_path='' as $$select oasis_private.prophetic_prayer(action,payload)$$;
revoke all on function public.oasis_prophetic_prayer(text,jsonb) from public,anon;
grant execute on function public.oasis_prophetic_prayer(text,jsonb) to authenticated;
-- Imported archive: user confirmed the supplied order is oldest to newest; original dates unknown.
insert into public.content(kind,slug,title,description,payload,published)
select 'daily-prayer','facebook-'||id,title,'',jsonb_build_object('facebook_url','https://www.facebook.com/reel/'||id,'date','2027-01-01','date_source','added','added_at',('2027-01-01T12:00:00+01:00'::timestamptz + seq*interval '1 second'),'author','Comfort Lola Fawenu'),true
from (values ('1155293344007220','Today In Prophecy Prayer Altar',1),('2335474257232674','Today In Prophecy Prayer Altar',2),('1178039654599835','Today In Prophecy Prayer Altar 746',3),('1042571398863543','Today In Prophecy Prayer Altar',4)) v(id,title,seq)
on conflict(kind,slug) do nothing;

CREATE OR REPLACE FUNCTION oasis_private.push_worker(worker text, a text, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare outbox jsonb; id_value uuid; state_value text; d_id uuid; episode jsonb; episode_id text; episode_title text; published timestamptz; initialized boolean; active_live jsonb; was_new boolean; current_videos jsonb; live_state jsonb; known_podcasts jsonb;
begin
 if not exists(select 1 from oasis_private.connect_settings where worker_token=worker) then raise exception 'Worker denied' using errcode='42501';end if;
 if a='keys' then
  if p?'public_key' and p?'private_jwk' then insert into oasis_private.connect_push_keys(public_key,private_jwk) values(p->>'public_key',p->'private_jwk') on conflict(id) do nothing;end if;
  return coalesce((select jsonb_build_object('public_key',public_key,'private_jwk',private_jwk) from oasis_private.connect_push_keys),'null'::jsonb);
 elsif a='sermon_poll' then
  update oasis_private.connect_sermon_state set last_poll=now() where id and (last_poll is null or last_poll<now()-interval '1 minute 45 seconds');
  return jsonb_build_object('poll',found);
 elsif a='sermon_ingest' then
  if jsonb_typeof(p->'episodes') is distinct from 'array' or jsonb_array_length(p->'episodes') not between 1 and 50 then raise exception 'Invalid sermon feed';end if;
  select baseline_ready into initialized from oasis_private.connect_sermon_state where id for update;
  for episode in select value from jsonb_array_elements(p->'episodes') loop
   episode_id:=episode->>'id';episode_title:=left(trim(episode->>'title'),160);published:=(episode->>'published')::timestamptz;
   if not coalesce(episode_id ~ '^[0-9a-f]{64}$' and length(episode_title)>0 and published is not null,false) then continue;end if;
   insert into oasis_private.connect_sermon_seen(id,published) values(episode_id,published) on conflict do nothing;
   if found and initialized and published between now()-interval '48 hours' and now()+interval '15 minutes' then
    perform oasis_private.connect_notice('sermon:'||episode_id||':'||a.user_id,a.user_id,null,'sermon','New sermon on My Oasis',episode_title,false)
    from oasis_private.portal_accounts a where a.state<>'declined';
   end if;
  end loop;
  update oasis_private.connect_sermon_state set baseline_ready=true where id;
  return '{"ok":true}';
 elsif a='media_podcast_status' then
  update public.oasis_media_status set podcast_attempt_at=now(),podcast_ok=coalesce((p->>'ok')::boolean,false),podcast_checked_at=case when coalesce((p->>'ok')::boolean,false) then now() else podcast_checked_at end,
   podcast_episodes=case when coalesce((p->>'ok')::boolean,false) and jsonb_typeof(p->'catalogue')='array' and jsonb_array_length(p->'catalogue') between 1 and 50 then p->'catalogue' else podcast_episodes end,
   podcast_artwork=case when coalesce((p->>'ok')::boolean,false) and coalesce(p->>'artwork','') like 'https://%' then left(p->>'artwork',2000) else podcast_artwork end where id;
  return '{"ok":true}';
 elsif a='media_ingest' then
  if jsonb_typeof(p->'videos') is distinct from 'array' or jsonb_array_length(p->'videos')>100 then raise exception 'Invalid video metadata';end if;
  select videos,live,podcast_video_ids into current_videos,live_state,known_podcasts from public.oasis_media_status where id for update;
  if coalesce((p->>'podcast_playlist_ok')::boolean,false) and jsonb_typeof(p->'podcast_ids')='array' and jsonb_array_length(p->'podcast_ids') between 1 and 1000 then
   known_podcasts:=(select coalesce(jsonb_agg(distinct x),'[]'::jsonb) from jsonb_array_elements_text(known_podcasts || (p->'podcast_ids')) x where x ~ '^[A-Za-z0-9_-]{11}$');
   update public.oasis_media_status set podcast_video_ids=known_podcasts,podcast_playlist_checked_at=now() where id;
  end if;
  current_videos:=(select coalesce(jsonb_agg(v),'[]'::jsonb) from jsonb_array_elements(current_videos) v where not (known_podcasts ? (v->>'videoId')));
  initialized:=jsonb_array_length(current_videos)>0;
  active_live:=p->'live';
  for episode in select value from jsonb_array_elements(p->'videos') loop
   episode_id:=episode->>'id'; episode_title:=left(trim(episode->>'title'),220);
   if not coalesce(episode_id ~ '^[A-Za-z0-9_-]{11}$' and length(episode_title)>0 and (episode->>'source') in ('streams','videos'),false) then continue;end if;
   if known_podcasts ? episode_id then continue;end if;
   begin published:=(episode->>'published')::timestamptz; exception when others then continue;end;
   if published is null or published>now()+interval '15 minutes' then continue;end if;
   insert into oasis_private.connect_video_seen(id) values(episode_id) on conflict do nothing;
   was_new:=found;
   if was_new and initialized and published>=now()-interval '48 hours' and not coalesce((episode->>'live')::boolean,false) and episode_id is distinct from active_live->>'id' then
    perform oasis_private.connect_notice('video:'||episode_id||':'||a.user_id,a.user_id,null,'sermon','New video sermon or service',episode_title,false) from oasis_private.portal_accounts a where a.state<>'declined';
   end if;
   current_videos:=(select coalesce(jsonb_agg(v),'[]'::jsonb) from jsonb_array_elements(current_videos) v where v->>'videoId'<>episode_id) ||
    jsonb_build_array(jsonb_build_object('videoId',episode_id,'title',episode_title,'published',published,'source','youtube-live','channelSource',episode->>'source','age',left(coalesce(episode->>'age',''),60)));
  end loop;
  if active_live->>'status'='live' and coalesce(active_live->>'id' ~ '^[A-Za-z0-9_-]{11}$' and length(trim(active_live->>'title'))>0,false) then
   episode_id:=active_live->>'id';episode_title:=left(trim(active_live->>'title'),220);
   insert into oasis_private.connect_video_seen(id,live_notified) values(episode_id,true) on conflict(id) do update set live_notified=true where not oasis_private.connect_video_seen.live_notified;
   if found then
    perform oasis_private.connect_notice('live-video:'||episode_id||':'||a.user_id,a.user_id,null,'sermon','Oasis is live!',episode_title,false) from oasis_private.portal_accounts a where a.state<>'declined';
   end if;
   live_state:=jsonb_build_object('status','live','videoId',episode_id,'title',episode_title,'embeddable',coalesce((active_live->>'embeddable')::boolean,true),'checked_at',now());
  elsif active_live->>'status'='offline' then
   live_state:=jsonb_build_object('status','offline','checked_at',now());
  end if;
  update public.oasis_media_status set videos=(select coalesce(jsonb_agg(v order by (v->>'published')::timestamptz desc),'[]'::jsonb) from (select v from jsonb_array_elements(current_videos) v order by (v->>'published')::timestamptz desc limit 150) t),live=live_state,attempt_at=now(),streams_ok=coalesce((p->>'streams_ok')::boolean,false),uploads_ok=coalesce((p->>'uploads_ok')::boolean,false),video_checked_at=case when coalesce((p->>'streams_ok')::boolean,false) or coalesce((p->>'uploads_ok')::boolean,false) then now() else video_checked_at end where id;
  if coalesce((p->>'streams_ok')::boolean,false) or coalesce((p->>'uploads_ok')::boolean,false) then update oasis_private.connect_video_state set last_success=now(),baseline_ready=true where id;end if;
  return '{"ok":true}';
 elsif a='video_ingest' then
  if jsonb_typeof(p->'episodes') is distinct from 'array' or jsonb_array_length(p->'episodes') not between 1 and 50 then raise exception 'Invalid video feed';end if;
  select baseline_ready into initialized from oasis_private.connect_video_state where id for update;
  for episode in select value from jsonb_array_elements(p->'episodes') loop
   episode_id:=episode->>'id';episode_title:=left(trim(episode->>'title'),160);
   if not coalesce(episode_id ~ '^[A-Za-z0-9_-]{11}$' and length(episode_title)>0,false) then continue;end if;
   insert into oasis_private.connect_video_seen(id) values(episode_id) on conflict do nothing;
   if found and initialized then
    perform oasis_private.connect_notice('video:'||episode_id||':'||a.user_id,a.user_id,null,'sermon','New video sermon or service',episode_title,false)
    from oasis_private.portal_accounts a where a.state<>'declined' and exists(select 1 from oasis_private.connect_push_devices d where d.user_id=a.user_id and d.enabled);
   end if;
  end loop;
  update oasis_private.connect_video_state set baseline_ready=true,last_success=now() where id;
  return '{"ok":true}';
 elsif a='claim' then
  update oasis_private.connect_push_queue q set state='skipped' where q.state in ('queued','sending') and (q.created_at<now()-interval '24 hours' or exists(select 1 from oasis_private.connect_notices n where n.id=q.notice_id and n.key like 'live-video:%' and (q.created_at<now()-interval '5 minutes' or not exists(select 1 from public.oasis_media_status m where m.id and m.live->>'status'='live' and m.live->>'videoId'=split_part(n.key,':',2) and (m.live->>'checked_at')::timestamptz>now()-interval '5 minutes'))) or not exists(select 1 from oasis_private.connect_push_devices d join oasis_private.portal_accounts a on a.user_id=d.user_id and a.state<>'declined' join oasis_private.connect_notices n on n.id=q.notice_id where d.id=q.device_id and d.enabled and n.push_enabled and (n.kind<>'manual' or oasis_private.manual_recipient_ok(n.user_id,n.manual_member_id)) and (n.kind<>'sermon' or d.sermon_alerts) and (n.kind<>'unit' or oasis_private.unit_notice_recipient_ok(n.user_id,n.key)) and
    (not oasis_private.push_is_reminder(n.kind,n.key) or d.reminders or oasis_private.push_email_reminder_allowed(n.user_id,n.kind))));
  update oasis_private.connect_push_queue set state=case when tries>=3 then 'failed' else 'queued' end where state='sending' and last_attempt_at<now()-interval '15 minutes';
  with picked as (select q.id,d.endpoint,d.p256dh,d.auth_secret,
   case when d.previews and n.kind='unit' then n.title when d.previews and (n.kind in ('birthday','programme','registration','sermon','welcome','devotional','prophetic-prayer') or (n.kind='manual' and n.manual_preview) or (n.kind='test' and n.key like 'push-test:%') or (n.kind='bbc' and n.key like 'bbc-reminder:%')) then n.title else null end as title,
   case when d.previews and n.kind='unit' then 'Open My Oasis to read the department update.' when d.previews and (n.kind in ('birthday','programme','registration','sermon','welcome','devotional','prophetic-prayer') or (n.kind='manual' and n.manual_preview) or (n.kind='test' and n.key like 'push-test:%') or (n.kind='bbc' and n.key like 'bbc-reminder:%')) then n.body else null end as body,
   case when n.kind='sermon' then 'media' when n.kind='prophetic-prayer' then 'prophecy:'||split_part(n.key,':',2) else 'notifications' end as destination,
   (n.key like 'live-video:%') as is_live, case when n.key like 'live-video:%' then q.created_at+interval '5 minutes' else null end as expires_at
   from oasis_private.connect_push_queue q join oasis_private.connect_push_devices d on d.id=q.device_id join oasis_private.connect_notices n on n.id=q.notice_id
   where q.state='queued' and n.due_at<=now() and q.tries<3 and d.enabled and (n.kind<>'unit' or oasis_private.unit_notice_recipient_ok(n.user_id,n.key)) and (q.last_attempt_at is null or q.last_attempt_at<now()-case when n.key like 'live-video:%' then interval '1 minute' else interval '15 minutes' end) order by (n.key like 'live-video:%') desc,q.created_at limit 12 for update of q skip locked),
  claimed as (update oasis_private.connect_push_queue q set state='sending',tries=q.tries+1,last_attempt_at=now() from picked p where q.id=p.id returning q.id,q.tries,p.endpoint,p.p256dh,p.auth_secret,p.title,p.body,p.destination,p.is_live,p.expires_at)
  select coalesce(jsonb_agg(to_jsonb(c)),'[]') into outbox from claimed c;return outbox;
 elsif a='finish' then
  id_value:=(p->>'id')::uuid;state_value:=p->>'state';
  if state_value not in ('sent','gone','retry','failed') then raise exception 'Invalid delivery result';end if;
  update oasis_private.connect_push_queue set delivery_mode=case when p->>'mode' in ('preview','private','missing_keys','encryption_failed') then p->>'mode' else delivery_mode end,state=case when state_value='sent' then 'sent' when state_value='retry' and tries<3 then 'queued' else 'failed' end
  where id=id_value and state='sending' and tries=(p->>'attempt')::int returning device_id into d_id;
  if state_value='gone' and d_id is not null then update oasis_private.connect_push_devices set enabled=false,p256dh=null,auth_secret=null,previews=false,sermon_alerts=false,reminders=false where id=d_id;end if;
  return '{"ok":true}';
 end if;raise exception 'Worker action unavailable';
end $function$
;
CREATE OR REPLACE FUNCTION oasis_private.native_push_worker(worker text, a text, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare result jsonb; qid uuid; st text;
begin
 if worker is null or not exists(select 1 from oasis_private.connect_settings where worker_token=worker) then raise exception 'Worker denied' using errcode='42501';end if;
 if a='ready' then insert into oasis_private.native_push_health(id,ready_at) values(true,now()) on conflict(id) do update set ready_at=excluded.ready_at;return '{"ok":true}';
 elsif a='claim' then
  insert into oasis_private.native_push_queue(notice_id,token,recipient)
   select n.id,d.token,n.user_id from oasis_private.connect_notices n join oasis_private.native_push_devices d on d.user_id=n.user_id
   where n.due_at>now()-interval '24 hours' and n.push_enabled and d.enabled and oasis_private.native_push_eligible(n,d) on conflict do nothing;
  update oasis_private.native_push_queue q set state='skipped' where q.state in ('queued','sending') and (q.created_at<now()-interval '24 hours' or not exists(select 1 from oasis_private.connect_notices n join oasis_private.native_push_devices d on d.token=q.token and d.user_id=q.recipient where n.id=q.notice_id and oasis_private.native_push_eligible(n,d)));
  update oasis_private.native_push_queue set state=case when tries>=3 then 'failed' else 'queued' end where state='sending' and attempted_at<now()-interval '5 minutes';
  with selected as (
   select q.id,q.token,q.notice_id,n.kind,case when n.kind='prophetic-prayer' then split_part(n.key,':',2) else '' end as prayer_slug,n.due_at,n.key like 'live-video:%' as live,
    case when n.kind='test' and n.key like 'push-test:%' then 'My Oasis notification test' when d.previews then left(n.title,180) else 'My Oasis' end as title,
    case when n.kind='test' and n.key like 'push-test:%' then 'Your church notification test has arrived.' when d.previews then left(n.body,250) else 'You have a new church notification. Open My Oasis to read it.' end as body
   from oasis_private.native_push_queue q join oasis_private.connect_notices n on n.id=q.notice_id join oasis_private.native_push_devices d on d.token=q.token and d.user_id=q.recipient
   where q.state='queued' and q.tries<3 and (q.attempted_at is null or q.attempted_at<now()-interval '1 minute') and oasis_private.native_push_eligible(n,d)
   order by (n.key like 'live-video:%') desc,q.created_at limit 40 for update of q skip locked
  ), claimed as (
   update oasis_private.native_push_queue q set state='sending',attempted_at=now(),tries=q.tries+1 from selected s where q.id=s.id returning q.id,q.tries,s.token,s.notice_id,s.kind,s.prayer_slug,s.due_at,s.live,s.title,s.body
  ) select coalesce(jsonb_agg(to_jsonb(c)),'[]') into result from claimed c;
  return result;
 elsif a='finish' then
  qid:=(p->>'id')::uuid;st:=p->>'state';
  if st not in ('sent','gone','retry','failed') then raise exception 'Invalid result';end if;
  if st='gone' then update oasis_private.native_push_devices d set enabled=false,previews=false,invalidated_at=now() from oasis_private.native_push_queue q where q.id=qid and q.token=d.token and q.recipient=d.user_id and q.state='sending' and q.tries=(p->>'attempt')::int;end if;
  update oasis_private.native_push_queue set last_result=st,state=case when st='sent' then 'sent' when st='retry' and tries<3 then 'queued' else 'failed' end where id=qid and state='sending' and tries=(p->>'attempt')::int;
  return '{"ok":true}';
 end if;raise exception 'Unsupported action';
end $function$
;

