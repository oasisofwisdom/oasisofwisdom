-- Public sermon library: Google Drive hosts the files; only catalogue metadata
-- and member-owned reading state live in the church database.
create table oasis_private.library_publications (
 id uuid primary key default gen_random_uuid(),
 title text not null check(length(trim(title)) between 1 and 180),
 author text not null check(length(trim(author)) between 1 and 160),
 series text not null default '' check(length(series)<=160),
 category text not null check(category in ('Sermon notes','Teaching series','Books and publications','Bible study','Devotionals','Programme resources')),
 description text not null default '' check(length(description)<=5000),
 publication_date date not null default current_date,
 drive_id text not null check(drive_id ~ '^[A-Za-z0-9_-]{10,150}$'),
 resource_key text not null default '' check(resource_key='' or resource_key ~ '^[A-Za-z0-9_-]{1,160}$'),
 drive_managed boolean not null default false,
 file_bytes bigint check(file_bytes is null or file_bytes between 1 and 52428800),
 page_count integer check(page_count is null or page_count between 1 and 10000),
 cover_url text not null default '' check(cover_url='' or (length(cover_url)<=1500 and cover_url ~ '^https://[^[:space:]]+$')),
 audio_url text not null default '' check(audio_url='' or (length(audio_url)<=2000 and audio_url ~ '^https://[^[:space:]]+$')),
 video_url text not null default '' check(video_url='' or (length(video_url)<=2000 and video_url ~ '^https://[^[:space:]]+$')),
 media_title text not null default '' check(length(media_title)<=250),
 state text not null default 'draft' check(state in ('draft','published','archived')),
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
 created_by uuid references auth.users(id) on delete set null
);
create index library_publications_catalog_idx on oasis_private.library_publications(state,publication_date desc,created_at desc);
create unique index library_drive_document_unique on oasis_private.library_publications(drive_id) where state<>'archived';
create table oasis_private.library_reading (
 user_id uuid not null references auth.users(id) on delete cascade,
 publication_id uuid not null references oasis_private.library_publications(id) on delete cascade,
 reading_state text not null default 'saved' check(reading_state in ('saved','reading','completed')),
 last_page integer check(last_page is null or last_page between 1 and 10000),
 last_opened_at timestamptz, updated_at timestamptz not null default now(),
 primary key(user_id,publication_id)
);
create table oasis_private.library_settings (
 id boolean primary key default true check(id),
 google_client_id text not null default '' check(google_client_id='' or google_client_id ~ '^[0-9A-Za-z-]+[.]apps[.]googleusercontent[.]com$'),
 drive_email text not null default '' check(length(drive_email)<=254 and (drive_email='' or drive_email ~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$')),
 folder_id text not null default '' check(folder_id='' or folder_id ~ '^[A-Za-z0-9_-]{10,150}$')
);
insert into oasis_private.library_settings(id,drive_email) values(true,'oasisofwisdomchurch1@gmail.com');
alter table oasis_private.library_publications enable row level security;
alter table oasis_private.library_reading enable row level security;
alter table oasis_private.library_settings enable row level security;
revoke all on oasis_private.library_publications,oasis_private.library_reading,oasis_private.library_settings from public,anon,authenticated;

create function oasis_private.library_catalog() returns jsonb
language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(to_jsonb(q) order by q.publication_date desc,q.title), '[]'::jsonb)
 from (select id,title,author,series,category,description,publication_date,drive_id,resource_key,file_bytes,page_count,cover_url,audio_url,video_url,media_title,updated_at
       from oasis_private.library_publications where state='published' order by publication_date desc,created_at desc limit 2000) q;
$$;
create function public.oasis_library_catalog() returns jsonb
language sql stable set search_path='' as $$ select oasis_private.library_catalog(); $$;
revoke all on function oasis_private.library_catalog(),public.oasis_library_catalog() from public,anon,authenticated;
grant execute on function oasis_private.library_catalog(),public.oasis_library_catalog() to anon,authenticated;

create function oasis_private.library_dispatch(a text,p jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); mid uuid; d oasis_private.library_publications%rowtype; old_row oasis_private.library_publications%rowtype; setting oasis_private.library_settings%rowtype; pg integer; st text; wanted text;
begin
 if u is null or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null and not coalesce(is_anonymous,false)) or not oasis_private.mfa_ok() then
  raise exception 'Sign in and complete account verification first' using errcode='42501';
 end if;
 if a in ('saved','save','opened','progress','remove') then
  if not exists(select 1 from oasis_private.portal_accounts q where q.user_id=u and q.state='approved') then raise exception 'Your My Oasis account must be approved before saving reading progress' using errcode='42501';end if;
  if a='saved' then
   return coalesce((select jsonb_agg(to_jsonb(r) order by r.updated_at desc) from (
    select x.id,x.title,x.author,x.series,x.category,x.description,x.publication_date,x.drive_id,x.resource_key,x.file_bytes,x.page_count,x.cover_url,x.audio_url,x.video_url,x.media_title,s.reading_state,s.last_page,s.last_opened_at,s.updated_at
    from oasis_private.library_reading s join oasis_private.library_publications x on x.id=s.publication_id where s.user_id=u and x.state='published' order by s.updated_at desc limit 2000) r),'[]');
  end if;
  mid:=nullif(p->>'id','')::uuid;
  if a='remove' then delete from oasis_private.library_reading where user_id=u and publication_id=mid;return '{"ok":true}';end if;
  select * into d from oasis_private.library_publications where id=mid and state='published';
  if not found then raise exception 'This publication is no longer available';end if;
  if a='save' then
   insert into oasis_private.library_reading(user_id,publication_id) values(u,mid) on conflict do nothing;
  elsif a='opened' then
   insert into oasis_private.library_reading(user_id,publication_id,reading_state,last_opened_at) values(u,mid,'reading',now())
   on conflict (user_id,publication_id) do update set reading_state=case when library_reading.reading_state='completed' then 'completed' else 'reading' end,last_opened_at=now(),updated_at=now();
  else
   st:=coalesce(p->>'state','reading');if st not in ('saved','reading','completed') then raise exception 'Invalid reading status';end if;
   pg:=nullif(p->>'page','')::integer;
   if pg is not null and (pg<1 or pg>coalesce(d.page_count,10000)) then raise exception 'Page number is out of range';end if;
   insert into oasis_private.library_reading(user_id,publication_id,reading_state,last_page) values(u,mid,st,pg)
   on conflict (user_id,publication_id) do update set reading_state=excluded.reading_state,last_page=coalesce(excluded.last_page,library_reading.last_page),updated_at=now();
  end if;
  return '{"ok":true}';
 end if;
 -- Owner only. Never let a linked ordinary member create or publish a file.
 if oasis_private.my_role() is distinct from 'owner' then raise exception 'Full-access administrator required' using errcode='42501';end if;
 if a='admin_list' then
  return jsonb_build_object('settings',(select to_jsonb(q)-'id' from oasis_private.library_settings q where id),
   'items',coalesce((select jsonb_agg(to_jsonb(x)-'created_by' order by x.updated_at desc) from (select * from oasis_private.library_publications order by updated_at desc limit 2000) x),'[]'));
 elsif a='configure' then
  update oasis_private.library_settings set
    folder_id=case when google_client_id is distinct from trim(coalesce(p->>'client_id','')) or drive_email is distinct from lower(trim(coalesce(p->>'email',''))) then '' else folder_id end,
    google_client_id=trim(coalesce(p->>'client_id','')),drive_email=lower(trim(coalesce(p->>'email',''))) where id;
  return '{"ok":true}';
 elsif a='folder' then
  select * into setting from oasis_private.library_settings where id for update;
  if setting.google_client_id='' or setting.drive_email='' or lower(trim(coalesce(p->>'email','')))<>setting.drive_email then raise exception 'Connect the configured church Google account first';end if;
  if setting.folder_id<>'' and setting.folder_id<>coalesce(p->>'folder_id','') then raise exception 'A different church library folder is already configured';end if;
  update oasis_private.library_settings set folder_id=coalesce(p->>'folder_id','') where id;
  return '{"ok":true}';
 elsif a='archive' then
  mid:=nullif(p->>'id','')::uuid;
  update oasis_private.library_publications set state='archived',updated_at=now() where id=mid;
  if not found then raise exception 'Publication not found';end if;return '{"ok":true}';
 elsif a='admin_save' then
  mid:=nullif(p->>'id','')::uuid;
  wanted:=coalesce(p->>'state','draft');
  if wanted not in ('draft','published') then raise exception 'Invalid publication status';end if;
  if wanted='published' and p->>'confirmed' is distinct from 'true' then raise exception 'Confirm this PDF is approved for public reading and downloading';end if;
  if mid is not null then
   select * into old_row from oasis_private.library_publications where id=mid for update;
   if not found then raise exception 'Publication not found';end if;
   if old_row.updated_at::text is distinct from (p->>'expected_updated_at')::timestamptz::text then raise exception 'Publication changed. Refresh and try again.';end if;
  end if;
  if mid is null then
   insert into oasis_private.library_publications(title,author,series,category,description,publication_date,drive_id,resource_key,drive_managed,file_bytes,page_count,cover_url,audio_url,video_url,media_title,state,created_by)
   values(trim(p->>'title'),trim(p->>'author'),trim(coalesce(p->>'series','')),p->>'category',trim(coalesce(p->>'description','')),coalesce(nullif(p->>'publication_date','')::date,current_date),p->>'drive_id',coalesce(p->>'resource_key',''),coalesce(p->>'drive_managed'='true',false),nullif(p->>'file_bytes','')::bigint,nullif(p->>'page_count','')::integer,trim(coalesce(p->>'cover_url','')),trim(coalesce(p->>'audio_url','')),trim(coalesce(p->>'video_url','')),trim(coalesce(p->>'media_title','')),wanted,u) returning id into mid;
  else
   update oasis_private.library_publications set title=trim(p->>'title'),author=trim(p->>'author'),series=trim(coalesce(p->>'series','')),category=p->>'category',description=trim(coalesce(p->>'description','')),
    publication_date=coalesce(nullif(p->>'publication_date','')::date,current_date),drive_id=p->>'drive_id',resource_key=coalesce(p->>'resource_key',''),drive_managed=coalesce(p->>'drive_managed'='true',false),file_bytes=nullif(p->>'file_bytes','')::bigint,page_count=nullif(p->>'page_count','')::integer,
    cover_url=trim(coalesce(p->>'cover_url','')),audio_url=trim(coalesce(p->>'audio_url','')),video_url=trim(coalesce(p->>'video_url','')),media_title=trim(coalesce(p->>'media_title','')),state=wanted,updated_at=now() where id=mid;
  end if;
  return jsonb_build_object('id',mid);
 end if;
 raise exception 'Unsupported library action';
