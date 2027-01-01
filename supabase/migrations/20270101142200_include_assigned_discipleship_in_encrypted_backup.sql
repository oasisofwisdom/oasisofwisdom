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
 'oasis_private.leadership_care','oasis_private.leadership_care_assignments','oasis_private.leadership_documents','oasis_private.leadership_document_grants','oasis_private.library_publications','oasis_private.library_reading','oasis_private.library_settings','oasis_private.devotionals','oasis_private.devotional_reading','oasis_private.devotional_preferences','oasis_private.devotional_settings','oasis_private.devotional_activity','oasis_private.assigned_discipleship'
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