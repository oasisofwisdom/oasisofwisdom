CREATE OR REPLACE FUNCTION oasis_private.assign_member_number() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $function$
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
   if reserved is not null and (reserved<=10 or exists(select 1 from public.members where membership_number=reserved)) then reserved:=null;end if;
  end if;
  new.membership_number:=coalesce(reserved,nextval('oasis_private.member_number_seq'::regclass));
 else
  if auth.uid() is not null and (oasis_private.my_role() is distinct from 'owner' or not exists(select 1 from oasis_private.ops_recovery r where r.object_type='members' and r.row_key=new.id::text and r.restored_at is null and r.data->>'membership_number'=new.membership_number::text)) then raise exception 'Membership numbers are assigned automatically';end if;
  if new.membership_number<=10 then raise exception 'OWBC-01 through OWBC-10 are reserved for leadership. Restore the record with a new ordinary membership number.';end if;
  select last_value into last_assigned from oasis_private.member_number_seq;
  if new.membership_number>last_assigned then perform setval('oasis_private.member_number_seq'::regclass,new.membership_number,true);end if;
 end if;
 return new;
end $function$;
CREATE OR REPLACE FUNCTION oasis_private.change_member_number(p_member uuid,p_expected bigint,p_new bigint,p_reason text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $function$
declare old_no bigint; previous_last bigint; u uuid:=auth.uid(); nm text;
begin
 if u is null or oasis_private.my_role() is distinct from 'owner' or auth.jwt()->>'aal' is distinct from 'aal2' or not oasis_private.mfa_ok() or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null and not coalesce(is_anonymous,false)) then raise exception 'Full access with verified authenticator required' using errcode='42501';end if;
 if p_new is null or p_new<1 or p_reason is null or length(trim(p_reason)) not between 5 and 250 then raise exception 'Choose a valid number and enter a reason';end if;
 perform pg_advisory_xact_lock(hashtextextended('oasis_member_number',0));
 select membership_number,full_name into old_no,nm from public.members where id=p_member for update;
 if not found or old_no is distinct from p_expected then raise exception 'Member record changed; refresh and review before retrying';end if;
 if p_new=old_no then raise exception 'This member already has that number';end if;
 if exists(select 1 from public.members where membership_number=p_new) then raise exception 'That number is already assigned';end if;
 select last_value into previous_last from oasis_private.member_number_seq;
 if p_new>10 and p_new<>previous_last+1 then raise exception 'Choose an unused leadership number (01–10) or the next ordinary number (%)',previous_last+1;end if;
 if exists(select 1 from public.submissions where category='membership' and registration_number=p_new and member_id is null and status in ('new','reviewed')) then raise exception 'That number has a pending registration reservation';end if;
 perform set_config('oasis.authorized_number_change',p_member::text||':'||old_no::text||':'||p_new::text,true);
 update public.members set membership_number=p_new where id=p_member;
 perform set_config('oasis.authorized_number_change','',true);
 insert into public.member_change_history(member_id,actor_id,action,changes) values(p_member,u,'updated',jsonb_build_object('membership_number',jsonb_build_object('before',old_no,'after',p_new),'membership_number_reason',jsonb_build_object('before',null,'after',trim(p_reason))));
 if p_new>previous_last then perform setval('oasis_private.member_number_seq'::regclass,p_new,true);end if;
 return jsonb_build_object('name',nm,'previous_number',old_no,'membership_number',p_new);
