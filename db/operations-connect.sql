-- Oasis Digital r20: restricted notifications, reports, department sessions and security controls.
begin;
create table oasis_private.connect_settings(
 id boolean primary key default true check(id),
 email_enabled boolean not null default false,
 require_staff_mfa boolean not null default false,
 worker_token text not null default (gen_random_uuid()::text||gen_random_uuid()::text),
 backup_exported_at timestamptz, backup_verified_at timestamptz,
 created_at timestamptz not null default now()
);
insert into oasis_private.connect_settings(id) values(true);
create table oasis_private.connect_preferences(
 user_id uuid primary key references auth.users(id) on delete cascade,
 programmes boolean not null default false,
 birthdays boolean not null default false,
 bbc boolean not null default false
);
create table oasis_private.connect_notices(
 id uuid primary key default gen_random_uuid(),
 key text unique not null check(length(key)<=300),
 user_id uuid references auth.users(id) on delete cascade,
 visitor_id uuid references public.submissions(id) on delete cascade,
 kind text not null check(kind in ('account','profile','welcome','registration','programme','birthday','bbc','unit','test')),
 title text not null check(length(title) between 1 and 220),
 body text not null check(length(body) between 1 and 1400),
 created_at timestamptz not null default now(), read_at timestamptz,
 due_at timestamptz not null default now(),
 email_state text not null default 'queued' check(email_state in ('queued','sending','sent','not_requested','skipped','failed')),
 tries integer not null default 0, last_attempt_at timestamptz, sent_at timestamptz,
 check(user_id is not null or visitor_id is not null)
);
create index connect_notices_inbox on oasis_private.connect_notices(user_id,created_at desc);
create index connect_notices_queue on oasis_private.connect_notices(due_at) where email_state in ('queued','sending');
create table oasis_private.connect_attempts(
 id bigint generated always as identity primary key, notice_id uuid not null references oasis_private.connect_notices(id) on delete cascade,
 attempted_at timestamptz not null default now()
);
create index connect_attempts_time on oasis_private.connect_attempts(attempted_at);
create table oasis_private.connect_unit_events(
 id uuid primary key default gen_random_uuid(), unit_slug text not null,
 title text not null check(length(trim(title)) between 1 and 160),
 starts_at timestamptz not null, details text not null default '' check(length(details)<=1000),
 complete boolean not null default false,
 created_by uuid references auth.users(id) on delete set null, created_at timestamptz not null default now()
);
create index connect_unit_events_by_unit on oasis_private.connect_unit_events(unit_slug,starts_at desc);
create table oasis_private.connect_unit_attendance(
 event_id uuid not null references oasis_private.connect_unit_events(id) on delete cascade,
 member_id uuid not null references public.members(id) on delete cascade,
 recorded_at timestamptz not null default now(), primary key(event_id,member_id)
);
create table oasis_private.connect_unit_announcements(
 id uuid primary key default gen_random_uuid(), unit_slug text not null,
 title text not null check(length(trim(title)) between 1 and 160),
 body text not null check(length(trim(body)) between 1 and 1200),
 created_by uuid references auth.users(id) on delete set null, created_at timestamptz not null default now()
);
create index connect_unit_announcements_by_unit on oasis_private.connect_unit_announcements(unit_slug,created_at desc);
create table oasis_private.connect_member_snapshots(day date primary key,total integer not null check(total>=0));
insert into oasis_private.connect_member_snapshots(day,total) select (now() at time zone 'Africa/Lagos')::date,count(*) from public.members;
do $$ declare t text; begin
 foreach t in array array['connect_settings','connect_preferences','connect_notices','connect_attempts','connect_unit_events','connect_unit_attendance','connect_unit_announcements','connect_member_snapshots'] loop
  execute format('alter table oasis_private.%I enable row level security',t);
  execute format('revoke all on table oasis_private.%I from public,anon,authenticated',t);
  execute format('create policy "No direct client access" on oasis_private.%I for all to anon,authenticated using (false) with check (false)',t);
 end loop;
