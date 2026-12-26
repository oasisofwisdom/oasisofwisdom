-- Extend the existing staff role allowlist, without assigning or changing any account.
do $$ declare c text; begin
 select conname into c from pg_constraint where conrelid='public.admin_roles'::regclass and contype='c' and pg_get_constraintdef(oid) like '%role = ANY%';
 if c is null then raise exception 'Existing role constraint not found'; end if;
 execute format('alter table public.admin_roles drop constraint %I',c);
 alter table public.admin_roles add constraint admin_roles_role_check check(role in ('owner','editor','membership','prayer','events','bbc','forms','usher'));
end $$;
CREATE OR REPLACE FUNCTION oasis_private.staff_access(action text, p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor_id uuid:=auth.uid(); target_id uuid; requested text; current_role text; is_protected boolean; primary_owner boolean; entry jsonb; address text;
begin
 if actor_id is null or oasis_private.my_role() is distinct from 'owner' or coalesce(auth.jwt()->>'aal','')<>'aal2' then
  raise exception 'Full-access administrator and authenticator verification required' using errcode='42501';
 end if;
 if p is null or jsonb_typeof(p)<>'object' or octet_length(p::text)>2000 then raise exception 'Invalid staff request';end if;
 select protected_owner into primary_owner from public.admin_roles where user_id=actor_id;
 if action='list' then
  return jsonb_build_object('primary_owner',primary_owner,'require_all_mfa',exists(select 1 from oasis_private.connect_settings where require_staff_mfa),'staff',coalesce((select jsonb_agg(jsonb_build_object('id',a.user_id,'email',u.email,'role',a.role,'protected',a.protected_owner,'self',a.user_id=actor_id,'mfa',exists(select 1 from auth.mfa_factors f where f.user_id=a.user_id and f.status='verified')) order by a.protected_owner desc,u.email) from public.admin_roles a join auth.users u on u.id=a.user_id),'[]'::jsonb));
 elsif action='lookup' then
  address:=lower(trim(coalesce(p->>'email','')));
  if length(address)>320 or address !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then raise exception 'Enter the exact account email';end if;
  select jsonb_build_object('id',u.id,'email',u.email,'verified',u.email_confirmed_at is not null,'mfa',exists(select 1 from auth.mfa_factors f where f.user_id=u.id and f.status='verified'),'role',a.role,'protected',coalesce(a.protected_owner,false),'self',u.id=actor_id) into entry
  from auth.users u left join public.admin_roles a on a.user_id=u.id
  where lower(u.email)=address and not coalesce(u.is_anonymous,false) and not exists(select 1 from auth.users x where lower(x.email)=address and x.id<>u.id);
  return coalesce(entry,'null'::jsonb);
 elsif action not in ('assign','revoke') then raise exception 'Unknown staff action';end if;
 target_id:=(p->>'id')::uuid;
 if target_id is null or target_id=actor_id then raise exception 'You cannot change your own staff access';end if;
 -- Serialize role changes, then recheck the acting owner to prevent a concurrent revocation race.
 perform pg_advisory_xact_lock(hashtextextended('oasis_staff_access',0));
 if oasis_private.my_role() is distinct from 'owner' then raise exception 'Owner access revoked' using errcode='42501';end if;
 select protected_owner into primary_owner from public.admin_roles where user_id=actor_id and role='owner' for update;
 if not found then raise exception 'Owner access revoked' using errcode='42501';end if;
 select role,protected_owner into current_role,is_protected from public.admin_roles where user_id=target_id;
 if coalesce(is_protected,false) then raise exception 'Primary owner access is protected';end if;
 if current_role='owner' and not primary_owner then raise exception 'Only the primary owner can change a full-access administrator';end if;
 if action='revoke' then
  if current_role is null then raise exception 'No staff access to remove';end if;
  delete from public.admin_roles where user_id=target_id;
  insert into oasis_private.ops_audit(actor,object_type,row_key,action) values(actor_id,'admin_roles',target_id::text,'REVOKE '||current_role);
 else
  requested:=p->>'role';
  if requested is null or requested not in ('owner','editor','membership','prayer','events','bbc','forms','usher') then raise exception 'Choose a valid role';end if;
  if requested='owner' and not primary_owner then raise exception 'Only the primary owner can grant full access';end if;
  if not exists(select 1 from auth.users u where u.id=target_id and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)) then raise exception 'The account must verify its email first';end if;
  if oasis_private.staff_mfa_required(requested) and not exists(select 1 from auth.mfa_factors f where f.user_id=target_id and f.status='verified') then raise exception 'This role requires a verified authenticator. Set it up in My Oasis first';end if;
  if current_role is not distinct from requested then return '{"ok":true,"unchanged":true}';end if;
  insert into public.admin_roles(user_id,role) values(target_id,requested) on conflict(user_id) do update set role=excluded.role;
  insert into oasis_private.ops_audit(actor,object_type,row_key,action) values(actor_id,'admin_roles',target_id::text,coalesce('CHANGE '||current_role||' TO ','GRANT ')||requested);
 end if;
 return '{"ok":true}';