end $function$;
REVOKE ALL ON FUNCTION oasis_private.change_member_number(uuid,bigint,bigint,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION oasis_private.change_member_number(uuid,bigint,bigint,text) TO authenticated;
CREATE OR REPLACE FUNCTION public.oasis_change_member_number(p_member uuid,p_expected bigint,p_new bigint,p_reason text) RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path TO '' AS $function$ SELECT oasis_private.change_member_number(p_member,p_expected,p_new,p_reason) $function$;
REVOKE ALL ON FUNCTION public.oasis_change_member_number(uuid,bigint,bigint,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.oasis_change_member_number(uuid,bigint,bigint,text) TO authenticated;

CREATE OR REPLACE FUNCTION oasis_private.assign_member_number() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $function$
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
   if reserved is not null and (reserved<=10 or exists(select 1 from public.members where membership_number=reserved)) then reserved:=null;end if;
  end if;
  new.membership_number:=coalesce(reserved,nextval('oasis_private.member_number_seq'::regclass));
 else
  if auth.uid() is not null and (oasis_private.my_role() is distinct from 'owner' or not exists(select 1 from oasis_private.ops_recovery r where r.object_type='members' and r.row_key=new.id::text and r.restored_at is null and r.data->>'membership_number'=new.membership_number::text)) then raise exception 'Membership numbers are assigned automatically';end if;
  if new.membership_number<=10 and not exists(select 1 from oasis_private.ops_recovery r where r.object_type='members' and r.row_key=new.id::text and r.restored_at is null and r.data->>'membership_number'=new.membership_number::text) then raise exception 'OWBC-01 through OWBC-10 are reserved for leadership';end if;
  select last_value into last_assigned from oasis_private.member_number_seq;
  if new.membership_number>last_assigned then perform setval('oasis_private.member_number_seq'::regclass,new.membership_number,true);end if;
 end if;
 return new;
end $function$;
ALTER TABLE oasis_private.app_daily_metrics DROP CONSTRAINT app_daily_metrics_event_check;
ALTER TABLE oasis_private.app_daily_metrics ADD CONSTRAINT app_daily_metrics_event_check CHECK(event in ('launch','home','media','grow','events','profile','search','notes','bible','calendar','resume','js_error','prayer_room','prophetic_prayer','prophecy','digital_library','devotional','downloads','discipleship','reading_plan','church_news','help_centre','checkin','notifications','staff_tools','staff_attendance','staff_programmes','staff_sms','staff_communications','staff_department','assigned_discipleship'));
CREATE OR REPLACE FUNCTION oasis_private.app_metric_dispatch(a text,p jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $function$
declare d date:=(now() at time zone 'Africa/Lagos')::date;cl text:=p->>'client';ver text:=p->>'version';ev text:=p->>'event';f date;t date;
begin
 if jsonb_typeof(p) is distinct from 'object' or octet_length(p::text)>500 then raise exception 'Invalid request';end if;
 if a='record' then
  if cl not in ('android','ios','pwa') or ver is null or ver!~'^1[.]9[.][0-9]{1,2}$' or ev not in ('launch','home','media','grow','events','profile','search','notes','bible','calendar','resume','js_error','prayer_room','prophetic_prayer','prophecy','digital_library','devotional','downloads','discipleship','reading_plan','church_news','help_centre','checkin','notifications','staff_tools','staff_attendance','staff_programmes','staff_sms','staff_communications','staff_department','assigned_discipleship') or cl is null or ev is null then raise exception 'Invalid metric';end if;
  insert into oasis_private.app_daily_metrics(day,client,version,event) values(d,cl,ver,ev) on conflict(day,client,version,event) do update set total=least(oasis_private.app_daily_metrics.total+1,100000);
  return '{"ok":true}';
 elsif a='report' then
  if auth.uid() is null or oasis_private.my_role() is distinct from 'owner' or not oasis_private.mfa_ok() then raise exception 'Full access administrator required' using errcode='42501';end if;
  f:=greatest(d-89,coalesce((p->>'from')::date,d-29));t:=least(d,coalesce((p->>'to')::date,d));
  return coalesce((select jsonb_agg(to_jsonb(j) order by j.client,j.event) from (select client,event,sum(total) total from oasis_private.app_daily_metrics where day between f and t group by client,event)j),'[]'::jsonb);
 end if;raise exception 'Unknown analytics action';
end $function$;
CREATE OR REPLACE FUNCTION oasis_private.member_number_options() RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $function$
declare u uuid:=auth.uid();
begin
 if u is null or oasis_private.my_role() is distinct from 'owner' or auth.jwt()->>'aal' is distinct from 'aal2' or not oasis_private.mfa_ok() or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null and not coalesce(is_anonymous,false)) then raise exception 'Full access with verified authenticator required' using errcode='42501';end if;
 return jsonb_build_object('available_reserved',coalesce((select jsonb_agg(n order by n) from generate_series(1,10) n where not exists(select 1 from public.members where membership_number=n)),'[]'::jsonb),'next_number',(select last_value+1 from oasis_private.member_number_seq));
end $function$;
REVOKE ALL ON FUNCTION oasis_private.member_number_options() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION oasis_private.member_number_options() TO authenticated;
CREATE OR REPLACE FUNCTION public.oasis_member_number_options() RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path TO '' AS $function$ SELECT oasis_private.member_number_options() $function$;
REVOKE ALL ON FUNCTION public.oasis_member_number_options() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.oasis_member_number_options() TO authenticated;
