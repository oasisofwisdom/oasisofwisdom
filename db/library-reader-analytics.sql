-- Anonymous, daily Digital Library engagement totals; no person, browser or session identifier.
create table oasis_private.library_daily_activity(
 day date not null,
 publication_id uuid not null,
 kind text not null check(kind in ('catalog','open','engaged','download','save','complete','page_turn')),
 hits integer not null default 1 check(hits between 1 and 20000),
 primary key(day,publication_id,kind)
);
alter table oasis_private.library_daily_activity enable row level security;
revoke all on oasis_private.library_daily_activity from public,anon,authenticated;

create function oasis_private.library_count(p_kind text,p_id text) returns boolean
language plpgsql security definer set search_path='' as $$
declare d date:=(now() at time zone 'Africa/Lagos')::date;
 v uuid:='00000000-0000-0000-0000-000000000000';
begin
 if p_kind is null or p_id is null or p_kind not in ('catalog','open','engaged','download','save','complete','page_turn') then return false;end if;
 if p_kind='catalog' then if p_id<>'' then return false;end if;
 else
  if p_id !~ '^[a-fA-F0-9]{8}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{12}$' then return false;end if;
  v:=p_id::uuid;
  if not exists(select 1 from oasis_private.library_publications where id=v and state='published') then return false;end if;
 end if;
 perform pg_advisory_xact_lock(6134729,d-date '2000-01-01');
 delete from oasis_private.library_daily_activity where day<d-399;
 if (select coalesce(sum(hits),0) from oasis_private.library_daily_activity where day=d)>=50000 then return false;end if;
 if not exists(select 1 from oasis_private.library_daily_activity where day=d and publication_id=v and kind=p_kind)
    and (select count(*) from oasis_private.library_daily_activity where day=d)>=1500 then return false;end if;
 insert into oasis_private.library_daily_activity(day,publication_id,kind) values(d,v,p_kind)
 on conflict(day,publication_id,kind) do update set hits=library_daily_activity.hits+1 where library_daily_activity.hits<20000;
 return found;
end $$;
create function public.oasis_library_count(p_kind text,p_id text default '') returns boolean
language sql set search_path='' as $$select oasis_private.library_count(p_kind,p_id)$$;
revoke all on function oasis_private.library_count(text,text), public.oasis_library_count(text,text) from public,anon,authenticated;
grant execute on function oasis_private.library_count(text,text),public.oasis_library_count(text,text) to anon,authenticated;

create function oasis_private.library_analytics(p_from date,p_to date) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare today date:=(now() at time zone 'Africa/Lagos')::date;
begin
 if auth.uid() is null or oasis_private.my_role() is distinct from 'owner' or not oasis_private.mfa_ok() then raise exception 'Full access administrator required' using errcode='42501';end if;
 if p_from is null or p_to is null or p_to<p_from or p_to>today or p_from<today-399 or p_to-p_from>365 then raise exception 'Invalid date range';end if;
 return (with a as (select * from oasis_private.library_daily_activity where day between p_from and p_to),
 by_doc as (select publication_id,
 coalesce(sum(hits) filter(where kind='open'),0) opens,coalesce(sum(hits) filter(where kind='engaged'),0) engaged,
 coalesce(sum(hits) filter(where kind='download'),0) downloads,coalesce(sum(hits) filter(where kind='save'),0) saves,
 coalesce(sum(hits) filter(where kind='complete'),0) completions,coalesce(sum(hits) filter(where kind='page_turn'),0) page_turns
 from a where kind<>'catalog' group by publication_id),
 daily as (select day,coalesce(sum(hits) filter(where kind='catalog'),0) catalog,coalesce(sum(hits) filter(where kind='open'),0) opens,
 coalesce(sum(hits) filter(where kind='engaged'),0) engaged,coalesce(sum(hits) filter(where kind='download'),0) downloads from a group by day),
 docs as (select p.id,p.title,p.author,p.category,p.series,p.state,coalesce(b.opens,0) opens,coalesce(b.engaged,0) engaged,coalesce(b.downloads,0) downloads,coalesce(b.saves,0) saves,coalesce(b.completions,0) completions,coalesce(b.page_turns,0) page_turns
 from oasis_private.library_publications p left join by_doc b on b.publication_id=p.id where b.publication_id is not null or p.state='published')
 select jsonb_build_object('catalog',coalesce((select sum(hits) from a where kind='catalog'),0),
 'opens',coalesce((select sum(opens) from by_doc),0),'engaged',coalesce((select sum(engaged) from by_doc),0),
 'downloads',coalesce((select sum(downloads) from by_doc),0),'saves',coalesce((select sum(saves) from by_doc),0),
 'completions',coalesce((select sum(completions) from by_doc),0),'page_turns',coalesce((select sum(page_turns) from by_doc),0),
 'published',(select count(*) from oasis_private.library_publications where state='published'),
 'first_recorded',(select min(day) from oasis_private.library_daily_activity),
 'capped_days',(select count(*) from (select day from a group by day having sum(hits)>=50000 or count(*)>=1500 or max(hits)>=20000) capped),
 'publications',coalesce((select jsonb_agg(to_jsonb(x) order by x.opens desc,x.downloads desc,x.title) from docs x),'[]'::jsonb),
 'daily',coalesce((select jsonb_agg(to_jsonb(x) order by x.day) from daily x),'[]'::jsonb)));
