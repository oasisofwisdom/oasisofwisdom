-- Owner-controlled weekly encrypted application snapshots. This is not a PostgreSQL dump.
begin;
create table oasis_private.backup_settings(
 id boolean primary key default true check(id), enabled boolean not null default false,
 public_spki text, key_id text, next_at timestamptz, last_attempt timestamptz,
 running_id uuid, last_error text, created_at timestamptz not null default now()
);
insert into oasis_private.backup_settings(id) values(true);
create table oasis_private.backup_copies(
 id uuid primary key, key_id text not null, created_at timestamptz not null default now(),
 envelope text not null check(octet_length(envelope) between 100 and 20000000),
 sha256 text not null, size_bytes integer not null, verified_at timestamptz,
 offsite_copied_at timestamptz, drive_file_id text
);
alter table oasis_private.backup_settings enable row level security;
alter table oasis_private.backup_copies enable row level security;
revoke all on oasis_private.backup_settings,oasis_private.backup_copies from public,anon,authenticated;
-- A fixed allowlist: no password hashes, MFA keys, JWTs, worker/API credentials, device secrets or active access codes.
create function oasis_private.backup_capture() returns jsonb language plpgsql stable security definer set search_path='' as $$
declare tables text[]:=array[
 'public.members','public.submissions','public.member_change_history','public.content','public.forms','public.admin_roles','public.exams','public.exam_questions','public.exam_codes','public.exam_attempts',
 'oasis_private.portal_accounts','oasis_private.ops_programmes','oasis_private.ops_participants','oasis_private.ops_followups','oasis_private.ops_care','oasis_private.ops_units','oasis_private.ops_unit_leaders','oasis_private.ops_profile_changes','oasis_private.ops_reading','oasis_private.ops_saved','oasis_private.ops_recovery','oasis_private.ops_templates','oasis_private.ops_prayer_status','oasis_private.ops_bbc_links','oasis_private.ops_audit',
 'oasis_private.connect_unit_events','oasis_private.connect_unit_attendance','oasis_private.connect_unit_announcements','oasis_private.connect_preferences','oasis_private.connect_notices','oasis_private.connect_member_snapshots'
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
end $$;
revoke all on function oasis_private.backup_capture() from public,anon,authenticated;
create function oasis_private.backup_tick() returns void language plpgsql security definer set search_path='' as $$
declare cfg oasis_private.backup_settings%rowtype; token text;
begin
 select * into cfg from oasis_private.backup_settings;
 if cfg.enabled and cfg.next_at<=now() and (cfg.last_attempt is null or cfg.last_attempt<now()-interval '30 minutes') then
  select worker_token into token from oasis_private.connect_settings;
  perform net.http_post(url:='https://tltsqzyrznlbeblruxno.supabase.co/functions/v1/oasis-backup',headers:=jsonb_build_object('Content-Type','application/json','x-oasis-worker',token),body:='{}'::jsonb,timeout_milliseconds:=20000);
 end if;
end $$;
revoke all on function oasis_private.backup_tick() from public,anon,authenticated;
create function oasis_private.backup_admin(a text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare cfg oasis_private.backup_settings%rowtype; spki text:=p->>'public_spki'; fingerprint text:=p->>'key_id'; f bytea; cid uuid;
begin
 if oasis_private.my_role() is distinct from 'owner' or coalesce(auth.jwt()->>'aal','')<>'aal2' then raise exception 'Owner authenticator verification required' using errcode='42501';end if;
 select * into cfg from oasis_private.backup_settings;
 if a='status' then
  return jsonb_build_object('enabled',cfg.enabled,'configured',cfg.key_id is not null,'key_id',cfg.key_id,'next_at',cfg.next_at,'last_attempt',cfg.last_attempt,'last_error',cfg.last_error,'copies',coalesce((select jsonb_agg(to_jsonb(z) order by z.created_at desc) from (select id,key_id,created_at,size_bytes,sha256,verified_at,offsite_copied_at from oasis_private.backup_copies order by created_at desc limit 12) z),'[]'));
 elsif a='configure' then
  if cfg.key_id is not null then raise exception 'A recovery key is already configured. Keep the existing key and request a managed rotation if needed.';end if;
  if not coalesce(length(spki) between 500 and 700 and spki ~ '^[A-Za-z0-9+/]+={0,2}$' and fingerprint ~ '^[a-f0-9]{64}$',false) then raise exception 'Invalid recovery public key';end if;
  f:=decode(spki,'base64');
  if encode(sha256(f),'hex')<>fingerprint then raise exception 'Recovery key fingerprint does not match';end if;
  update oasis_private.backup_settings set enabled=true,public_spki=spki,key_id=fingerprint,next_at=now(),last_attempt=null,last_error=null where id and key_id is null;
  if not found then raise exception 'A recovery key is already configured';end if;
  perform oasis_private.backup_tick();return '{"ok":true}';
 elsif a='request' then
  if not cfg.enabled then raise exception 'Enable automatic backups first';end if;
  if cfg.last_attempt>now()-interval '5 minutes' then raise exception 'A backup was requested recently. Please wait.';end if;
  update oasis_private.backup_settings set next_at=now(),last_attempt=null,last_error=null where id;perform oasis_private.backup_tick();return '{"ok":true}';
 elsif a='download' then
  cid:=(p->>'id')::uuid;
  return (select jsonb_build_object('envelope',envelope,'sha256',sha256,'created_at',created_at) from oasis_private.backup_copies where id=cid);
 elsif a='verify' then
  cid:=(p->>'id')::uuid;
  update oasis_private.backup_copies set verified_at=now() where id=cid and sha256=p->>'sha256';
  if not found then raise exception 'Verified file does not match a stored backup';end if;
  update oasis_private.connect_settings set backup_verified_at=now();return '{"ok":true}';
 elsif a='pause' then
  update oasis_private.backup_settings set enabled=false,running_id=null;return '{"ok":true}';
 elsif a='resume' then
  if cfg.key_id is null then raise exception 'Configure a recovery key first';end if;
  update oasis_private.backup_settings set enabled=true,next_at=now(),last_attempt=null,last_error=null;perform oasis_private.backup_tick();return '{"ok":true}';
 end if;
 raise exception 'Unknown backup action';
end $$;
revoke all on function oasis_private.backup_admin(text,jsonb) from public,anon,authenticated;
grant execute on function oasis_private.backup_admin(text,jsonb) to authenticated;
create function public.oasis_backup_admin(action text,payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select oasis_private.backup_admin(action,payload)$$;
revoke all on function public.oasis_backup_admin(text,jsonb) from public,anon,authenticated;
grant execute on function public.oasis_backup_admin(text,jsonb) to authenticated;
create function oasis_private.backup_worker(worker text,a text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare cfg oasis_private.backup_settings%rowtype; cid uuid; enc text; file jsonb; size_value int; data jsonb;
begin
 if not exists(select 1 from oasis_private.connect_settings where worker_token=worker) then raise exception 'Worker denied' using errcode='42501';end if;
 select * into cfg from oasis_private.backup_settings for update;
 if a='claim' then
  if not cfg.enabled or cfg.next_at>now() or (cfg.last_attempt is not null and cfg.last_attempt>now()-interval '30 minutes') then return 'null';end if;
  if (select coalesce(sum(size_bytes),0) from oasis_private.backup_copies)>35000000 then update oasis_private.backup_settings set last_error='Backup storage limit reached. Review independent copies.',last_attempt=now() where id;return 'null';end if;
  cid:=gen_random_uuid();
  update oasis_private.backup_settings set running_id=cid,last_attempt=now(),last_error=null where id;
  data:=oasis_private.backup_capture();
  return jsonb_build_object('id',cid,'public_spki',cfg.public_spki,'key_id',cfg.key_id,'data',data);
 elsif a='commit' then
  cid:=(p->>'id')::uuid;enc:=p->>'envelope';size_value:=octet_length(enc);
  if not cfg.enabled or cfg.running_id is distinct from cid or size_value is null or size_value not between 100 and 20000000 then raise exception 'Backup is not eligible';end if;
  file:=enc::jsonb;
  if file->>'format' is distinct from 'oasis-automatic-backup-v1' or file->>'key_id' is distinct from cfg.key_id or file->>'id' is distinct from cid::text or not (file?'encrypted_key' and file?'iv' and file?'data') then raise exception 'Invalid encrypted backup envelope';end if;
  if (select coalesce(sum(size_bytes),0) from oasis_private.backup_copies)+size_value>40000000 then raise exception 'Backup storage limit reached';end if;
  insert into oasis_private.backup_copies(id,key_id,envelope,sha256,size_bytes) values(cid,cfg.key_id,enc,encode(sha256(convert_to(enc,'UTF8')),'hex'),size_value);
  update oasis_private.backup_settings set running_id=null,next_at=now()+interval '7 days',last_error=null where id;
  update oasis_private.connect_settings set backup_exported_at=now();
  -- Never remove an unconfirmed off-site copy; only prune already-confirmed older encrypted copies.
  delete from oasis_private.backup_copies where offsite_copied_at is not null and id not in(select id from oasis_private.backup_copies order by created_at desc limit 8);
  return '{"ok":true}';
 elsif a='fail' then
  cid:=(p->>'id')::uuid;
  update oasis_private.backup_settings set running_id=null,last_error='Encrypted backup failed. A retry will be attempted.' where id and running_id=cid;
  return '{"ok":true}';
 end if;raise exception 'Worker action unavailable';
end $$;
revoke all on function oasis_private.backup_worker(text,text,jsonb) from public,anon,authenticated;
grant execute on function oasis_private.backup_worker(text,text,jsonb) to service_role;
create function public.oasis_backup_worker(worker text,action text,payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select oasis_private.backup_worker(worker,action,payload)$$;
revoke all on function public.oasis_backup_worker(text,text,jsonb) from public,anon,authenticated;
grant execute on function public.oasis_backup_worker(text,text,jsonb) to service_role;
select cron.schedule('oasis-backup-15m','*/15 * * * *','select oasis_private.backup_tick()');
commit;
