-- Private member photos, staff graphic templates and opt-in public campaigns.
begin;
alter table public.admin_roles drop constraint admin_roles_role_check;
alter table public.admin_roles add constraint admin_roles_role_check check(role in ('owner','editor','membership','prayer','events','bbc','forms','usher','records','communications','library','devotional','media','graphics'));
alter table public.admin_roles drop constraint staff_assigned_roles_valid;
alter table public.admin_roles add constraint staff_assigned_roles_valid check(assigned_roles is null or (cardinality(assigned_roles) between 1 and 14 and array_position(assigned_roles,null) is null and assigned_roles <@ array['owner','editor','membership','prayer','events','bbc','forms','usher','records','communications','library','devotional','media','graphics'] and role=any(assigned_roles) and (not ('owner'=any(assigned_roles)) or assigned_roles=array['owner'])));
CREATE OR REPLACE FUNCTION oasis_private.staff_access(action text, p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor_id uuid:=auth.uid(); target_id uuid; requested text; requested_roles text[]; current_role text; current_roles text[]; is_protected boolean; primary_owner boolean; entry jsonb; address text;
begin
 if actor_id is null or oasis_private.my_role() is distinct from 'owner' or coalesce(auth.jwt()->>'aal','')<>'aal2' then
  raise exception 'Full-access administrator and authenticator verification required' using errcode='42501';
 end if;
 if p is null or jsonb_typeof(p)<>'object' or octet_length(p::text)>2000 then raise exception 'Invalid staff request';end if;
 select protected_owner into primary_owner from public.admin_roles where user_id=actor_id;
 if action='list' then
  return jsonb_build_object('primary_owner',primary_owner,'require_all_mfa',false,'staff',coalesce((select jsonb_agg(jsonb_build_object('id',a.user_id,'email',u.email,'role',a.role,'roles',coalesce(a.assigned_roles,array[a.role]),'protected',a.protected_owner,'self',a.user_id=actor_id,'mfa',exists(select 1 from auth.mfa_factors f where f.user_id=a.user_id and f.status='verified')) order by a.protected_owner desc,u.email) from public.admin_roles a join auth.users u on u.id=a.user_id),'[]'::jsonb));
 elsif action='lookup' then
  address:=lower(trim(coalesce(p->>'email','')));
  if length(address)>320 or address !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then raise exception 'Enter the exact account email';end if;
  select jsonb_build_object('id',u.id,'email',u.email,'verified',u.email_confirmed_at is not null,'mfa',exists(select 1 from auth.mfa_factors f where f.user_id=u.id and f.status='verified'),'role',a.role,'roles',coalesce(a.assigned_roles,array[a.role]),'protected',coalesce(a.protected_owner,false),'self',u.id=actor_id) into entry
  from auth.users u left join public.admin_roles a on a.user_id=u.id
  where lower(u.email)=address and not coalesce(u.is_anonymous,false) and not exists(select 1 from auth.users x where lower(x.email)=address and x.id<>u.id);
  return coalesce(entry,'null'::jsonb);
 elsif action not in ('assign','assign_multiple','revoke') then raise exception 'Unknown staff action';end if;
 target_id:=(p->>'id')::uuid;
 if target_id is null or target_id=actor_id then raise exception 'You cannot change your own staff access';end if;
 -- Serialize role changes, then recheck the acting owner to prevent a concurrent revocation race.
 perform pg_advisory_xact_lock(hashtextextended('oasis_staff_access',0));
 if oasis_private.my_role() is distinct from 'owner' then raise exception 'Owner access revoked' using errcode='42501';end if;
 select protected_owner into primary_owner from public.admin_roles where user_id=actor_id and role='owner' for update;
 if not found then raise exception 'Owner access revoked' using errcode='42501';end if;
 select role,protected_owner,coalesce(assigned_roles,array[role]) into current_role,is_protected,current_roles from public.admin_roles where user_id=target_id;
 if coalesce(is_protected,false) then raise exception 'Primary owner access is protected';end if;
 if current_role='owner' and not primary_owner then raise exception 'Only the primary owner can change a full-access administrator';end if;
 if action='revoke' then
  if current_role is null then raise exception 'No staff access to remove';end if;
  delete from public.admin_roles where user_id=target_id;
  insert into oasis_private.ops_audit(actor,object_type,row_key,action) values(actor_id,'admin_roles',target_id::text,'REVOKE '||array_to_string(current_roles,','));
 else
  if action='assign_multiple' then
   if jsonb_typeof(p->'roles') is distinct from 'array' then raise exception 'Choose at least one role';end if;
   if jsonb_array_length(p->'roles') not between 1 and 14 then raise exception 'Choose between one and fourteen roles';end if;
   select array_agg(distinct v order by v) into requested_roles from jsonb_array_elements_text(p->'roles') as t(v);
  else requested_roles:=array[p->>'role'];end if;
  if exists(select 1 from unnest(requested_roles) r where r is null or r not in ('owner','editor','membership','prayer','events','bbc','forms','usher','records','communications','library','devotional','media','graphics')) then raise exception 'Choose valid roles';end if;
  if 'owner'=any(requested_roles) and cardinality(requested_roles)>1 then raise exception 'Full access already includes all roles';end if;
  requested:=case when current_role=any(requested_roles) then current_role else requested_roles[1] end;
  if requested='owner' and not primary_owner then raise exception 'Only the primary owner can grant full access';end if;
  if not exists(select 1 from auth.users u where u.id=target_id and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)) then raise exception 'The account must verify its email first';end if;
  if exists(select 1 from unnest(requested_roles) r where oasis_private.staff_mfa_required(r)) and not exists(select 1 from auth.mfa_factors f where f.user_id=target_id and f.status='verified') then raise exception 'This role requires a verified authenticator. Set it up in My Oasis first';end if;
  if current_roles @> requested_roles and current_roles <@ requested_roles then return '{"ok":true,"unchanged":true}';end if;
  insert into public.admin_roles(user_id,role,assigned_roles) values(target_id,requested,requested_roles) on conflict(user_id) do update set role=excluded.role,assigned_roles=excluded.assigned_roles;
  insert into oasis_private.ops_audit(actor,object_type,row_key,action) values(actor_id,'admin_roles',target_id::text,coalesce('CHANGE '||array_to_string(current_roles,',')||' TO ','GRANT ')||array_to_string(requested_roles,','));
 end if;
 return '{"ok":true}';