end $$;
-- Preserve current behaviour until the owner, with AAL2, deliberately activates mandatory staff MFA.
create or replace function oasis_private.my_role() returns text language sql stable security definer set search_path='' as $$
 select a.role from public.admin_roles a where a.user_id=auth.uid() and oasis_private.mfa_ok()
 and (not exists(select 1 from oasis_private.connect_settings where require_staff_mfa) or coalesce(auth.jwt()->>'aal'='aal2',false))
$$;
create function oasis_private.connect_notice(k text,uid uuid,vid uuid,typ text,heading text,msg text,email boolean default true)
returns void language sql security definer set search_path='' as $$
 insert into oasis_private.connect_notices(key,user_id,visitor_id,kind,title,body,email_state)
 values(k,uid,vid,typ,heading,msg,case when email then 'queued' else 'not_requested' end) on conflict(key) do nothing
$$;
revoke all on function oasis_private.connect_notice(text,uuid,uuid,text,text,text,boolean) from public,anon,authenticated;
-- Notices are generated from trusted database transitions; no client can choose arbitrary recipients or message bodies.
create function oasis_private.connect_change_notice() returns trigger language plpgsql security definer set search_path='' as $$
declare uid uuid; title text; k text;
begin
 if TG_TABLE_NAME='portal_accounts' then
  if new.state in ('approved','declined') and new.state is distinct from old.state then
   perform oasis_private.connect_notice('account:'||new.user_id||':'||new.state||':'||txid_current(),new.user_id,null,'account',
    case when new.state='approved' then 'Your My Oasis account is approved' else 'Your My Oasis account was reviewed' end,
    case when new.state='approved' then 'Your church account has been approved. Sign in to My Oasis to see your available features.' else 'Your account request was reviewed. Sign in to My Oasis or contact our membership team for assistance.' end);
  end if;
 elsif TG_TABLE_NAME='ops_profile_changes' then
  if new.state in ('approved','declined') and old.state='pending' then
   perform oasis_private.connect_notice('profile:'||new.id,new.user_id,null,'profile','Your profile update was reviewed',
    case when new.state='approved' then 'The church has approved selected changes to your profile. Sign in to My Oasis to view the updated information.' else 'The church has reviewed your requested update. It was not applied. Sign in or contact the membership team.' end);
  end if;
 elsif TG_TABLE_NAME='submissions' then
  if old.status='new' and new.status in ('reviewed','merged') and new.category='visitor' and new.data->>'follow_up'='Yes' and coalesce(new.data->>'email','') ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then
   -- A single welcome per submitted email within a month; no prayer or private details in email.
   if not exists(select 1 from oasis_private.connect_notices n join public.submissions s on s.id=n.visitor_id
      where n.kind='welcome' and lower(s.data->>'email')=lower(new.data->>'email') and n.created_at>now()-interval '30 days') then
    perform oasis_private.connect_notice('welcome:'||new.id,null,new.id,'welcome','Welcome to Oasis of Wisdom Bible Church','Thank you for worshipping with us. We are delighted to welcome you to the Oasis family. Visit our official website to learn about our programmes and services.');
   end if;
  end if;
 elsif TG_TABLE_NAME='ops_participants' then
  if new.user_id is not null then
   perform oasis_private.connect_notice('registration:'||new.id,new.user_id,null,'registration','Programme registration received','Your registration has been recorded. Sign in to My Oasis to view the programme details and your personal pass.');
  end if;
 elsif TG_TABLE_NAME='ops_bbc_links' then
  perform oasis_private.connect_notice('bbc-result:'||new.attempt_id,new.user_id,null,'bbc','Your BBC result is linked','Your linked Bible Challenge result is available in My Oasis. Sign in to view it.');
 end if;
 return new;
