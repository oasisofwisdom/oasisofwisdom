-- Off-site copies require explicit owner authorization.
begin;
alter table oasis_private.backup_settings add column offsite_sync_authorized boolean not null default false;
create or replace function oasis_private.backup_admin(a text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare cfg oasis_private.backup_settings%rowtype; spki text:=p->>'public_spki'; fingerprint text:=p->>'key_id'; f bytea; cid uuid;
begin
 if oasis_private.my_role() is distinct from 'owner' or coalesce(auth.jwt()->>'aal','')<>'aal2' then raise exception 'Owner authenticator verification required' using errcode='42501';end if;
 select * into cfg from oasis_private.backup_settings;
 if a='status' then
  return jsonb_build_object('enabled',cfg.enabled,'configured',cfg.key_id is not null,'key_id',cfg.key_id,'next_at',cfg.next_at,'last_attempt',cfg.last_attempt,'last_error',cfg.last_error,'offsite_folder_url',cfg.offsite_folder_url,'offsite_sync_authorized',cfg.offsite_sync_authorized,'copies',coalesce((select jsonb_agg(to_jsonb(z) order by z.created_at desc) from (select id,key_id,created_at,size_bytes,sha256,verified_at,offsite_copied_at from oasis_private.backup_copies order by created_at desc limit 12) z),'[]'));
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
 elsif a='authorize_offsite' then
  if cfg.offsite_folder_url is null and coalesce((p->>'enabled')::boolean,false) then raise exception 'No independent backup folder is configured';end if;
  update oasis_private.backup_settings set offsite_sync_authorized=coalesce((p->>'enabled')::boolean,false) where id;return '{"ok":true}';
 elsif a='pause' then
  update oasis_private.backup_settings set enabled=false,running_id=null;return '{"ok":true}';
 elsif a='resume' then
  if cfg.key_id is null then raise exception 'Configure a recovery key first';end if;
  update oasis_private.backup_settings set enabled=true,next_at=now(),last_attempt=null,last_error=null;perform oasis_private.backup_tick();return '{"ok":true}';
 end if;
 raise exception 'Unknown backup action';
end $$;
commit;