end $function$
;
-- Codes are stable, derived from an existing random member UUID; no separate personal data or new table.
create or replace function oasis_private.membership_code(mid uuid) returns text language sql immutable strict set search_path='' as $$ select 'OOW-'||upper(substr(replace(mid::text,'-',''),1,12)) $$;
revoke all on function oasis_private.membership_code(uuid) from public,anon,authenticated;
create unique index if not exists members_attendance_code_idx on public.members ((oasis_private.membership_code(id)));

-- Idempotent Sunday sessions; never overwrite a manually scheduled Sunday service or revive an archive.
create or replace function oasis_private.ensure_sunday_attendance() returns integer language plpgsql security definer set search_path='' as $$
declare d date; t timestamptz; n int:=0; local_today date:=(now() at time zone 'Africa/Lagos')::date;
begin
 perform pg_advisory_xact_lock(hashtextextended('oasis_sunday_attendance',0));
 for d in select day::date from generate_series(local_today::timestamp,(local_today+27)::timestamp,interval '1 day') as day where extract(dow from day)=0 loop
  t:=(d+time '07:00') at time zone 'Africa/Lagos';
  if t>=now()-interval '6 hours' and not exists(select 1 from oasis_private.ops_programmes e where e.kind='service' and (e.starts_at at time zone 'Africa/Lagos')::date=d) then
   insert into oasis_private.ops_programmes(title,kind,starts_at,description,published,registration_open,checkin_open,fee_copy) values('Sunday Worship Service','service',t,'Weekly Sunday service. Attendance opens one hour before service.',true,false,true,'');n:=n+1;
  end if;
 end loop;
 return n;