end $function$
;
create table oasis_private.graphics_photo_preferences(
 member_id uuid primary key references public.members(id) on delete cascade,
 publicity_consent boolean not null default false,
 updated_at timestamptz not null default now()
);
create table oasis_private.graphics_templates(
 id text primary key check(id ~ '^[a-z0-9-]{1,80}$'),
 kind text not null check(kind in ('birthday','anniversary','event')),
 title text not null check(length(title) between 1 and 100),
 design jsonb not null check(jsonb_typeof(design)='object' and octet_length(design::text)<1000000),
 updated_at timestamptz not null default now()
);
create table oasis_private.graphics_campaigns(
 programme_id uuid primary key references oasis_private.ops_programmes(id) on delete cascade,
 template_id text not null check(length(template_id)<=80),
 enabled boolean not null default false,
 registration_required boolean not null default false,
 generated bigint not null default 0,
 updated_at timestamptz not null default now()
);
alter table oasis_private.graphics_photo_preferences enable row level security;
alter table oasis_private.graphics_templates enable row level security;
alter table oasis_private.graphics_campaigns enable row level security;
revoke all on oasis_private.graphics_photo_preferences,oasis_private.graphics_templates,oasis_private.graphics_campaigns from public,anon,authenticated;
create or replace function oasis_private.graphics_member() returns uuid language sql stable security definer set search_path='' as $$
 select a.member_id from oasis_private.portal_accounts a join auth.users u on u.id=a.user_id
 where a.user_id=auth.uid() and a.state='approved' and a.member_id is not null and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false) and oasis_private.mfa_ok()
$$;
create or replace function oasis_private.graphics_photo_allowed(p_name text,p_write boolean) returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and p_name ~ '^[a-f0-9-]{36}/portrait\.jpg$' and
 (p_name=coalesce(oasis_private.graphics_member()::text,'')||'/portrait.jpg' or (not p_write and oasis_private.my_role() in ('owner','graphics','records')))