end $$;
revoke all on function oasis_private.connect_change_notice() from public,anon,authenticated;
create trigger connect_account_notice after update of state on oasis_private.portal_accounts for each row execute function oasis_private.connect_change_notice();
create trigger connect_profile_notice after update of state on oasis_private.ops_profile_changes for each row execute function oasis_private.connect_change_notice();
create trigger connect_visitor_notice after update of status on public.submissions for each row execute function oasis_private.connect_change_notice();
create trigger connect_registration_notice after insert on oasis_private.ops_participants for each row execute function oasis_private.connect_change_notice();
create trigger connect_bbc_notice after insert on oasis_private.ops_bbc_links for each row execute function oasis_private.connect_change_notice();

-- High thresholds for burst protection, shared church Wi-Fi and legitimate intake days. This is not CAPTCHA.
create index if not exists submissions_created_recent on public.submissions(created_at desc);
create function oasis_private.connect_intake_burst() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if not coalesce(oasis_private.my_role() in ('owner','membership','events','prayer'),false) then
  perform pg_advisory_xact_lock(hashtextextended('oasis-intake:'||new.form_slug,0));
  if (select count(*) from public.submissions where form_slug=new.form_slug and created_at>now()-interval '10 minutes')>=250 then
   raise exception 'This form is receiving unusually many responses. Please wait a few minutes and try again.';
  end if;
 end if;
 return new;
end $$;
revoke all on function oasis_private.connect_intake_burst() from public,anon,authenticated;
create trigger connect_intake_burst before insert on public.submissions for each row execute function oasis_private.connect_intake_burst();

create function oasis_private.connect_unit_access(dep text,write_access boolean default false) returns boolean language sql stable security definer set search_path='' as $$
 select coalesce(oasis_private.my_role() in ('owner','membership'),false) or exists(
  select 1 from oasis_private.portal_accounts a where a.user_id=auth.uid() and a.state='approved' and a.member_id is not null and
   (exists(select 1 from oasis_private.ops_unit_leaders l where l.user_id=a.user_id and l.unit_slug=dep)
    or (not write_access and exists(select 1 from oasis_private.ops_units u where u.member_id=a.member_id and u.unit_slug=dep and u.status='active')))
 )
$$;
revoke all on function oasis_private.connect_unit_access(text,boolean) from public,anon,authenticated;

