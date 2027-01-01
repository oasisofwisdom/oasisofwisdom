CREATE OR REPLACE FUNCTION oasis_private.prophetic_prayer(a text, p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
 prayer_title:=left(coalesce(nullif(trim(p->>'title'),''),'Today in Prophecy Prayer Altar with Rev. Mrs COS Fawenu'),200);
 prayer_date:=coalesce(nullif(p->>'date','')::date,local_day);
 if prayer_date>local_day then raise exception 'Prayer date cannot be in the future.';end if;
 note:=left(coalesce(p->>'description',''),20000);
 -- Serialise duplicates; the canonical reel ID is the primary identity.
 perform pg_advisory_xact_lock(hashtextextended(slug_value,0));
 select * into old_row from public.content where kind='daily-prayer' and slug=slug_value for update;
 inserted:=not found;
 if inserted then
  insert into public.content(kind,slug,title,description,payload,published)
   values('daily-prayer',slug_value,prayer_title,note,jsonb_build_object('facebook_url','https://www.facebook.com/reel/'||reel,'date',prayer_date,'date_source','prayer','added_at',now(),'author','Rev. Mrs COS Fawenu'),true);
 else
  update public.content set title=prayer_title,description=note,payload=payload||jsonb_build_object('date',prayer_date,'date_source','prayer','author','Rev. Mrs COS Fawenu'),published=true,updated_at=now() where kind='daily-prayer' and slug=slug_value;
 end if;
 if inserted and prayer_date=local_day and coalesce((p->>'notify')::boolean,true) then
  insert into oasis_private.connect_notices(key,user_id,kind,title,body,email_state)
  select 'prophetic-prayer:'||slug_value||':'||a.user_id,a.user_id,'prophetic-prayer','Today in Prophecy Prayer Altar with Rev. Mrs COS Fawenu',
  'Join Rev. Mrs COS Fawenu at the Today in Prophecy Prayer Altar. Watch today’s prayer in My Oasis.','not_requested'
  from oasis_private.portal_accounts a join auth.users u on u.id=a.user_id and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)
  left join oasis_private.prophetic_prayer_member m on m.user_id=a.user_id
  where a.state='approved' and coalesce(m.notifications_enabled,true)
  on conflict(key) do nothing;
  get diagnostics n=row_count;
 end if;
 return jsonb_build_object('slug',slug_value,'new',inserted,'notifications_queued',n);
end $function$
;
update public.content set payload=payload||jsonb_build_object('author','Rev. Mrs COS Fawenu'),updated_at=now() where kind='daily-prayer';
update public.content set payload=payload||jsonb_build_object('video_width',560,'video_height',347) where kind='daily-prayer' and slug='facebook-1042571398863543';
insert into public.content(kind,slug,title,description,payload,published) values('daily-prayer','facebook-1688731052906045','Today in Prophecy Prayer Altar with Rev. Mrs COS Fawenu','',jsonb_build_object('facebook_url','https://www.facebook.com/reel/1688731052906045','date','2027-01-01','date_source','added','added_at',now(),'author','Rev. Mrs COS Fawenu','video_width',580,'video_height',360),true) on conflict(kind,slug) do update set payload=public.content.payload||excluded.payload,title=excluded.title,published=true,updated_at=now();