$$;
revoke all on function oasis_private.graphics_member() from public,anon,authenticated;
revoke all on function oasis_private.graphics_photo_allowed(text,boolean) from public,anon,authenticated;
grant execute on function oasis_private.graphics_photo_allowed(text,boolean) to authenticated;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('member-portraits','member-portraits',false,307200,array['image/jpeg']);
create policy graphics_portrait_read on storage.objects for select to authenticated using(bucket_id='member-portraits' and oasis_private.graphics_photo_allowed(name,false));
create policy graphics_portrait_insert on storage.objects for insert to authenticated with check(bucket_id='member-portraits' and oasis_private.graphics_photo_allowed(name,true));
create policy graphics_portrait_update on storage.objects for update to authenticated using(bucket_id='member-portraits' and oasis_private.graphics_photo_allowed(name,true)) with check(bucket_id='member-portraits' and oasis_private.graphics_photo_allowed(name,true));
create policy graphics_portrait_delete on storage.objects for delete to authenticated using(bucket_id='member-portraits' and oasis_private.graphics_photo_allowed(name,true));
create policy graphics_portrait_read_guard on storage.objects as restrictive for select to authenticated using(bucket_id<>'member-portraits' or oasis_private.graphics_photo_allowed(name,false));
create policy graphics_portrait_insert_guard on storage.objects as restrictive for insert to authenticated with check(bucket_id<>'member-portraits' or oasis_private.graphics_photo_allowed(name,true));
create policy graphics_portrait_update_guard on storage.objects as restrictive for update to authenticated using(bucket_id<>'member-portraits' or oasis_private.graphics_photo_allowed(name,true)) with check(bucket_id<>'member-portraits' or oasis_private.graphics_photo_allowed(name,true));
create policy graphics_portrait_delete_guard on storage.objects as restrictive for delete to authenticated using(bucket_id<>'member-portraits' or oasis_private.graphics_photo_allowed(name,true));
create policy graphics_portrait_anon_guard on storage.objects as restrictive for all to anon using(bucket_id<>'member-portraits') with check(bucket_id<>'member-portraits');
create or replace function oasis_private.graphics_has_registration(p uuid) returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and oasis_private.mfa_ok() and exists(select 1 from auth.users u where u.id=auth.uid() and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false))
 and exists(select 1 from oasis_private.ops_participants t where t.programme_id=p and t.attendance_superseded_by is null and t.event_registration_no is not null and (t.user_id=auth.uid() or t.member_id=oasis_private.graphics_member()))