create function oasis_private.connect_report(from_day date,to_day date) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare r text:=oasis_private.my_role(); start_at timestamptz; end_at timestamptz;
begin
 if coalesce(r,'') not in ('owner','membership','events') then raise exception 'Reporting access denied' using errcode='42501';end if;
 if from_day is null or to_day is null or to_day<from_day or to_day-from_day>366 then raise exception 'Choose a report range of up to one year';end if;
 start_at:=from_day::timestamp at time zone 'Africa/Lagos';end_at:=(to_day+1)::timestamp at time zone 'Africa/Lagos';
 return jsonb_build_object(
 'from',from_day,'to',to_day,
 'programmes',coalesce((select jsonb_agg(to_jsonb(z) order by z.starts_at) from (
  select p.id,p.title,p.kind,p.starts_at,p.attendance_complete,
  (select count(*) from oasis_private.ops_participants a where a.programme_id=p.id) registered,
  (select count(*) from oasis_private.ops_participants a where a.programme_id=p.id and a.attended_at is not null and a.attendance_method='staff') staff_verified,
  (select count(*) from oasis_private.ops_participants a where a.programme_id=p.id and a.attended_at is not null and a.attendance_method='self QR') self_reported
  from oasis_private.ops_programmes p where p.starts_at>=start_at and p.starts_at<end_at and (p.published or p.attendance_complete)
 ) z),'[]'),
 'membership',case when r in ('owner','membership') then jsonb_build_object(
  'current_members',(select count(*) from public.members),
  'visitor_submissions',(select count(*) from public.submissions s where s.category='visitor' and s.created_at>=start_at and s.created_at<end_at),
  'marked_returned',(select count(*) from public.submissions s join oasis_private.ops_followups f on f.visitor_id=s.id where s.category='visitor' and s.created_at>=start_at and s.created_at<end_at and f.state='returned'),
  'marked_closed',(select count(*) from public.submissions s join oasis_private.ops_followups f on f.visitor_id=s.id where s.category='visitor' and s.created_at>=start_at and s.created_at<end_at and f.state='closed'),
  'snapshots',coalesce((select jsonb_agg(to_jsonb(z) order by z.day) from oasis_private.connect_member_snapshots z where z.day between from_day and to_day),'[]'),
  'no_recent_record',coalesce((with recent as (select id from oasis_private.ops_programmes where kind='service' and attendance_complete and starts_at<now() order by starts_at desc limit 3)
   select jsonb_agg(jsonb_build_object('id',m.id,'name',m.full_name) order by m.full_name) from public.members m where (select count(*) from recent)=3 and not exists(select 1 from oasis_private.ops_participants p join recent on recent.id=p.programme_id where p.member_id=m.id and p.attended_at is not null)),'[]'),
  'completed_service_sample',(select count(*) from (select 1 from oasis_private.ops_programmes where kind='service' and attendance_complete and starts_at<now() limit 3) q),
  'education',coalesce((select jsonb_agg(jsonb_build_object('name',m.full_name,'school',m.details->>'school','status',m.details->>'student_status','expected_graduation',m.details->>'expected_graduation','graduation_date',m.details->>'graduation_date','relocation',m.details->>'relocation','relocation_date',m.details->>'relocation_date') order by m.full_name) from public.members m where coalesce(m.details->>'student_status','')<>'' or coalesce(m.details->>'expected_graduation','')<>'' or coalesce(m.details->>'relocation_date','')<>''),'[]')
 ) else null end
 );
end $$;
revoke all on function oasis_private.connect_report(date,date) from public,anon,authenticated;