end $$;
create function public.oasis_library(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb
language sql set search_path='' as $$ select oasis_private.library_dispatch(p_action,p_data) $$;
revoke all on function oasis_private.library_dispatch(text,jsonb),public.oasis_library(text,jsonb) from public,anon,authenticated;
grant execute on function oasis_private.library_dispatch(text,jsonb),public.oasis_library(text,jsonb) to authenticated;
CREATE OR REPLACE FUNCTION oasis_private.backup_capture()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare tables text[]:=array[
 'public.members','public.submissions','public.member_change_history','public.content','public.forms','public.admin_roles','public.exams','public.exam_questions','public.exam_codes','public.exam_attempts',
 'oasis_private.portal_accounts','oasis_private.ops_programmes','oasis_private.ops_participants','oasis_private.ops_followups','oasis_private.ops_care','oasis_private.ops_units','oasis_private.ops_unit_leaders','oasis_private.ops_profile_changes','oasis_private.ops_reading','oasis_private.ops_saved','oasis_private.ops_recovery','oasis_private.ops_templates','oasis_private.ops_prayer_status','oasis_private.ops_bbc_links','oasis_private.ops_audit',
 'oasis_private.connect_unit_events','oasis_private.connect_unit_attendance','oasis_private.connect_unit_announcements','oasis_private.connect_preferences','oasis_private.connect_notices','oasis_private.connect_member_snapshots',
 'oasis_private.leadership_care','oasis_private.leadership_care_assignments','oasis_private.leadership_documents','oasis_private.leadership_document_grants','oasis_private.library_publications','oasis_private.library_reading','oasis_private.library_settings'
 ]; t text; rows jsonb; omitted text[]; outbox jsonb:='{}';
begin
 foreach t in array tables loop
  omitted:=case t when 'public.exam_codes' then array['code'] when 'public.exam_attempts' then array['secret'] when 'oasis_private.ops_programmes' then array['checkin_code'] when 'oasis_private.ops_participants' then array['pass_code'] else array[]::text[] end;
  execute format('select coalesce(jsonb_agg(to_jsonb(x) - $1),''[]''::jsonb) from %I.%I x',split_part(t,'.',1),split_part(t,'.',2)) into rows using omitted;
  outbox:=outbox||jsonb_build_object(t,rows);
 end loop;
 return jsonb_build_object('format','oasis-operations-snapshot-v2','exported_at',now(),'tables',outbox,
 'auth_accounts',(select coalesce(jsonb_agg(jsonb_build_object('id',id,'email',email,'email_confirmed_at',email_confirmed_at,'created_at',created_at)),'[]') from auth.users),
 'excluded','Authentication credentials, password hashes, MFA secrets, sessions, active pass/exam codes, push subscriptions, worker/API secrets, storage objects and physical database structure.');
end $function$;