$$;
revoke all on function oasis_private.graphics_has_registration(uuid) from public,anon,authenticated;
create or replace function oasis_private.graphics_dispatch(a text,p jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare mid uuid; pid uuid; tid text; c oasis_private.graphics_campaigns%rowtype; t oasis_private.graphics_templates%rowtype; result jsonb; is_staff boolean;
begin
 if p is null or jsonb_typeof(p)<>'object' or octet_length(p::text)>1005000 then raise exception 'Invalid graphics request';end if;
 if a in ('public_list','campaign','generated') then
  if a='public_list' then
   return coalesce((select jsonb_agg(jsonb_build_object('id',e.id,'title',e.title,'starts_at',e.starts_at,'ends_at',e.ends_at,'registration_required',g.registration_required) order by e.starts_at) from oasis_private.graphics_campaigns g join oasis_private.ops_programmes e on e.id=g.programme_id where g.enabled and e.published and not e.archived and not e.attendance_test and coalesce(e.ends_at,e.starts_at+interval '1 day')>now()),'[]');
  end if;
  pid:=(p->>'id')::uuid;
  select g.* into c from oasis_private.graphics_campaigns g join oasis_private.ops_programmes e on e.id=g.programme_id where g.programme_id=pid and g.enabled and e.published and not e.archived and not e.attendance_test and coalesce(e.ends_at,e.starts_at+interval '1 day')>now();
  if not found then raise exception 'This flyer is not available';end if;
  if c.registration_required and not oasis_private.graphics_has_registration(pid) then raise exception 'An approved registration linked to your My Oasis account is required' using errcode='42501';end if;
  if a='generated' then update oasis_private.graphics_campaigns set generated=generated+1 where programme_id=pid;return '{"ok":true}';end if;
  select * into t from oasis_private.graphics_templates where id=c.template_id and kind='event';
  return jsonb_build_object('template_id',c.template_id,'design',t.design,'programme',(select jsonb_build_object('id',e.id,'title',e.title,'starts_at',e.starts_at,'ends_at',e.ends_at) from oasis_private.ops_programmes e where e.id=pid));
 end if;
 mid:=oasis_private.graphics_member();
 if a in ('my_photo','consent') then
  if mid is null then raise exception 'Verified membership link required' using errcode='42501';end if;
  if a='consent' then insert into oasis_private.graphics_photo_preferences(member_id,publicity_consent) values(mid,coalesce((p->>'enabled')::boolean,false)) on conflict(member_id) do update set publicity_consent=excluded.publicity_consent,updated_at=now();end if;
  return jsonb_build_object('id',mid,'has_photo',exists(select 1 from storage.objects where bucket_id='member-portraits' and name=mid::text||'/portrait.jpg'),'consent',coalesce((select publicity_consent from oasis_private.graphics_photo_preferences where member_id=mid),false));
 end if;
 is_staff:=coalesce(oasis_private.my_role() in ('owner','graphics'),false);
 if not is_staff then raise exception 'Graphics Manager access required' using errcode='42501';end if;
 if a='directory' then
  return coalesce((select jsonb_agg(jsonb_build_object('id',m.id,'name',m.full_name,'code',case when m.membership_number is not null then oasis_private.display_member_number(m.membership_number) else null end,'birthday',m.details->>'birthday_month_day','wedding',m.details->>'wedding_date','marital',m.details->>'marital_status','family_id',case when coalesce(m.details#>>'{family_link,verified_at}','')<>'' then m.details#>>'{family_link,id}' end,'relationship',m.details#>>'{family_link,relationship}','consent',coalesce(f.publicity_consent,false),'has_photo',exists(select 1 from storage.objects s where s.bucket_id='member-portraits' and s.name=m.id::text||'/portrait.jpg')) order by m.full_name) from public.members m left join oasis_private.graphics_photo_preferences f on f.member_id=m.id),'[]'::jsonb);
 elsif a='settings' then
  return jsonb_build_object('templates',coalesce((select jsonb_agg(jsonb_build_object('id',id,'kind',kind,'title',title,'design',design) order by title) from oasis_private.graphics_templates),'[]'),'programmes',coalesce((select jsonb_agg(jsonb_build_object('id',e.id,'title',e.title,'starts_at',e.starts_at,'ends_at',e.ends_at,'published',e.published,'enabled',coalesce(g.enabled,false),'template_id',g.template_id,'registration_required',coalesce(g.registration_required,false),'generated',coalesce(g.generated,0)) order by e.starts_at) from oasis_private.ops_programmes e left join oasis_private.graphics_campaigns g on g.programme_id=e.id where not e.archived and not e.attendance_test and (coalesce(e.ends_at,e.starts_at+interval '1 day')>now() or g.programme_id is not null)),'[]'));
 elsif a='save_template' then
  tid:=p->>'id';
  if p->>'kind' not in ('birthday','anniversary','event') or tid !~ '^custom-[a-f0-9-]{36}$' or jsonb_typeof(p->'design') is distinct from 'object' then raise exception 'Invalid custom template';end if;
  insert into oasis_private.graphics_templates(id,kind,title,design) values(tid,p->>'kind',trim(p->>'title'),p->'design') on conflict(id) do update set title=excluded.title,design=excluded.design,updated_at=now() where graphics_templates.kind=excluded.kind;
  return '{"ok":true}';
 elsif a='save_campaign' then
  pid:=(p->>'id')::uuid;tid:=p->>'template_id';
  if tid not in ('event-energetic','event-majestic','event-atmospheric') and not exists(select 1 from oasis_private.graphics_templates where id=tid and kind='event') then raise exception 'Choose an event template';end if;
  if not exists(select 1 from oasis_private.ops_programmes where id=pid and not archived and not attendance_test and (not coalesce((p->>'enabled')::boolean,false) or published)) then raise exception 'Choose a published programme to enable public graphics';end if;
  insert into oasis_private.graphics_campaigns(programme_id,template_id,enabled,registration_required) values(pid,tid,coalesce((p->>'enabled')::boolean,false),coalesce((p->>'registration_required')::boolean,false)) on conflict(programme_id) do update set template_id=excluded.template_id,enabled=excluded.enabled,registration_required=excluded.registration_required,updated_at=now();
  return '{"ok":true}';
 end if;
 raise exception 'Unknown graphics action';
end $$;
revoke all on function oasis_private.graphics_dispatch(text,jsonb) from public,anon,authenticated;
grant execute on function oasis_private.graphics_dispatch(text,jsonb) to anon,authenticated;
create or replace function public.oasis_graphics(action text,payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$ select oasis_private.graphics_dispatch(action,payload) $$;
revoke all on function public.oasis_graphics(text,jsonb) from public,anon,authenticated;
grant execute on function public.oasis_graphics(text,jsonb) to anon,authenticated;
commit;