create function oasis_private.connect_dispatch(a text,p jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); r text; dep text; eid uuid; mid uuid; rec oasis_private.connect_unit_events%rowtype; n integer; stamp timestamptz; allow_write boolean; account oasis_private.portal_accounts%rowtype;
begin
 if u is null or not oasis_private.mfa_ok() or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null) then raise exception 'Verified sign-in required' using errcode='42501';end if;
 r:=oasis_private.my_role(); select * into account from oasis_private.portal_accounts where user_id=u;
 if a='inbox' then
  return jsonb_build_object('items',coalesce((select jsonb_agg(to_jsonb(z) order by z.created_at desc) from (select id,kind,title,body,created_at,read_at from oasis_private.connect_notices where user_id=u order by created_at desc limit 100) z),'[]'),
   'unread',(select count(*) from oasis_private.connect_notices where user_id=u and read_at is null),
   'preferences',coalesce((select to_jsonb(q)-'user_id' from oasis_private.connect_preferences q where q.user_id=u),'{"programmes":false,"birthdays":false,"bbc":false}'::jsonb));
 elsif a='mark_read' then
  update oasis_private.connect_notices set read_at=coalesce(read_at,now()) where user_id=u and (p->>'id' is null or id=(p->>'id')::uuid);return '{"ok":true}';
 elsif a='preferences' then
  if account.user_id is null then raise exception 'Request an account first';end if;
  insert into oasis_private.connect_preferences(user_id,programmes,birthdays,bbc) values(u,coalesce((p->>'programmes')::boolean,false),coalesce((p->>'birthdays')::boolean,false),coalesce((p->>'bbc')::boolean,false)) on conflict(user_id) do update set programmes=excluded.programmes,birthdays=excluded.birthdays,bbc=excluded.bbc;
  return '{"ok":true}';
 elsif a='report' then return oasis_private.connect_report((p->>'from')::date,(p->>'to')::date);
 elsif a='unit_dashboard' then
  dep:=p->>'unit';if not oasis_private.connect_unit_access(dep,false) then raise exception 'Department access denied' using errcode='42501';end if;
  allow_write:=oasis_private.connect_unit_access(dep,true);
  return jsonb_build_object('can_manage',allow_write,
    'events',coalesce((select jsonb_agg(to_jsonb(z) order by z.starts_at desc) from (select e.id,e.title,e.starts_at,e.details,e.complete,
     case when allow_write then (select count(*) from oasis_private.connect_unit_attendance t where t.event_id=e.id) else null end as attended,
     case when allow_write then coalesce((select jsonb_agg(t.member_id) from oasis_private.connect_unit_attendance t where t.event_id=e.id),'[]') else '[]'::jsonb end as checked
     from oasis_private.connect_unit_events e where e.unit_slug=dep order by e.starts_at desc limit 100) z),'[]'),
    'announcements',coalesce((select jsonb_agg(to_jsonb(z) order by z.created_at desc) from (select id,title,body,created_at from oasis_private.connect_unit_announcements where unit_slug=dep order by created_at desc limit 100) z),'[]'));
 elsif a in ('unit_event','unit_announce','unit_checkin','unit_complete') then
  dep:=p->>'unit';if not oasis_private.connect_unit_access(dep,true) then raise exception 'Department management access denied' using errcode='42501';end if;
  if not exists(select 1 from public.content where kind='ministry' and slug=dep and published) then raise exception 'Department not found';end if;
  if a='unit_event' then
   stamp:=(p->>'starts_at')::timestamptz;if stamp is null or stamp<now()-interval '1 year' or stamp>now()+interval '2 years' then raise exception 'Invalid meeting time';end if;
   insert into oasis_private.connect_unit_events(unit_slug,title,starts_at,details,created_by) values(dep,trim(p->>'title'),stamp,coalesce(p->>'details',''),u);
  elsif a='unit_announce' then
   insert into oasis_private.connect_unit_announcements(unit_slug,title,body,created_by) values(dep,trim(p->>'title'),trim(p->>'body'),u) returning id into eid;
   -- Private department announcements appear in-app, never in emailed or public content.
   perform oasis_private.connect_notice('unit:'||eid||':'||x.user_id,x.user_id,null,'unit','Department announcement','A new announcement is available in My Oasis → My departments.',false)
    from oasis_private.portal_accounts x join oasis_private.ops_units z on z.member_id=x.member_id where x.state='approved' and z.unit_slug=dep and z.status='active';
  else
   eid:=(p->>'id')::uuid;select * into rec from oasis_private.connect_unit_events where id=eid and unit_slug=dep for update;
   if not found then raise exception 'Meeting not found';end if;
   if rec.complete then raise exception 'Attendance is closed for this meeting';end if;
   if a='unit_complete' then update oasis_private.connect_unit_events set complete=true where id=eid;
   else
    mid:=(p->>'member_id')::uuid;
    if not exists(select 1 from oasis_private.ops_units where unit_slug=dep and member_id=mid and status='active') then raise exception 'Select an active department member';end if;
    if coalesce((p->>'present')::boolean,true) then insert into oasis_private.connect_unit_attendance(event_id,member_id) values(eid,mid) on conflict do nothing;
    else delete from oasis_private.connect_unit_attendance where event_id=eid and member_id=mid;end if;
   end if;
  end if;return '{"ok":true}';
 elsif a='security_status' then
  if r is null then raise exception 'Staff access required' using errcode='42501';end if;
  return jsonb_build_object('staff',(select count(*) from public.admin_roles),
    'enrolled',(select count(distinct a.user_id) from public.admin_roles a join auth.mfa_factors f on f.user_id=a.user_id and f.status='verified'),
    'current_enrolled',exists(select 1 from auth.mfa_factors where user_id=u and status='verified'),
    'require_mfa',(select require_staff_mfa from oasis_private.connect_settings),
    'last_export',case when r='owner' then (select backup_exported_at from oasis_private.connect_settings) else null end,
    'last_verified',case when r='owner' then (select backup_verified_at from oasis_private.connect_settings) else null end);
 elsif a='enforce_mfa' then
  if r is distinct from 'owner' or coalesce(auth.jwt()->>'aal','')<>'aal2' then raise exception 'Owner authenticator verification required';end if;
  if coalesce((p->>'enabled')::boolean,false) and exists(select 1 from public.admin_roles a where not exists(select 1 from auth.mfa_factors f where f.user_id=a.user_id and f.status='verified')) then raise exception 'Every existing staff account must enrol before enforcing MFA';end if;
  update oasis_private.connect_settings set require_staff_mfa=coalesce((p->>'enabled')::boolean,false);return '{"ok":true}';
 elsif a='backup_export' then
  if r is distinct from 'owner' then raise exception 'Owner access required' using errcode='42501';end if;
  return oasis_private.ops_dispatch('backup','{}')||jsonb_build_object('connect_unit_events',(select coalesce(jsonb_agg(to_jsonb(q)),'[]') from oasis_private.connect_unit_events q),'connect_unit_attendance',(select coalesce(jsonb_agg(to_jsonb(q)),'[]') from oasis_private.connect_unit_attendance q),'connect_unit_announcements',(select coalesce(jsonb_agg(to_jsonb(q)),'[]') from oasis_private.connect_unit_announcements q),'connect_preferences',(select coalesce(jsonb_agg(to_jsonb(q)),'[]') from oasis_private.connect_preferences q),'connect_notices',(select coalesce(jsonb_agg(to_jsonb(q)),'[]') from oasis_private.connect_notices q where kind<>'test'),'member_snapshots',(select coalesce(jsonb_agg(to_jsonb(q)),'[]') from oasis_private.connect_member_snapshots q));
 elsif a='backup_record' then
  if r is distinct from 'owner' then raise exception 'Owner access required' using errcode='42501';end if;
  if p->>'kind'='export' then update oasis_private.connect_settings set backup_exported_at=now();
  elsif p->>'kind'='verify' then update oasis_private.connect_settings set backup_verified_at=now();
  else raise exception 'Unknown backup action';end if;return '{"ok":true}';
 elsif a='email_status' then
  if coalesce(r,'') not in ('owner','membership') then raise exception 'Membership staff only' using errcode='42501';end if;
  return jsonb_build_object('enabled',(select email_enabled from oasis_private.connect_settings),
   'counts',(select coalesce(jsonb_object_agg(email_state,total),'{}') from (select email_state,count(*) total from oasis_private.connect_notices group by email_state) q),
   'today',(select count(*) from oasis_private.connect_attempts where attempted_at>=date_trunc('day',now())),
   'month',(select count(*) from oasis_private.connect_attempts where attempted_at>=date_trunc('month',now())),
   'recent',coalesce((select jsonb_agg(to_jsonb(q) order by q.created_at desc) from (select kind,title,email_state,created_at,sent_at from oasis_private.connect_notices order by created_at desc limit 60) q),'[]'));
 elsif a='email_enable' then
  if r is distinct from 'owner' or coalesce(auth.jwt()->>'aal','')<>'aal2' then raise exception 'Owner authenticator verification required';end if;
  update oasis_private.connect_settings set email_enabled=coalesce((p->>'enabled')::boolean,false);return '{"ok":true}';
 elsif a='email_test' then
  if r is distinct from 'owner' or coalesce(auth.jwt()->>'aal','')<>'aal2' then raise exception 'Owner authenticator verification required';end if;
  if exists(select 1 from oasis_private.connect_notices where kind='test' and user_id=u and created_at>now()-interval '5 minutes') then raise exception 'Please wait five minutes between test messages';end if;
  perform oasis_private.connect_notice('test:'||gen_random_uuid(),u,null,'test','My Oasis email delivery test','This test confirms delivery from the church notification system. No membership information is included.');
  return '{"ok":true}';
 end if;
 raise exception 'Action not authorised' using errcode='42501';
