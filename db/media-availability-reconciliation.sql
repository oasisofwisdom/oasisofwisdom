-- Public tombstones contain only public YouTube video identifiers; no user data.
alter table public.oasis_media_status add column if not exists unavailable_video_ids jsonb not null default '[]'::jsonb;
alter table public.oasis_media_status add column if not exists availability_cursor integer not null default 0;
create table if not exists oasis_private.media_availability (
 video_id text primary key check(video_id ~ '^[A-Za-z0-9_-]{11}$'),
 missing_checks integer not null default 0 check(missing_checks between 0 and 2),
 last_checked timestamptz not null default now()
);
alter table oasis_private.media_availability enable row level security;
revoke all on oasis_private.media_availability from public,anon,authenticated;
create or replace function oasis_private.filter_unavailable_media() returns trigger
language plpgsql set search_path='' as $$
begin
 new.videos := (select coalesce(jsonb_agg(v order by ord),'[]'::jsonb) from jsonb_array_elements(new.videos) with ordinality r(v,ord) where not (new.unavailable_video_ids ? (v->>'videoId')));
 new.podcast_episodes := (select coalesce(jsonb_agg(case when new.unavailable_video_ids ? (v->>'youtubeId') then v-'youtubeId' else v end order by ord),'[]'::jsonb) from jsonb_array_elements(new.podcast_episodes) with ordinality r(v,ord));
 if new.live->>'status'='live' and new.unavailable_video_ids ? (new.live->>'videoId') then
  new.live:=jsonb_build_object('status','offline','checked_at',now());
 end if;
 return new;
end $$;
drop trigger if exists oasis_filter_unavailable_media on public.oasis_media_status;
create trigger oasis_filter_unavailable_media before update of videos,live,podcast_episodes,unavailable_video_ids on public.oasis_media_status for each row execute function oasis_private.filter_unavailable_media();

-- Accessible only to the service role, and still requires the existing worker token.
-- Two explicit negative checks separated in time; transient/unknown results are ignored.
create or replace function public.oasis_media_reconcile(worker text, checks jsonb, next_cursor integer)
returns jsonb language plpgsql security definer set search_path='' as $$
declare item jsonb; vid text; result text; n integer; removed jsonb;
begin
 if not exists(select 1 from oasis_private.connect_settings where worker_token=worker) then raise exception 'Worker denied' using errcode='42501'; end if;
 if jsonb_typeof(checks) is distinct from 'array' or jsonb_array_length(checks)>50 or next_cursor<0 then raise exception 'Invalid media reconciliation';end if;
 perform 1 from public.oasis_media_status where id for update;
 for item in select distinct on (value->>'id') value from jsonb_array_elements(checks) loop
  vid:=item->>'id';result:=item->>'state';
  if not coalesce(vid ~ '^[A-Za-z0-9_-]{11}$' and result in ('public','unavailable'),false) then continue;end if;
  if result='public' then
   insert into oasis_private.media_availability(video_id,missing_checks,last_checked) values(vid,0,now()) on conflict(video_id) do update set missing_checks=0,last_checked=now();
  else
   insert into oasis_private.media_availability(video_id,missing_checks,last_checked) values(vid,1,now())
   on conflict(video_id) do update set missing_checks=least(oasis_private.media_availability.missing_checks+1,2),last_checked=now()
   where oasis_private.media_availability.last_checked <= now()-interval '100 seconds';
  end if;
 end loop;
 select coalesce(jsonb_agg(video_id order by video_id),'[]'::jsonb) into removed from oasis_private.media_availability where missing_checks=2;
 update public.oasis_media_status set unavailable_video_ids=removed,availability_cursor=next_cursor where id;
 return jsonb_build_object('ok',true,'unavailable_count',jsonb_array_length(removed));
end $$;
revoke all on function public.oasis_media_reconcile(text,jsonb,integer) from public,anon,authenticated;
grant execute on function public.oasis_media_reconcile(text,jsonb,integer) to service_role;