end $$;
revoke all on function oasis_private.ensure_sunday_attendance() from public,anon,authenticated;
-- Private security-definer worker, called only by authenticated, checked wrapper.
create or replace function oasis_private.attendance_dispatch(a text,p jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); r text; staff boolean; acct oasis_private.portal_accounts%rowtype; prog oasis_private.ops_programmes%rowtype; part oasis_private.ops_participants%rowtype; m public.members%rowtype; mid uuid; pid uuid; q text; n int; before_mark boolean; selected jsonb; x jsonb; allowed uuid[]:='{}'; results jsonb:='[]'; target_ids uuid[]:='{}'; target_user uuid; is_staff_action boolean; 
begin
 if u is null or not oasis_private.mfa_ok() or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null and not coalesce(is_anonymous,false)) then raise exception 'Sign in with your verified account' using errcode='42501';end if;
 if jsonb_typeof(p) is distinct from 'object' or octet_length(p::text)>10000 then raise exception 'Invalid attendance request';end if;
 r:=oasis_private.my_role();staff:=coalesce(r in ('owner','events','usher'),false);
 select * into acct from oasis_private.portal_accounts where user_id=u;
 if a in ('staff_sessions','staff_search','staff_checkin','staff_guest','staff_card','staff_stats') and not staff then raise exception 'Attendance staff access required' using errcode='42501';end if;
 if a='staff_sessions' then
  return coalesce((select jsonb_agg(to_jsonb(z) order by z.starts_at desc) from (select e.id,e.title,e.kind,e.starts_at,e.published,e.checkin_open,e.attendance_complete,e.checkin_code,(e.checkin_open and not e.attendance_complete and now() between e.starts_at-interval '1 hour' and e.starts_at+interval '6 hours') as active,(select count(*) from oasis_private.ops_participants t where t.programme_id=e.id and t.attended_at is not null) as attended from oasis_private.ops_programmes e where not e.archived and e.starts_at between now()-interval '90 days' and now()+interval '60 days' order by e.starts_at desc limit 150) z),'[]');
 elsif a='staff_search' then
  q:=trim(coalesce(p->>'query',''));if length(q) not between 3 and 100 then return '[]';end if;
  return coalesce((select jsonb_agg(to_jsonb(z)) from (select n.full_name,oasis_private.membership_code(n.id) as code,n.details->>'member_group' as member_group from public.members n where upper(q)=oasis_private.membership_code(n.id) or strpos(lower(n.full_name),lower(q))>0 or (length(regexp_replace(q,'[^0-9]','','g'))>=7 and public.normalize_phone(q)=n.normalized_phone) order by n.full_name limit 12) z),'[]');
 elsif a='staff_card' then
  if r not in ('owner','events') then raise exception 'Only owner or programmes administrators can issue cards';end if;
  select * into m from public.members n where oasis_private.membership_code(n.id)=upper(trim(p->>'code'));if not found then raise exception 'Member not found';end if;
  return jsonb_build_object('name',m.full_name,'code',oasis_private.membership_code(m.id));
 elsif a='portal_card' then
  if acct.state is distinct from 'approved' or acct.member_id is null then return jsonb_build_object('card',null,'dependants','[]'::jsonb);end if;
  select * into m from public.members where id=acct.member_id;
  return jsonb_build_object('card',jsonb_build_object('name',m.full_name,'code',oasis_private.membership_code(m.id)),'dependants',coalesce((select jsonb_agg(jsonb_build_object('id',n.id,'name',n.full_name,'code',oasis_private.membership_code(n.id)) order by n.full_name) from public.members n where n.details->>'member_group' in ('Child','Teenager') and coalesce(n.details->>'guardian_verified_at','')<>'' and (n.details->>'guardian_member_id'=acct.member_id::text or n.details->'guardian_links' @> jsonb_build_array(jsonb_build_object('member_id',acct.member_id::text)))),'[]'));
 elsif a='portal_sessions' then
  if acct.user_id is null or acct.state='declined' then return '[]';end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id',e.id,'title',e.title,'starts_at',e.starts_at,'code',e.checkin_code) order by e.starts_at) from oasis_private.ops_programmes e where e.published and not e.archived and e.checkin_open and not e.attendance_complete and now() between e.starts_at-interval '1 hour' and e.starts_at+interval '6 hours'),'[]');
 elsif a='staff_stats' then
  pid:=(p->>'programme_id')::uuid;
  return jsonb_build_object('registered',(select count(*) from oasis_private.ops_participants where programme_id=pid),'attended',(select count(*) from oasis_private.ops_participants where programme_id=pid and attended_at is not null),'members',(select count(*) from oasis_private.ops_participants where programme_id=pid and attended_at is not null and member_id is not null),'unlinked',(select count(*) from oasis_private.ops_participants where programme_id=pid and attended_at is not null and member_id is null),'groups',coalesce((select jsonb_object_agg(g,c) from (select coalesce(nullif(n.details->>'member_group',''),'Unclassified') g,count(*) c from oasis_private.ops_participants t join public.members n on n.id=t.member_id where t.programme_id=pid and t.attended_at is not null group by 1) z),'{}'));
 elsif a not in ('staff_checkin','staff_guest','portal_checkin') then raise exception 'Unknown attendance action';end if;
 is_staff_action:=a<>'portal_checkin';
 if is_staff_action then
  select * into prog from oasis_private.ops_programmes e where e.id=(p->>'programme_id')::uuid and not e.archived for update;
 else
  if acct.user_id is null or acct.state='declined' then raise exception 'Request your My Oasis account first';end if;
  select * into prog from oasis_private.ops_programmes e where e.checkin_code=(p->>'code')::uuid and e.published and not e.archived for update;
 end if;
 if prog.id is null or not prog.checkin_open or prog.attendance_complete or now()<prog.starts_at-interval '1 hour' or now()>prog.starts_at+(case when is_staff_action then interval '24 hours' else interval '6 hours' end) then raise exception 'Check-in is not open. Ask an authorised events administrator to review this session.';end if;
 perform pg_advisory_xact_lock(hashtextextended(prog.id::text,0));
 if a='staff_guest' then
  q:=trim(coalesce(p->>'name',''));if length(q) not between 2 and 200 then raise exception 'Enter guest full name';end if;
  if exists(select 1 from oasis_private.ops_participants t where t.programme_id=prog.id and lower(trim(t.display_name))=lower(q)) then raise exception 'A matching name exists for this session. Ask programme staff to review it.';end if;
  insert into oasis_private.ops_participants(programme_id,display_name,attended_at,attendance_method,payment_status) values(prog.id,q,now(),'staff',case when prog.fee_copy='' then 'not required' else 'pending' end);
  return jsonb_build_object('name',q,'already',false);
 elsif a='staff_checkin' then
  q:=upper(trim(coalesce(p->>'code','')));
  if q~'^OOW-[0-9A-F]{12}$' then
   select id into mid from public.members n where oasis_private.membership_code(n.id)=q;if not found then raise exception 'Membership ID not recognised';end if;
   target_ids:=array[mid];
  elsif q~'^[0-9A-F-]{36}$' then
   select * into part from oasis_private.ops_participants t where t.programme_id=prog.id and t.pass_code=q::uuid;
   if not found then raise exception 'Pass does not belong to this session';end if;
   before_mark:=part.attended_at is not null;
   update oasis_private.ops_participants set attended_at=coalesce(attended_at,now()),attendance_method=case when attended_at is null then 'staff' else attendance_method end where id=part.id;
   return jsonb_build_object('name',part.display_name,'already',before_mark);
  else raise exception 'Enter a valid membership ID or event pass';end if;
 else
  if acct.state='approved' and acct.member_id is not null then
   allowed:=array[acct.member_id]||coalesce((select array_agg(n.id) from public.members n where n.details->>'member_group' in ('Child','Teenager') and coalesce(n.details->>'guardian_verified_at','')<>'' and (n.details->>'guardian_member_id'=acct.member_id::text or n.details->'guardian_links' @> jsonb_build_array(jsonb_build_object('member_id',acct.member_id::text)))),'{}'::uuid[]);
   selected:=p->'members';
   if jsonb_typeof(selected) is distinct from 'array' or jsonb_array_length(selected) not between 1 and 20 then raise exception 'Choose family members present';end if;
   for x in select value from jsonb_array_elements(selected) loop
    mid:=(x#>>'{}')::uuid;if not(mid=any(allowed)) then raise exception 'You can only check in yourself and verified dependants' using errcode='42501';end if;
    if not(mid=any(target_ids)) then target_ids:=array_append(target_ids,mid);end if;
   end loop;
  else
   select * into part from oasis_private.ops_participants t where t.programme_id=prog.id and t.user_id=u;
   if not found then insert into oasis_private.ops_participants(programme_id,user_id,display_name,payment_status) values(prog.id,u,acct.display_name,case when prog.fee_copy='' then 'not required' else 'pending' end) returning * into part;end if;
   before_mark:=part.attended_at is not null;update oasis_private.ops_participants set attended_at=coalesce(attended_at,now()),attendance_method=case when attended_at is null then 'self QR' else attendance_method end where id=part.id;
   return jsonb_build_object('title',prog.title,'people',jsonb_build_array(jsonb_build_object('name',part.display_name,'already',before_mark)));
  end if;
 end if;
 foreach mid in array target_ids loop
  select * into m from public.members where id=mid;
  if not found then raise exception 'Member not found';end if;
  select user_id into target_user from oasis_private.portal_accounts where member_id=mid and state='approved';
  select count(*) into n from oasis_private.ops_participants t where t.programme_id=prog.id and (t.member_id=mid or (target_user is not null and t.user_id=target_user));
  if n>1 then raise exception 'Conflicting prior registrations. Ask programme administrators to reconcile them.';end if;
  select * into part from oasis_private.ops_participants t where t.programme_id=prog.id and (t.member_id=mid or (target_user is not null and t.user_id=target_user));
  if not found then
   insert into oasis_private.ops_participants(programme_id,member_id,user_id,display_name,payment_status) values(prog.id,mid,target_user,m.full_name,case when prog.fee_copy='' then 'not required' else 'pending' end) returning * into part;
  elsif part.member_id is not null and part.member_id<>mid then raise exception 'Existing registration belongs to another member';end if;
  before_mark:=part.attended_at is not null;
  update oasis_private.ops_participants set member_id=coalesce(member_id,mid),user_id=coalesce(user_id,target_user),attended_at=coalesce(attended_at,now()),attendance_method=case when attended_at is null then case when is_staff_action then 'staff' else 'self QR' end else attendance_method end where id=part.id;
  results:=results||jsonb_build_array(jsonb_build_object('name',m.full_name,'already',before_mark));
 end loop;
 return case when is_staff_action then results->0 else jsonb_build_object('title',prog.title,'people',results) end;
end $$;
revoke all on function oasis_private.attendance_dispatch(text,jsonb) from public,anon,authenticated;
grant execute on function oasis_private.attendance_dispatch(text,jsonb) to authenticated;
create or replace function public.oasis_attendance(action text,payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select oasis_private.attendance_dispatch(action,payload)$$;
revoke all on function public.oasis_attendance(text,jsonb) from public,anon,authenticated;
grant execute on function public.oasis_attendance(text,jsonb) to authenticated;
-- Weekly generation is on the current project, with no external provider.
select oasis_private.ensure_sunday_attendance();
select cron.schedule('oasis-sunday-attendance','10 5 * * *','select oasis_private.ensure_sunday_attendance()');
-- Existing QR links use the same bounded self-check-in window, preserving old clients.
do $$ declare definition text; revised text; begin
 select pg_get_functiondef('oasis_private.ops_dispatch(text,jsonb)'::regprocedure) into definition;
 revised:=replace(definition,'starts_at between now()-interval ''24 hours'' and now()+interval ''4 hours''','starts_at between now()-interval ''6 hours'' and now()+interval ''1 hour''');
 if revised=definition then raise exception 'Legacy check-in time condition not found';end if;
 execute revised;
end $$;