end $$;
revoke all on function oasis_private.connect_dispatch(text,jsonb) from public,anon,authenticated;
grant execute on function oasis_private.connect_dispatch(text,jsonb) to authenticated;
create function public.oasis_connect(action text,payload jsonb default '{}'::jsonb) returns jsonb
language sql security invoker set search_path='' as $$ select oasis_private.connect_dispatch(action,payload) $$;
revoke all on function public.oasis_connect(text,jsonb) from public,anon,authenticated;
grant execute on function public.oasis_connect(text,jsonb) to authenticated;

-- Daily snapshots plus opt-in reminders. No historical dates are invented.
create function oasis_private.connect_prepare() returns void language plpgsql security definer set search_path='' as $$
declare today date:=(now() at time zone 'Africa/Lagos')::date;
begin
 insert into oasis_private.connect_member_snapshots(day,total) select today,count(*) from public.members on conflict(day) do update set total=excluded.total;
 perform oasis_private.connect_notice('birthday:'||a.user_id||':'||today,a.user_id,null,'birthday','Happy birthday from Oasis!','Happy birthday! May the Lord bless and strengthen you in this new year of your life.')
 from oasis_private.portal_accounts a join oasis_private.connect_preferences f on f.user_id=a.user_id join public.members m on m.id=a.member_id
 where a.state='approved' and a.contact_opt_in and f.birthdays and m.details->>'birthday_month_day'=to_char(today,'MM-DD');
 perform oasis_private.connect_notice('programme:'||e.id||':'||a.user_id,a.user_id,null,'programme','An upcoming church programme','A programme you registered for is coming up. Sign in to My Oasis to check its current details.')
 from oasis_private.ops_participants t join oasis_private.ops_programmes e on e.id=t.programme_id join oasis_private.portal_accounts a on (a.user_id=t.user_id or (a.state='approved' and a.member_id=t.member_id)) join oasis_private.connect_preferences f on f.user_id=a.user_id
 where a.state<>'declined' and a.contact_opt_in and f.programmes and e.published and not e.archived and e.starts_at between now() and now()+interval '24 hours';
 perform oasis_private.connect_notice('bbc-reminder:'||e.id||':'||a.user_id,a.user_id,null,'bbc','An upcoming Bible Challenge','A published Bible Challenge examination opens soon. Sign in to My Oasis or visit the BBC page for details.')
 from public.exams e cross join oasis_private.portal_accounts a join oasis_private.connect_preferences f on f.user_id=a.user_id
 where a.state='approved' and a.contact_opt_in and f.bbc and e.published and e.opens_at between now() and now()+interval '24 hours';
 -- No stale queue will send unexpectedly days later.
 update oasis_private.connect_notices set email_state='skipped' where email_state in ('queued','sending') and created_at<now()-interval '48 hours';
