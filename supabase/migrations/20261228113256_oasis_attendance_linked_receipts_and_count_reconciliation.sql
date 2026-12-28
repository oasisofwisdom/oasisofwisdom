CREATE OR REPLACE FUNCTION oasis_private.claim_registration(p_receipt uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); verified text; s public.submissions%rowtype; refs jsonb;
begin
 if u is null or not oasis_private.mfa_ok() then raise exception 'Verified sign-in required' using errcode='42501';end if;
 select lower(trim(email)) into verified from auth.users where id=u and email_confirmed_at is not null and not coalesce(is_anonymous,false);
 if verified is null or verified='' then raise exception 'Verified sign-in required' using errcode='42501';end if;
 if p_receipt is not null then
  select * into s from public.submissions x where x.id=p_receipt and x.registration_number is not null and lower(trim(x.data->>'email'))=verified and (x.registration_claimed_by is null or x.registration_claimed_by=u) for update;
  if not found then raise exception 'Registration could not be linked. Sign in using the email on your form, or contact the church.' using errcode='42501';end if;
  if s.registration_claimed_by is null then
   update public.submissions set registration_claimed_by=u where id=s.id;
   perform oasis_private.connect_notice('intake-account:'||u,u,null,'account','Your Oasis registration is linked','Welcome to My Oasis. Your registration has been connected to your verified account. Staff will review your membership details; your permanent membership card will appear after approval.');
  end if;
  update public.submissions f set registration_claimed_by=u where f.attendance_identity_id=s.id and f.category='visitor' and lower(trim(f.data->>'email'))=verified and f.registration_claimed_by is null;
 end if;
 select coalesce(jsonb_agg(jsonb_build_object('code',case when x.category='visitor' then 'OWBC-V-'||lpad(x.registration_number::text,greatest(3,length(x.registration_number::text)),'0') else oasis_private.display_member_number(x.registration_number) end,'kind',x.category,'created_at',x.created_at) order by x.created_at desc),'[]'::jsonb) into refs from public.submissions x where x.registration_claimed_by=u and x.registration_number is not null and lower(trim(x.data->>'email'))=verified;
 return jsonb_build_object('references',refs,'prefill',case when s.id is not null then jsonb_build_object('name',s.data->>'full_name','phone',s.data->>'phone','intent',case when s.category='visitor' then 'guest' else 'member' end) else null end);
end $function$
;
create or replace function oasis_private.reconcile_guest_attendance(mid uuid) returns integer language plpgsql security definer set search_path='' as $$
declare m public.members%rowtype; g record; dest oasis_private.ops_participants%rowtype; target_user uuid; n integer:=0; other_count int;
begin
 select * into m from public.members where id=mid;if not found then return 0;end if;
 perform pg_advisory_xact_lock(hashtextextended('attendance-member:'||mid::text,0));
 select a.user_id into target_user from oasis_private.portal_accounts a where a.member_id=mid and a.state='approved' order by a.user_id limit 1;
 for g in
  select t.* from oasis_private.ops_participants t join public.submissions s on s.id=t.guest_submission_id
  where t.member_id is null and t.attendance_superseded_by is null and t.attended_at is not null and t.user_id is null
  and (s.member_id is null or s.member_id=mid)
  and not exists(select 1 from public.submissions other where other.attendance_identity_id=s.id and other.member_id is not null and other.member_id<>mid and other.status in ('reviewed','merged'))
  and (s.member_id=mid and s.status in ('reviewed','merged') or
    (s.member_id is null or s.member_id=mid) and oasis_private.unique_attendance_member(s.data->>'full_name',s.data->>'phone',s.data->>'email')=mid
    or exists(select 1 from public.submissions f where f.attendance_identity_id=s.id and f.member_id=mid and f.status in ('reviewed','merged')))
  order by t.programme_id,t.id for update of t
 loop
  select count(*) into other_count from oasis_private.ops_participants t where t.programme_id=g.programme_id and t.attendance_superseded_by is null and (t.member_id=mid or (target_user is not null and t.user_id=target_user));
  if other_count>1 then continue;end if;
  select * into dest from oasis_private.ops_participants t where t.programme_id=g.programme_id and t.attendance_superseded_by is null and (t.member_id=mid or (target_user is not null and t.user_id=target_user)) for update;
  if not found then
   update oasis_private.ops_participants set member_id=mid,display_name=m.full_name where id=g.id;
  elsif dest.member_id is not null and dest.member_id<>mid then continue;
  else
   update oasis_private.ops_participants set member_id=coalesce(member_id,mid),attended_at=case when attended_at is null then g.attended_at else least(attended_at,g.attended_at) end,
    attendance_method=case when attended_at is null then g.attendance_method else attendance_method end,
    attendance_entry_source=case when attended_at is null then g.attendance_entry_source else attendance_entry_source end where id=dest.id;
   update oasis_private.ops_participants set original_guest_attended_at=attended_at,attended_at=null,attendance_superseded_by=dest.id where id=g.id;
  end if;
  n:=n+1;
 end loop;
 return n;
