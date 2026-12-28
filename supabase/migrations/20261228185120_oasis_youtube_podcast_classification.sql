-- Public YouTube metadata only. No media or member records are deleted.
alter table public.oasis_media_status add column if not exists podcast_video_ids jsonb not null default '[]'::jsonb;
alter table public.oasis_media_status add column if not exists podcast_playlist_checked_at timestamptz;
update public.oasis_media_status set podcast_video_ids=(select coalesce(jsonb_agg(distinct x),'[]'::jsonb) from jsonb_array_elements_text(podcast_video_ids || '["fDwXiIs3TsQ","SGYtVqPeh3c","fShJiZ53mWw","6vGtfBjlT58","tIYzWIS-dP0","v8swp5-2zK8","qBoIU4EYIvg","MONCdYr2Etg","J-0bIdEUEEo","v57o4Pkq62g","qOHHc61-_3s","BXDxaM8hEgE","r67JwLlyUW0","smoGSPwEX5Q","O8wl3xianto","WfqBxZ4Jj6c","qs5-8UP_fRI","G4RRCBAlEBM","hptopbDrzhk","hxN1WJMyR5g","_hoMbp_X3xY","-2Dpg9N8nhc","-D29sbzVAMo","80SmpF4jQxo","_NSTM6Y9120","r4B_21rp5es","Tt7-Nar0-Qg","CAmHE6Hwrqc","7WmlDjc80ww","F4ZVY_RspC8","mAImSVuYxKg","gn18WHO4x8c","5U82yjJtCGk","nhfQSpqfTvc","uhIJ7P59HSQ","sgQZrRwyZmw","9Rtu3yShZ30","rambgYfrc5U","UY_289is0gU","GQH3oOh2_bM","wI3gJq1YbtA","oofY4jW0yGk","o2AkV4_N0YE","ZP4cKzDa4zM","PgwhZmJ5RZc","xNY9ZaPRUmA","EP9ZTdegjMY","YjWKi_gu7OY","_fQeXdqHxA4","hGakH8Ahf9E","4kADWKjhEu4","MEk1uO1zwu4","TJ2r06GfDOk","-PWWIYTtuv4","LesnbCVAuw4","iaTYfFt8CW4","stY44gHew2E","AuKUdKsEjeE","O0RGogwmutI","D8mcAh1rtL4","Rw1EakBhMNU","X158Q_wXBD8","oPvy6GuuQEk","UUj3PJXdoEM","yEgf3JO8KuU","QMeec-HgO38","8eaKXfA1SEU","Js2amY_bIy8","Vbj-Fei6H2w","iQBQuePnuwo","EfE-iMVz3Ss","KUnQZG3lmRU","1c1qJO38OKA","P66NZa-fBTM","5zAdRIWdLDw","3VcRfd_P_7Y","ED87NDdVfVs","6o3vX_x6alA","v5a2FdVKRDA","dHZ0L_SViBc","OnIMxyjLYUs","sEZ06GZMrAc","mCQ0T4R0TSE","2ycwWPpII5c","h5ICg_750ho","sdppOBsnm58","eTFQVhlrCJo","YNnZ4rIjHw4","mt9d3NvdBHk","oAAaSsW1dus"]'::jsonb) x);
update public.oasis_media_status set videos=(select coalesce(jsonb_agg(v),'[]'::jsonb) from jsonb_array_elements(videos) v where not (podcast_video_ids ? (v->>'videoId')));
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
  update oasis_private.connect_sermon_state set last_poll=now() where id and (last_poll is null or last_poll<now()-interval '2 minutes 45 seconds');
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
  update public.oasis_media_status set podcast_attempt_at=now(),podcast_ok=coalesce((p->>'ok')::boolean,false),podcast_checked_at=case when coalesce((p->>'ok')::boolean,false) then now() else podcast_checked_at end where id;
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
  update oasis_private.connect_push_queue q set state='skipped' where q.state in ('queued','sending') and (q.created_at<now()-interval '24 hours' or not exists(select 1 from oasis_private.connect_push_devices d join oasis_private.portal_accounts a on a.user_id=d.user_id and a.state<>'declined' join oasis_private.connect_notices n on n.id=q.notice_id where d.id=q.device_id and d.enabled and n.push_enabled and (n.kind<>'manual' or oasis_private.manual_recipient_ok(n.user_id,n.manual_member_id)) and (n.kind<>'sermon' or d.sermon_alerts) and (n.kind<>'unit' or oasis_private.unit_notice_recipient_ok(n.user_id,n.key)) and
    (not oasis_private.push_is_reminder(n.kind,n.key) or d.reminders or oasis_private.push_email_reminder_allowed(n.user_id,n.kind))));
  update oasis_private.connect_push_queue set state=case when tries>=3 then 'failed' else 'queued' end where state='sending' and last_attempt_at<now()-interval '15 minutes';
  with picked as (select q.id,d.endpoint,d.p256dh,d.auth_secret,
   case when d.previews and n.kind='unit' then n.title when d.previews and (n.kind in ('birthday','programme','registration','sermon','welcome') or (n.kind='manual' and n.manual_preview) or (n.kind='test' and n.key like 'push-test:%') or (n.kind='bbc' and n.key like 'bbc-reminder:%')) then n.title else null end as title,
   case when d.previews and n.kind='unit' then 'Open My Oasis to read the department update.' when d.previews and (n.kind in ('birthday','programme','registration','sermon','welcome') or (n.kind='manual' and n.manual_preview) or (n.kind='test' and n.key like 'push-test:%') or (n.kind='bbc' and n.key like 'bbc-reminder:%')) then n.body else null end as body,
   case when n.kind='sermon' then 'media' else 'notifications' end as destination
   from oasis_private.connect_push_queue q join oasis_private.connect_push_devices d on d.id=q.device_id join oasis_private.connect_notices n on n.id=q.notice_id
   where q.state='queued' and n.due_at<=now() and q.tries<3 and d.enabled and (n.kind<>'unit' or oasis_private.unit_notice_recipient_ok(n.user_id,n.key)) and (q.last_attempt_at is null or q.last_attempt_at<now()-interval '15 minutes') order by q.created_at limit 12 for update of q skip locked),
  claimed as (update oasis_private.connect_push_queue q set state='sending',tries=q.tries+1,last_attempt_at=now() from picked p where q.id=p.id returning q.id,q.tries,p.endpoint,p.p256dh,p.auth_secret,p.title,p.body,p.destination)
  select coalesce(jsonb_agg(to_jsonb(c)),'[]') into outbox from claimed c;return outbox;
 elsif a='finish' then
  id_value:=(p->>'id')::uuid;state_value:=p->>'state';
  if state_value not in ('sent','gone','retry','failed') then raise exception 'Invalid delivery result';end if;
  update oasis_private.connect_push_queue set delivery_mode=case when p->>'mode' in ('preview','private','missing_keys','encryption_failed') then p->>'mode' else delivery_mode end,state=case when state_value='sent' then 'sent' when state_value='retry' and tries<3 then 'queued' else 'failed' end
  where id=id_value and state='sending' and tries=(p->>'attempt')::int returning device_id into d_id;
  if state_value='gone' and d_id is not null then update oasis_private.connect_push_devices set enabled=false,p256dh=null,auth_secret=null,previews=false,sermon_alerts=false,reminders=false where id=d_id;end if;
  return '{"ok":true}';
 end if;raise exception 'Worker action unavailable';
end $function$;