end $$;
revoke all on function oasis_private.connect_prepare() from public,anon,authenticated;

-- Only the Edge Function's server-side service role can claim messages, and a separately protected scheduler token is also required.
create function public.oasis_connect_claim(worker text) returns jsonb language plpgsql security invoker set search_path='' as $$
begin
 return oasis_private.connect_claim(worker);
end $$;
revoke all on function public.oasis_connect_claim(text) from public,anon,authenticated;
grant execute on function public.oasis_connect_claim(text) to service_role;
create function oasis_private.connect_claim(worker text) returns jsonb language plpgsql security definer set search_path='' as $$
declare cfg oasis_private.connect_settings%rowtype; slots integer; outbox jsonb;
begin
 select * into cfg from oasis_private.connect_settings for update;
 if worker is null or worker<>cfg.worker_token then raise exception 'Worker denied' using errcode='42501';end if;
 -- Reclaim interrupted leases; Resend idempotency key is stable for every notice.
 update oasis_private.connect_notices set email_state=case when tries>=3 then 'failed' else 'queued' end
 where email_state='sending' and last_attempt_at<now()-interval '15 minutes';
 slots:=least(8,60-(select count(*) from oasis_private.connect_attempts where attempted_at>=date_trunc('day',now())),1800-(select count(*) from oasis_private.connect_attempts where attempted_at>=date_trunc('month',now())));
 if slots<=0 then return '[]';end if;
 -- Skip revoked opt-ins/links, but retain in-app notices.
 update oasis_private.connect_notices n set email_state='skipped' where n.email_state='queued' and
 ((n.kind in ('birthday','programme') or (n.kind='bbc' and n.key like 'bbc-reminder:%')) and not exists(
  select 1 from oasis_private.portal_accounts a join oasis_private.connect_preferences f on f.user_id=a.user_id where a.user_id=n.user_id and a.state<>'declined' and a.contact_opt_in
  and case n.kind when 'birthday' then f.birthdays when 'programme' then f.programmes else f.bbc end
 )) or (n.email_state='queued' and n.kind='welcome' and not exists(select 1 from public.submissions s where s.id=n.visitor_id and s.data->>'follow_up'='Yes'));
 with picked as (
  select n.id,coalesce(a.email,s.data->>'email') recipient from oasis_private.connect_notices n
  left join auth.users a on a.id=n.user_id and a.email_confirmed_at is not null
  left join public.submissions s on s.id=n.visitor_id
  where n.email_state='queued' and n.due_at<=now() and n.created_at>=now()-interval '48 hours' and (cfg.email_enabled or n.kind='test') and n.tries<3
    and coalesce(a.email,s.data->>'email','') ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
  order by case when n.kind='test' then 0 else 1 end,n.created_at limit slots for update of n skip locked
 ), claimed as (
  update oasis_private.connect_notices n set email_state='sending',tries=n.tries+1,last_attempt_at=now() from picked p where n.id=p.id
  returning n.id,n.title,n.body,n.tries,p.recipient
 ), ledger as (insert into oasis_private.connect_attempts(notice_id) select id from claimed returning id)
 select coalesce(jsonb_agg(to_jsonb(c)),'[]') into outbox from claimed c;
 return outbox;
