
-- Reserved numbers are private administrative configuration, not member records.
create table if not exists oasis_private.member_number_reservations (
 number bigint primary key check (number between 1 and 999999999999999),
 reason text not null check (length(trim(reason)) between 5 and 250),
 reserved_by uuid,
 reserved_at timestamptz not null default now()
);
alter table oasis_private.member_number_reservations enable row level security;
revoke all on table oasis_private.member_number_reservations from public, anon, authenticated, service_role;
insert into oasis_private.member_number_reservations(number,reason)
select n,'Reserved for church leadership' from generate_series(1,10) n on conflict(number) do nothing;

-- Unlinked provisional registration receipts must never be reassigned.
create or replace function oasis_private.number_pending_registration(n bigint) returns boolean
language sql stable security invoker set search_path to '' as $$
 select exists(select 1 from public.submissions where category='membership' and registration_number=n and member_id is null and status in ('new','reviewed'))
$$;
revoke all on function oasis_private.number_pending_registration(bigint) from public,anon,authenticated,service_role;

-- Automatic allocation does not resurrect an issued ID; intentional manual reassignment is permitted.
create or replace function oasis_private.number_previously_issued(n bigint) returns boolean
language sql stable security invoker set search_path to '' as $$
 select exists(select 1 from public.submissions where category='membership' and registration_number=n)
 or exists(select 1 from public.member_change_history where changes#>>'{membership_number,before}'=n::text or changes#>>'{membership_number,after}'=n::text)
 or exists(select 1 from oasis_private.ops_recovery where object_type='members' and data->>'membership_number'=n::text)
$$;
revoke all on function oasis_private.number_previously_issued(bigint) from public,anon,authenticated,service_role;

create or replace function oasis_private.number_available_automatically(n bigint) returns boolean
language sql stable security invoker set search_path to '' as $$
 select n>10
 and not exists(select 1 from oasis_private.member_number_reservations where number=n)
 and not exists(select 1 from public.members where membership_number=n)
 and not oasis_private.number_previously_issued(n)
$$;
revoke all on function oasis_private.number_available_automatically(bigint) from public,anon,authenticated,service_role;

create or replace function oasis_private.next_ordinary_number_preview() returns bigint
language plpgsql security invoker set search_path to '' as $$
declare n bigint; called boolean;
begin
 select last_value,is_called into n,called from oasis_private.member_number_seq;
 if called then n:=n+1; end if;
 while not oasis_private.number_available_automatically(n) loop n:=n+1; end loop;
 return n;
end $$;
revoke all on function oasis_private.next_ordinary_number_preview() from public,anon,authenticated,service_role;

create or replace function oasis_private.allocate_ordinary_member_number() returns bigint
language plpgsql security invoker set search_path to '' as $$
declare n bigint;
begin
 perform pg_advisory_xact_lock(hashtextextended('oasis_member_number',0));
 loop
   n:=nextval('oasis_private.member_number_seq'::regclass);
   if oasis_private.number_available_automatically(n) then return n; end if;
 end loop;
end $$;
revoke all on function oasis_private.allocate_ordinary_member_number() from public,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION oasis_private.assign_member_number()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare last_assigned bigint; receipt text; reserved bigint;
begin
 if tg_op='UPDATE' then
  if new.membership_number is distinct from old.membership_number then
   if current_setting('oasis.authorized_number_change',true) is distinct from old.id::text||':'||old.membership_number::text||':'||new.membership_number::text or (auth.uid() is not null and (oasis_private.my_role() is distinct from 'owner' or auth.jwt()->>'aal' is distinct from 'aal2' or not oasis_private.mfa_ok())) then raise exception 'Membership numbers can only be reassigned through the full-access membership number manager' using errcode='42501';end if;
   if new.membership_number is null or new.membership_number<1 then raise exception 'Invalid membership number';end if;
  end if;return new;
 end if;
 perform pg_advisory_xact_lock(hashtextextended('oasis_member_number',0));
 if new.membership_number is null then
  receipt:=coalesce(nullif(current_setting('oasis.review_submission',true),''),nullif(current_setting('oasis.registration_reservation',true),''));
  if receipt is not null and auth.uid() is not null and oasis_private.my_role() in ('owner','records') then
   select registration_number into reserved from public.submissions where id=receipt::uuid and category='membership' and form_slug in ('member-update','youth-update') and status in ('new','reviewed') and member_id is null for update;
   if reserved is not null and (reserved<=10 or exists(select 1 from oasis_private.member_number_reservations where number=reserved) or exists(select 1 from public.members where membership_number=reserved)) then reserved:=null;end if;
  end if;
  new.membership_number:=coalesce(reserved,oasis_private.allocate_ordinary_member_number());
 else
  if auth.uid() is not null and (oasis_private.my_role() is distinct from 'owner' or not exists(select 1 from oasis_private.ops_recovery r where r.object_type='members' and r.row_key=new.id::text and r.restored_at is null and r.data->>'membership_number'=new.membership_number::text)) then raise exception 'Membership numbers are assigned automatically';end if;
  if (new.membership_number<=10 or exists(select 1 from oasis_private.member_number_reservations where number=new.membership_number)) and not exists(select 1 from oasis_private.ops_recovery r where r.object_type='members' and r.row_key=new.id::text and r.restored_at is null and r.data->>'membership_number'=new.membership_number::text) then raise exception 'That number is reserved for leadership';end if;
  select last_value into last_assigned from oasis_private.member_number_seq;
  if new.membership_number>last_assigned then perform setval('oasis_private.member_number_seq'::regclass,new.membership_number,true);end if;
 end if;
 return new;
end $function$;

CREATE OR REPLACE FUNCTION oasis_private.submit_registration(p_slug text, p_version integer, p_data jsonb, p_honeypot text DEFAULT ''::text, p_consent boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare receipt_id uuid; canonical uuid; n bigint; cat text; code text; parent public.submissions%rowtype;
begin
 if p_slug not in ('member-update','youth-update','first-timer') or p_slug is null then raise exception 'Invalid registration form';end if;
 if jsonb_typeof(p_data)='object' then
  perform pg_advisory_xact_lock(hashtextextended('attendance-guest:'||oasis_private.member_name_key(p_data->>'full_name')||'|'||public.normalize_phone(p_data->>'phone'),0));
 end if;
 receipt_id:=oasis_private.submit_form(p_slug,p_version,p_data,p_honeypot,p_consent);
 select category into cat from public.submissions s where s.id=receipt_id;
 canonical:=oasis_private.find_guest_identity(p_data->>'full_name',p_data->>'phone',p_data->>'email',receipt_id);
 if cat='visitor' and p_slug='first-timer' then
  if canonical is not null then
   select * into parent from public.submissions where id=canonical for update;
   if parent.registration_number is null then
    n:=nextval('oasis_private.visitor_registration_seq'::regclass);
    update public.submissions set registration_number=n where id=canonical;
   else n:=parent.registration_number;end if;
   update public.submissions set attendance_identity_id=canonical,registration_claimed_by=parent.registration_claimed_by where id=receipt_id;
   receipt_id:=canonical;
  else
   n:=nextval('oasis_private.visitor_registration_seq'::regclass);
   update public.submissions set registration_number=n where id=receipt_id;
  end if;
  code:=oasis_private.visitor_code(n);
 elsif cat='membership' and p_slug in ('member-update','youth-update') then
  if canonical is null then
   canonical:=(oasis_private.attendance_identity_candidate(p_data->>'full_name',p_data->>'phone',p_data->>'email',receipt_id)->>'sid')::uuid;
  end if;
  perform pg_advisory_xact_lock(hashtextextended('oasis_member_number',0));n:=oasis_private.allocate_ordinary_member_number();
  code:=oasis_private.display_member_number(n);
  update public.submissions set registration_number=n,attendance_identity_id=canonical where id=receipt_id;
 else raise exception 'Registration form configuration changed';end if;
 return jsonb_build_object('receipt',receipt_id,'code',code,'kind',cat);
end $function$;
CREATE OR REPLACE FUNCTION oasis_private.submit_registration_identity(p_slug text, p_version integer, p_data jsonb, p_honeypot text, p_consent boolean, p_identity_response text, p_match_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare n text; ph text; em text; candidate jsonb; match_key text; state text; receipt_id uuid; canonical uuid; parent public.submissions%rowtype; code text; num bigint; cat text; b timestamptz:=date_trunc('minute',now()); k text; headers jsonb; hits int;
begin
 select f.category into cat from public.forms f where f.slug=p_slug and f.active and f.version=p_version;
 if p_slug is null or (p_slug not in ('member-update','youth-update','first-timer') and cat is distinct from 'event') then raise exception 'Invalid registration form';end if;
 if p_consent is distinct from true or coalesce(p_honeypot,'')<>'' or jsonb_typeof(p_data) is distinct from 'object' or octet_length(p_data::text)>25000 then raise exception 'Check your registration details and consent';end if;
 if not exists(select 1 from public.forms f where f.slug=p_slug and f.active and f.version=p_version) then raise exception 'This form has changed. Refresh and try again.';end if;
 n:=trim(coalesce(p_data->>'full_name',''));ph:=trim(coalesce(p_data->>'phone',''));em:=lower(trim(coalesce(p_data->>'email','')));
 if length(n)>150 or length(ph)>25 or length(em)>254 then raise exception 'Check your name, phone and email';end if;
 headers:=coalesce(nullif(current_setting('request.headers',true),'')::jsonb,'{}');
 k:='registration:'||md5((now() at time zone 'Africa/Lagos')::date::text||'|'||left(coalesce(headers->>'cf-connecting-ip',split_part(headers->>'x-forwarded-for',',',1),'unknown'),100));
 insert into oasis_private.attendance_attempts values(b,'registration:global',1) on conflict(bucket,rate_key) do update set hits=oasis_private.attendance_attempts.hits+1 returning oasis_private.attendance_attempts.hits into hits;
 if hits>400 then raise exception 'Please wait a minute and try again.';end if;
 insert into oasis_private.attendance_attempts values(b,k,1) on conflict(bucket,rate_key) do update set hits=oasis_private.attendance_attempts.hits+1 returning oasis_private.attendance_attempts.hits into hits;
 if hits>30 then raise exception 'Please wait a minute and try again.';end if;
 perform pg_advisory_xact_lock(hashtextextended('attendance-guest:'||oasis_private.member_name_key(n)||'|'||public.normalize_phone(ph),0));
 candidate:=oasis_private.attendance_identity_candidate(n,ph,em);
 state:=candidate->>'state';
 match_key:=md5(p_slug||'|'||p_version||'|'||candidate::text||'|'||oasis_private.member_name_key(n)||'|'||public.normalize_phone(ph)||'|'||em);
 if state='none' then
  if coalesce(p_identity_response,'')<>'' then raise exception 'Your matching record changed. Please submit the form again.';end if;
  if cat='event' then receipt_id:=oasis_private.submit_form(p_slug,p_version,p_data,p_honeypot,p_consent);return jsonb_build_object('receipt',receipt_id,'kind','event');end if;
  return oasis_private.submit_registration(p_slug,p_version,p_data,p_honeypot,p_consent);
 end if;
 if p_match_key is distinct from match_key or (state='match' and coalesce(p_identity_response,'') not in ('yes','review')) or (state='review' and p_identity_response is distinct from 'review') then
  return jsonb_build_object('identity_confirmation',state,'match_key',match_key);
 end if;
 if p_identity_response='review' and cat='event' then perform set_config('oasis.event_identity_review','1',true);end if;
 receipt_id:=oasis_private.submit_form(p_slug,p_version,p_data,p_honeypot,p_consent);
 if cat='event' then perform set_config('oasis.event_identity_review','',true);end if;
 select s.category into cat from public.submissions s where s.id=receipt_id;
 if p_identity_response='review' then
  update public.submissions set attendance_identity_id=null,member_id=null,status='new',duplicate_submission=true,match_type='ambiguous' where id=receipt_id;
  if cat='membership' then
   perform pg_advisory_xact_lock(hashtextextended('oasis_member_number',0));num:=oasis_private.allocate_ordinary_member_number();
   update public.submissions set registration_number=num where id=receipt_id;
   code:=oasis_private.display_member_number(num);
  end if;
  return jsonb_build_object('receipt',receipt_id,'code',code,'kind',cat,'review_pending',true);
 end if;
 canonical:=(candidate->>'sid')::uuid;
 if cat='membership' then
  perform pg_advisory_xact_lock(hashtextextended('oasis_member_number',0));num:=oasis_private.allocate_ordinary_member_number();
  update public.submissions set registration_number=num,attendance_identity_id=canonical where id=receipt_id;
  code:=oasis_private.display_member_number(num);
 elsif cat='event' then
  update public.submissions set attendance_identity_id=canonical,member_id=(candidate->>'mid')::uuid where id=receipt_id;
  return jsonb_build_object('receipt',receipt_id,'kind','event');
 elsif cat='visitor' then
  if canonical is not null then
   select * into parent from public.submissions s where s.id=canonical for update;
   num:=parent.registration_number;
   if num is null then num:=nextval('oasis_private.visitor_registration_seq'::regclass);update public.submissions set registration_number=num where id=canonical;end if;
   -- Keep the full form as its own receipt; it can be claimed only with the
   -- verified email entered on this form. Never overwrite the canonical contact.
   update public.submissions set attendance_identity_id=canonical where id=receipt_id;
  else
   -- Existing member with no visitor history: keep the form pending staff review
   -- instead of creating a second permanent visitor identity.
   update public.submissions set duplicate_submission=true,match_type='ambiguous' where id=receipt_id;
   return jsonb_build_object('receipt',receipt_id,'code',null,'kind',cat,'review_pending',true);
  end if;
  code:=oasis_private.visitor_code(num);
 else raise exception 'Registration form configuration changed';end if;
 return jsonb_build_object('receipt',receipt_id,'code',code,'kind',cat);
end $function$;

-- The externally callable wrapper must verify the active Full Access workspace and authenticator.
create or replace function oasis_private.require_number_owner() returns uuid
language plpgsql security invoker set search_path to '' as $$
declare u uuid:=auth.uid(); sid text:=auth.jwt()->>'session_id';
begin
 if u is null or oasis_private.my_role() is distinct from 'owner' or auth.jwt()->>'aal' is distinct from 'aal2' or not oasis_private.mfa_ok()
 or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null and not coalesce(is_anonymous,false))
 or sid is null or not exists(select 1 from auth.sessions where id::text=sid and user_id=u and (not_after is null or not_after>now()))
 then raise exception 'Full Access with a verified authenticator and active session required' using errcode='42501';end if;
 return u;
end $$;
revoke all on function oasis_private.require_number_owner() from public,anon,authenticated,service_role;

-- This private helper is only callable by the database owner and the authorised definer wrapper.
-- Only membership_number is explicitly changed. Existing member IDs are immutable.
create or replace function oasis_private.update_member_number_only(mid uuid,old_no bigint,new_no bigint) returns void
language plpgsql security invoker set search_path to '' as $$
begin
 perform set_config('oasis.authorized_number_change',mid::text||':'||old_no::text||':'||new_no::text,true);
 update public.members set membership_number=new_no where id=mid and membership_number=old_no;
 if not found then raise exception 'Membership record changed — refresh and try again';end if;
 perform set_config('oasis.authorized_number_change','',true);
end $$;
revoke all on function oasis_private.update_member_number_only(uuid,bigint,bigint) from public,anon,authenticated,service_role;

create or replace function oasis_private.record_number_change(mid uuid,actor uuid,old_no bigint,new_no bigint,why text,operation text) returns void
language sql security invoker set search_path to '' as $$
 insert into public.member_change_history(member_id,actor_id,action,changes)
 values(mid,actor,'updated',jsonb_build_object(
 'membership_number',jsonb_build_object('before',old_no,'after',new_no),
 'membership_number_reason',jsonb_build_object('before',null,'after',why),
 'membership_number_operation',jsonb_build_object('before',null,'after',operation)))
$$;
revoke all on function oasis_private.record_number_change(uuid,uuid,bigint,bigint,text,text) from public,anon,authenticated,service_role;

create or replace function oasis_private.apply_member_number_action(a text,p jsonb,actor uuid) returns jsonb
language plpgsql security invoker set search_path to '' as $$
declare mid uuid; expected bigint; target bigint; expected_other uuid; expected_other_number bigint; replacement bigint;
 source public.members%rowtype; other public.members%rowtype; temp_no bigint:=9223372036854775807;
 why text:=trim(coalesce(p->>'reason','')); new_target bigint; out jsonb;
begin
 if jsonb_typeof(p) is distinct from 'object' or octet_length(p::text)>3000 or a not in ('reassign','swap','replace','reserve','release') or a is null then raise exception 'Invalid numbering request';end if;
 if length(why) not between 5 and 250 then raise exception 'Enter a reason of 5–250 characters';end if;
 -- Serialises numbering with registration and ensures revisions are atomic.
 perform pg_advisory_xact_lock(hashtextextended('oasis_member_number',0));
 if a in ('reserve','release') then
  target:=(p->>'number')::bigint;
  if target is null or target not between 1 and 999999999999999 then raise exception 'Choose a valid membership number';end if;
  if a='reserve' then
   if exists(select 1 from oasis_private.member_number_reservations where number=target) then raise exception 'That number is already reserved';end if;
   if exists(select 1 from public.members where membership_number=target) then raise exception 'Move the current holder to another number before reserving this slot';end if;
   if oasis_private.number_pending_registration(target) then raise exception 'That number is held by a pending registration';end if;
   insert into oasis_private.member_number_reservations(number,reason,reserved_by) values(target,why,actor);
  else
   if target<=10 then raise exception 'OWBC-01 through OWBC-10 are permanently reserved for leadership';end if;
   delete from oasis_private.member_number_reservations where number=target;
   if not found then raise exception 'That number is not reserved';end if;
  end if;
  insert into oasis_private.ops_audit(actor,object_type,row_key,action) values(actor,'member_number_reservations',target::text,upper(a)||': '||why);
  return jsonb_build_object('action',a,'number',target,'next_number',oasis_private.next_ordinary_number_preview());
 end if;
 mid:=(p->>'member_id')::uuid; expected:=(p->>'expected_number')::bigint;
 target:=(p->>'target_number')::bigint;
 if target is null or target not between 1 and 999999999999999 then raise exception 'Choose a valid membership number';end if;
 select * into source from public.members where id=mid for update;
 if not found or expected is null or source.membership_number is distinct from expected then raise exception 'Membership record changed — refresh and try again';end if;
 if target=expected then raise exception 'This member already has that number';end if;
 if oasis_private.number_pending_registration(target) then raise exception 'Target number belongs to a pending registration';end if;
 if a='reassign' then
  if exists(select 1 from public.members where membership_number=target) then raise exception 'That number is occupied. Choose Swap or Move and replace';end if;
  perform oasis_private.update_member_number_only(mid,expected,target);
  perform oasis_private.record_number_change(mid,actor,expected,target,why,a);
  return jsonb_build_object('action',a,'name',source.full_name,'previous_number',expected,'membership_number',target,'changes',jsonb_build_array(jsonb_build_object('name',source.full_name,'before',expected,'after',target)),'next_number',oasis_private.next_ordinary_number_preview());
 end if;
 expected_other:=(p->>'other_member_id')::uuid;
 expected_other_number:=(p->>'other_expected_number')::bigint;
 select * into other from public.members where membership_number=target for update;
 if not found or other.id is distinct from expected_other or expected_other_number is distinct from target or other.id=mid then raise exception 'Target holder changed — refresh and review before proceeding';end if;
 if a='swap' then
  if oasis_private.number_pending_registration(expected) then raise exception 'Current number is held by a pending registration';end if;
  -- Unique membership-number index remains intact. The temporary value is visible only inside this transaction.
  while exists(select 1 from public.members where membership_number=temp_no) loop temp_no:=temp_no-1;end loop;
  perform oasis_private.update_member_number_only(mid,expected,temp_no);
  perform oasis_private.update_member_number_only(other.id,target,expected);
  perform oasis_private.update_member_number_only(mid,temp_no,target);
  new_target:=expected;
 else
  replacement:=(p->>'replacement_number')::bigint;
  if replacement is null or replacement not between 1 and 999999999999999 or replacement in (expected,target) then raise exception 'Choose a different, unused replacement number for the current holder';end if;
  if exists(select 1 from public.members where membership_number=replacement) or oasis_private.number_pending_registration(replacement) then raise exception 'Replacement number is not available';end if;
  perform oasis_private.update_member_number_only(other.id,target,replacement);
  perform oasis_private.update_member_number_only(mid,expected,target);
  new_target:=replacement;
 end if;
 perform oasis_private.record_number_change(mid,actor,expected,target,why,a);
 perform oasis_private.record_number_change(other.id,actor,target,new_target,why,a);
 out:=jsonb_build_object('action',a,'name',source.full_name,'previous_number',expected,'membership_number',target,'changes',jsonb_build_array(jsonb_build_object('name',source.full_name,'before',expected,'after',target),jsonb_build_object('name',other.full_name,'before',target,'after',new_target)),'next_number',oasis_private.next_ordinary_number_preview());
 return out;
end $$;
revoke all on function oasis_private.apply_member_number_action(text,jsonb,uuid) from public,anon,authenticated,service_role;

create or replace function oasis_private.manage_member_numbers(a text,p jsonb) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare actor uuid:=oasis_private.require_number_owner();
begin
 return oasis_private.apply_member_number_action(a,p,actor);
end $$;
revoke all on function oasis_private.manage_member_numbers(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function oasis_private.manage_member_numbers(text,jsonb) to authenticated;

create or replace function public.oasis_manage_member_numbers(action text,payload jsonb) returns jsonb
language sql security invoker set search_path to '' as $$select oasis_private.manage_member_numbers(action,payload)$$;
revoke all on function public.oasis_manage_member_numbers(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.oasis_manage_member_numbers(text,jsonb) to authenticated;

-- Preserve the former single-number endpoint for cached admin clients.
create or replace function oasis_private.change_member_number(p_member uuid,p_expected bigint,p_new bigint,p_reason text) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare actor uuid:=oasis_private.require_number_owner();
begin
 return oasis_private.apply_member_number_action('reassign',jsonb_build_object('member_id',p_member,'expected_number',p_expected,'target_number',p_new,'reason',p_reason),actor);
end $$;

create or replace function oasis_private.member_number_options() returns jsonb
language plpgsql security definer set search_path to '' as $$
declare actor uuid:=oasis_private.require_number_owner();
begin
 return jsonb_build_object(
 'available_reserved',coalesce((select jsonb_agg(r.number order by r.number) from oasis_private.member_number_reservations r where not exists(select 1 from public.members where membership_number=r.number) and not oasis_private.number_pending_registration(r.number)),'[]'::jsonb),
 'reserved',coalesce((select jsonb_agg(jsonb_build_object('number',r.number,'reason',r.reason,'assigned',exists(select 1 from public.members where membership_number=r.number)) order by r.number) from oasis_private.member_number_reservations r),'[]'::jsonb),
 'pending',coalesce((select jsonb_agg(distinct registration_number) from public.submissions where category='membership' and registration_number is not null and member_id is null and status in ('new','reviewed')),'[]'::jsonb),
 'next_number',oasis_private.next_ordinary_number_preview());
end $$;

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
 'oasis_private.leadership_care','oasis_private.leadership_care_assignments','oasis_private.leadership_documents','oasis_private.leadership_document_grants','oasis_private.library_publications','oasis_private.library_reading','oasis_private.library_settings','oasis_private.devotionals','oasis_private.devotional_reading','oasis_private.devotional_preferences','oasis_private.devotional_settings','oasis_private.devotional_activity','oasis_private.assigned_discipleship','oasis_private.member_number_reservations'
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
end; $function$;