end $$;

CREATE OR REPLACE FUNCTION oasis_private.attendance_dispatch(a text, p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); r text; staff boolean; acct oasis_private.portal_accounts%rowtype; prog oasis_private.ops_programmes%rowtype; part oasis_private.ops_participants%rowtype; m public.members%rowtype; mid uuid; pid uuid; q text; n int; before_mark boolean; selected jsonb; x jsonb; allowed uuid[]:='{}'; results jsonb:='[]'; target_ids uuid[]:='{}'; target_user uuid; is_staff_action boolean; 
begin
 if u is null or not oasis_private.mfa_ok() or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null and not coalesce(is_anonymous,false)) then raise exception 'Sign in with your verified account' using errcode='42501';end if;
 if jsonb_typeof(p) is distinct from 'object' or octet_length(p::text)>10000 then raise exception 'Invalid attendance request';end if;
 r:=oasis_private.my_role();staff:=coalesce(r in ('owner','events','usher'),false);
 select * into acct from oasis_private.portal_accounts where user_id=u;
 if a in ('staff_sessions','staff_search','staff_checkin','staff_guest','staff_card','staff_stats','staff_start_now','staff_create','staff_close_test') and not staff then raise exception 'Attendance staff access required' using errcode='42501';end if;
 if a='staff_sessions' then
  perform oasis_private.sync_calendar_attendance();
  return coalesce((select jsonb_agg(to_jsonb(z) order by z.starts_at,z.title) from (select e.id,e.title,e.kind,e.starts_at,e.published,e.checkin_open,e.attendance_complete,e.checkin_code,e.attendance_test,e.start_time_confirmed,e.calendar_event_slug,e.ends_at,e.attendance_unit_slug,oasis_private.attendance_deadline(e) as checkin_deadline,(oasis_private.attendance_is_open(e)) as active,(select count(*) from oasis_private.ops_participants t where t.programme_id=e.id and t.attended_at is not null) as attended from oasis_private.ops_programmes e where not e.archived and (not e.attendance_test or r in ('owner','events')) and e.starts_at between now()-interval '365 days' and now()+interval '60 days' order by e.starts_at,e.title limit 2000) z),'[]');
 elsif a='staff_start_now' then
  if r not in ('owner','events') then raise exception 'Only an owner or programme administrator may open an untimed programme' using errcode='42501';end if;
  update oasis_private.ops_programmes e set starts_at=now(),start_time_confirmed=true,calendar_sync_locked=true,published=true,checkin_open=true where id=(p->>'programme_id')::uuid and not archived and not attendance_complete and not attendance_test and not start_time_confirmed and (starts_at at time zone 'Africa/Lagos')::date=(now() at time zone 'Africa/Lagos')::date returning * into prog;
  if not found then raise exception 'Only today’s untimed programmes can be opened now';end if;
  return jsonb_build_object('id',prog.id);
 elsif a='staff_create' then
  if r not in ('owner','events') then raise exception 'Only an owner or programme administrator may create a programme' using errcode='42501';end if;
  q:=trim(coalesce(p->>'title',''));if length(q) not between 2 and 200 then raise exception 'Enter a programme title';end if;
  perform pg_advisory_xact_lock(hashtextextended('oasis_calendar_attendance',0));
  if exists(select 1 from oasis_private.ops_programmes e where not archived and not attendance_test and lower(trim(e.title))=lower(q) and (e.starts_at at time zone 'Africa/Lagos')::date=(now() at time zone 'Africa/Lagos')::date) then raise exception 'This programme already exists today; choose it from the list';end if;
  insert into oasis_private.ops_programmes(title,kind,starts_at,description,published,registration_open,checkin_open,fee_copy) values(q,'event',now(),'Impromptu programme',true,false,true,'') returning * into prog;
  return jsonb_build_object('id',prog.id);
 elsif a='staff_close_test' then
  if r not in ('owner','events') then raise exception 'Only authorised programme administrators may close the trial' using errcode='42501';end if;
  update oasis_private.ops_programmes set checkin_open=false,archived=true where id=(p->>'programme_id')::uuid and attendance_test;
  if not found then raise exception 'Trial session not found';end if;return '{"ok":true}';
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
  return coalesce((select jsonb_agg(jsonb_build_object('id',e.id,'title',e.title,'starts_at',e.starts_at,'code',e.checkin_code) order by e.starts_at) from oasis_private.ops_programmes e where (e.published or (e.attendance_test and r in ('owner','events'))) and (not e.attendance_test or (r in ('owner','events') and (e.starts_at at time zone 'Africa/Lagos')::date=(now() at time zone 'Africa/Lagos')::date)) and oasis_private.attendance_is_open(e)),'[]');
 elsif a='portal_session_info' then
  if acct.user_id is null or acct.state='declined' then raise exception 'Request your My Oasis account first';end if;
  select * into prog from oasis_private.ops_programmes e where e.checkin_code=(p->>'code')::uuid and (e.published or (e.attendance_test and r in ('owner','events'))) and (not e.attendance_test or r in ('owner','events')) and not e.archived;
  if not found then return jsonb_build_object('message','This attendance QR is not available.');end if;
  return jsonb_build_object('message',case when not prog.start_time_confirmed then 'The start time has not been confirmed. Ask an usher.' when prog.attendance_complete or not prog.checkin_open then 'Attendance is closed for '||prog.title||'.' when now()<prog.starts_at-interval '1 hour' then 'Check-in for '||prog.title||' opens '||to_char((prog.starts_at-interval '1 hour') at time zone 'Africa/Lagos','FMDD Mon YYYY, HH12:MI AM')||' WAT.' when now()>oasis_private.attendance_deadline(prog) then 'Self check-in has ended for '||prog.title||'. Ask an usher.' else 'Check-in is open.' end);
 elsif a='staff_stats' then
  pid:=(p->>'programme_id')::uuid;
  if not exists(select 1 from oasis_private.ops_programmes e where e.id=pid and (not e.attendance_test or r in ('owner','events'))) then raise exception 'Session not available' using errcode='42501';end if;
  return jsonb_build_object('registered',(select count(*) from oasis_private.ops_participants where programme_id=pid and attendance_superseded_by is null),'attended',(select count(*) from oasis_private.ops_participants where programme_id=pid and attended_at is not null),'members',(select count(*) from oasis_private.ops_participants where programme_id=pid and attended_at is not null and member_id is not null),'unlinked',(select count(*) from oasis_private.ops_participants where programme_id=pid and attended_at is not null and member_id is null),'groups',coalesce((select jsonb_object_agg(g,c) from (select coalesce(nullif(n.details->>'member_group',''),'Unclassified') g,count(*) c from oasis_private.ops_participants t join public.members n on n.id=t.member_id where t.programme_id=pid and t.attended_at is not null group by 1) z),'{}'));
 elsif a not in ('staff_checkin','staff_guest','portal_checkin') then raise exception 'Unknown attendance action';end if;
 is_staff_action:=a<>'portal_checkin';
 if is_staff_action then
  select * into prog from oasis_private.ops_programmes e where e.id=(p->>'programme_id')::uuid and not e.archived for update;
 else
  if acct.user_id is null or acct.state='declined' then raise exception 'Request your My Oasis account first';end if;
  select * into prog from oasis_private.ops_programmes e where e.checkin_code=(p->>'code')::uuid and (e.published or (e.attendance_test and r in ('owner','events'))) and not e.archived for update;
 end if;
 if prog.id is null or (prog.attendance_test and not coalesce(r in ('owner','events'),false)) then raise exception 'Attendance session not available';end if;
 if prog.attendance_test and (prog.starts_at at time zone 'Africa/Lagos')::date<>(now() at time zone 'Africa/Lagos')::date then raise exception 'Today’s attendance trial has ended';end if;
 if not prog.start_time_confirmed then raise exception 'Start time not confirmed. Ask a programme administrator to open attendance.';end if;
 if prog.attendance_complete or not prog.checkin_open then raise exception 'Attendance has been closed for %. Ask a programme administrator.',prog.title;end if;
 if now()<prog.starts_at-interval '1 hour' then raise exception 'Check-in for % opens % WAT.',prog.title,to_char((prog.starts_at-interval '1 hour') at time zone 'Africa/Lagos','FMDD Mon YYYY, HH12:MI AM');end if;
 if now()>(case when is_staff_action and not prog.attendance_schedule_managed then prog.starts_at+interval '24 hours' else oasis_private.attendance_deadline(prog) end) then raise exception 'Check-in for % has ended. Ask a programme administrator.',prog.title;end if;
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
end $function$

;