end $$;
revoke all on function oasis_private.connect_claim(text) from public,anon,authenticated;
grant usage on schema oasis_private to service_role;
grant execute on function oasis_private.connect_claim(text) to service_role;
create function oasis_private.connect_delivery(worker text,notice uuid,attempt integer,success boolean,retry boolean) returns void
language plpgsql security definer set search_path='' as $$
begin
 if not exists(select 1 from oasis_private.connect_settings where worker_token=worker) then raise exception 'Worker denied' using errcode='42501';end if;
 update oasis_private.connect_notices set email_state=case when success then 'sent' when retry and tries<3 then 'queued' else 'failed' end,
 sent_at=case when success then now() else sent_at end,due_at=case when retry and not success then now()+interval '30 minutes' else due_at end
 where id=notice and email_state='sending' and tries=attempt;
end $$;
revoke all on function oasis_private.connect_delivery(text,uuid,integer,boolean,boolean) from public,anon,authenticated;
grant execute on function oasis_private.connect_delivery(text,uuid,integer,boolean,boolean) to service_role;
create function public.oasis_connect_delivery(worker text,notice uuid,attempt integer,success boolean,retry boolean) returns void language sql security invoker set search_path='' as $$select oasis_private.connect_delivery(worker,notice,attempt,success,retry)$$;
revoke all on function public.oasis_connect_delivery(text,uuid,integer,boolean,boolean) from public,anon,authenticated;
grant execute on function public.oasis_connect_delivery(text,uuid,integer,boolean,boolean) to service_role;
commit;