end $$;
revoke all on function oasis_private.library_analytics(date,date) from public,anon,authenticated;
grant execute on function oasis_private.library_analytics(date,date) to authenticated;
create or replace function public.oasis_analytics_report(p_from date,p_to date) returns jsonb
language sql stable set search_path='' as $$
 select oasis_private.analytics_report(p_from,p_to) || jsonb_build_object('library',oasis_private.library_analytics(p_from,p_to))
$$;

-- A Google API key restricted to Oasis website origins and ONLY Drive API is a public browser configuration, not an OAuth secret.
alter table oasis_private.library_settings add column reader_api_key text not null default '' check(reader_api_key='' or reader_api_key ~ '^[A-Za-z0-9_-]{20,150}$');
create function oasis_private.library_reader_config() returns text
language sql stable security definer set search_path='' as $$select reader_api_key from oasis_private.library_settings where id$$;
create function public.oasis_library_reader_config() returns text language sql stable set search_path='' as $$select oasis_private.library_reader_config()$$;
revoke all on function oasis_private.library_reader_config(),public.oasis_library_reader_config() from public,anon,authenticated;
grant execute on function oasis_private.library_reader_config(),public.oasis_library_reader_config() to anon,authenticated;
create function oasis_private.library_reader_configure(p_key text) returns boolean
language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or oasis_private.my_role() is distinct from 'owner' or not oasis_private.mfa_ok() then raise exception 'Full-access administrator required' using errcode='42501';end if;
 if p_key is null or (p_key<>'' and p_key !~ '^[A-Za-z0-9_-]{20,150}$') then raise exception 'Enter a restricted Google browser API key, or clear the field to use the Google preview';end if;
 update oasis_private.library_settings set reader_api_key=p_key where id;return true;
end $$;
create function public.oasis_library_reader_configure(p_key text) returns boolean language sql set search_path='' as $$select oasis_private.library_reader_configure(p_key)$$;
revoke all on function oasis_private.library_reader_configure(text),public.oasis_library_reader_configure(text) from public,anon,authenticated;
grant execute on function oasis_private.library_reader_configure(text),public.oasis_library_reader_configure(text) to authenticated;

CREATE OR REPLACE FUNCTION oasis_private.analytics_count(p_kind text, p_page text, p_item text, p_device text, p_source text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare d date:=(now() at time zone 'Africa/Lagos')::date;
begin
 if p_kind is null or p_page is null or p_item is null or p_device is null or p_source is null
   or p_kind not in ('page_view','video_open','live_open','podcast_play','video_play','live_play')
   or p_page not in ('home','about','ministries','calendar','media','live','gallery','news','prophecy','resources','library','bible-plan','bible','connect','giving','search','radio','programs','prayer','updates','article')
   or p_device not in ('mobile','tablet','desktop','unknown')
   or p_source not in ('direct','internal','google','facebook','instagram','whatsapp','youtube','other_search','other_referral')
   or not ((p_kind='page_view' and p_item='') or (p_kind in ('video_open','live_open','video_play','live_play') and p_page in ('home','media','live') and p_item ~ '^[A-Za-z0-9_-]{11}$') or (p_kind='podcast_play' and p_page in ('media','live','radio') and p_item ~ '^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$')) then return false; end if;
 -- Limit automated abuse and database size without storing IPs or visitor IDs.
 perform pg_advisory_xact_lock(6134722,d-date '2000-01-01');
 if (select coalesce(sum(hits),0) from oasis_private.analytics_daily_counts where day=d)>=100000 then return false;end if;
 update oasis_private.analytics_daily_counts set hits=hits+1 where day=d and kind=p_kind and page=p_page and item=p_item and device=p_device and source=p_source;
 if found then return true;end if;
 if (select count(*) from oasis_private.analytics_daily_counts where day=d)>=1500 then return false;end if;
 insert into oasis_private.analytics_daily_counts(day,kind,page,item,device,source) values(d,p_kind,p_page,p_item,p_device,p_source);
 return true;
end $function$
;

alter table oasis_private.analytics_daily_counts drop constraint analytics_daily_counts_page_check;
alter table oasis_private.analytics_daily_counts add constraint analytics_daily_counts_page_check check(page in ('home','about','ministries','calendar','media','live','gallery','news','prophecy','resources','library','bible-plan','bible','connect','giving','search','radio','programs','prayer','updates','article'));
alter table oasis_private.library_settings add constraint library_reader_google_browser_key check(reader_api_key='' or reader_api_key ~ '^AIza[A-Za-z0-9_-]{30,100}$');