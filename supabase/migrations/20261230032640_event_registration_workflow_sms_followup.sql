-- Separate event approval from administrative follow-up. Existing responses and attendance remain intact.
alter table public.submissions add column if not exists event_programme_id uuid references oasis_private.ops_programmes(id) on delete set null;
alter table public.submissions add column if not exists event_participant_id uuid references oasis_private.ops_participants(id) on delete set null;
alter table public.submissions add column if not exists event_decision text check(event_decision in ('approved','declined'));
alter table public.submissions add column if not exists event_decided_at timestamptz;
alter table oasis_private.ops_participants add column if not exists event_registration_no bigint unique;
create sequence if not exists oasis_private.event_registration_number_seq;
revoke all on sequence oasis_private.event_registration_number_seq from public,anon,authenticated;
create index if not exists submissions_event_programme_idx on public.submissions(event_programme_id) where form_slug='event-registration';
create index if not exists submissions_event_participant_idx on public.submissions(event_participant_id) where event_participant_id is not null;

-- Preserve the original review/merge semantics and follow-up history.
create or replace function oasis_private.record_response_followup(p_id uuid,p_state text,p_channel text,p_note text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare s public.submissions%rowtype; r text:=oasis_private.my_role();
begin
 if auth.uid() is null or r is null then raise exception 'Staff access required' using errcode='42501'; end if;
 select * into s from public.submissions where id=p_id for update;
 if not found or not (oasis_private.can_manage(s.category) or (r='forms' and s.category in ('membership','visitor','event','feedback')) or (r in ('membership','records') and s.category in ('membership','visitor','feedback'))) then raise exception 'Response unavailable' using errcode='42501'; end if;
 if s.category in ('prayer','testimony') then raise exception 'Use the existing pastoral care workflow for confidential matters'; end if;
 if p_state is null or p_state not in ('new','in_progress','responded','resolved') or p_channel is null or p_channel not in ('none','email','phone','whatsapp','sms','my_oasis') or length(coalesce(p_note,''))>1000 then raise exception 'Invalid follow-up'; end if;
 if p_channel<>'none' and s.category='visitor' and s.data->>'follow_up' is distinct from 'Yes' then raise exception 'This visitor has not requested follow-up';end if;
 if jsonb_array_length(coalesce(s.followup_log,'[]'::jsonb))>=200 then raise exception 'Follow-up history limit reached';end if;
 update public.submissions set followup_state=p_state,
 status=case when status='new' and p_state<>'new' then 'reviewed' else status end,
 reviewed_at=case when status='new' and p_state<>'new' then coalesce(reviewed_at,now()) else reviewed_at end,
 followup_log=coalesce(s.followup_log,'[]'::jsonb)||jsonb_build_array(jsonb_build_object('at',now(),'actor',auth.uid(),'state',p_state,'channel',p_channel,'note',trim(coalesce(p_note,'')))) where id=p_id;
 return jsonb_build_object('ok',true);
end $$;
-- Historical resolved responses should not be presented as unreviewed. Do not infer approval or payment.
update public.submissions set status='reviewed',reviewed_at=coalesce(reviewed_at,now())
 where status='new' and followup_state in ('in_progress','responded','resolved') and category not in ('prayer','testimony');

-- Match only an approved, verified portal identity using name, telephone and email.
create or replace function oasis_private.event_registration_account(s public.submissions)
returns uuid language sql stable security definer set search_path='' as $$
 select case when count(*)=1 then (array_agg(a.user_id))[1] end
 from oasis_private.portal_accounts a join auth.users u on u.id=a.user_id
 left join public.members m on m.id=a.member_id
 where a.state='approved' and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)
 and nullif(trim(s.data->>'email'),'') is not null and lower(trim(u.email))=lower(trim(s.data->>'email'))
 and length(public.normalize_phone(s.data->>'phone'))>=7
 and public.normalize_phone(s.data->>'phone') in (public.normalize_phone(a.call_phone),m.normalized_phone)
 and oasis_private.member_name_key(s.data->>'full_name')=oasis_private.member_name_key(coalesce(m.full_name,a.display_name))
 and (s.member_id is null or a.member_id=s.member_id)
 and coalesce(s.match_type,'')<>'ambiguous'
$$;
revoke all on function oasis_private.event_registration_account(public.submissions) from public,anon,authenticated;

create or replace function oasis_private.event_registration_receipt(p_receipt uuid)
returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce((select jsonb_build_object('state',coalesce(s.event_decision,'pending'),
  'event',coalesce(p.title,s.data->>'event','Programme'),
  'starts_at',p.starts_at,'payment_status',case when s.event_decision='approved' then t.payment_status end,
  'registration_number',case when s.event_decision='approved' and t.event_registration_no is not null then 'OWBC-E-'||t.event_registration_no::text end,
  'pass_code',case when s.event_decision='approved' and not p.archived and not p.attendance_complete and t.attendance_superseded_by is null and t.user_id is null and t.member_id is null then t.pass_code end)
 from public.submissions s left join oasis_private.ops_programmes p on p.id=s.event_programme_id
 left join oasis_private.ops_participants t on t.id=s.event_participant_id and t.programme_id=p.id
 where s.id=p_receipt and s.form_slug='event-registration' and s.category='event' and s.status<>'archived'),'{"state":"unavailable"}'::jsonb)
$$;
revoke all on function oasis_private.event_registration_receipt(uuid) from public,anon,authenticated;
grant execute on function oasis_private.event_registration_receipt(uuid) to anon,authenticated;
create or replace function public.oasis_event_registration_receipt(p_receipt uuid)
returns jsonb language sql stable security invoker set search_path='' as $$select oasis_private.event_registration_receipt(p_receipt)$$;
revoke all on function public.oasis_event_registration_receipt(uuid) from public;
grant execute on function public.oasis_event_registration_receipt(uuid) to anon,authenticated;

create or replace function oasis_private.event_registration_staff(p_action text,p_receipt uuid default null,p_programme uuid default null,p_decision text default null,p_payment text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare s public.submissions%rowtype; pg oasis_private.ops_programmes%rowtype; t oasis_private.ops_participants%rowtype;
 uid uuid; mid uuid; recipient uuid; num bigint; enabled boolean; notice_count int:=0; candidate_count int; result jsonb; notice_title text; msg text;
begin
 if auth.uid() is null or coalesce(oasis_private.my_role(),'') not in ('owner','events') then raise exception 'Programme administrator required' using errcode='42501';end if;
 if p_action='inspect' then
  select * into s from public.submissions where id=p_receipt and form_slug='event-registration' and category='event';
  if not found then raise exception 'Event registration not found';end if;
  return jsonb_build_object('state',coalesce(s.event_decision,'pending'),'programme_id',s.event_programme_id,'receipt',oasis_private.event_registration_receipt(s.id),'staff_pass',(select pt.pass_code from oasis_private.ops_participants pt where pt.id=s.event_participant_id and pt.attendance_superseded_by is null),
   'programmes',coalesce((select jsonb_agg(to_jsonb(q) order by q.matches desc,q.starts_at desc) from
     (select id,title,starts_at,fee_copy,(lower(trim(title))=lower(trim(s.data->>'event'))) as matches
      from oasis_private.ops_programmes where not archived and not attendance_test and start_time_confirmed
      and (lower(trim(title))=lower(trim(s.data->>'event')) or starts_at>=now()-interval '1 day')
      order by (lower(trim(title))=lower(trim(s.data->>'event'))) desc,starts_at desc limit 250) q),'[]'));
 elsif p_action='programme' or p_action='remind' then
  select * into pg from oasis_private.ops_programmes where id=p_programme and not attendance_test;
  if not found then raise exception 'Programme not found';end if;
  if p_action='programme' then
   return coalesce((select jsonb_agg(to_jsonb(q) order by q.created_at desc) from
    (select sub.id,sub.data->>'full_name' name,sub.data->>'event' event,sub.created_at,coalesce(sub.event_decision,'pending') state,
      pt.event_registration_no registration_number,pt.payment_status
      from public.submissions sub left join oasis_private.ops_participants pt on pt.id=sub.event_participant_id
      where sub.form_slug='event-registration' and sub.category='event' and sub.status<>'archived'
      and (sub.event_programme_id=pg.id or (sub.event_programme_id is null and lower(trim(sub.data->>'event'))=lower(trim(pg.title))))
      order by sub.created_at desc limit 2000) q),'[]');
  end if;
  if pg.archived or pg.attendance_complete or pg.starts_at<=now() then raise exception 'Reminders are only available for upcoming programmes';end if;
  select email_enabled into enabled from oasis_private.connect_settings;
  for recipient in select distinct q.user_id from
   (select oasis_private.event_registration_account(sub) user_id from public.submissions sub where sub.form_slug='event-registration' and sub.event_programme_id=pg.id and sub.event_decision='approved' and sub.status<>'archived') q
   join oasis_private.portal_accounts a on a.user_id=q.user_id where oasis_private.manual_recipient_ok(a.user_id,a.member_id)
  loop
   if not exists(select 1 from oasis_private.connect_notices where key='event-reminder:'||pg.id::text||':'||recipient::text||':'||(now() at time zone 'Africa/Lagos')::date::text) then
    perform oasis_private.connect_notice('event-reminder:'||pg.id::text||':'||recipient::text||':'||(now() at time zone 'Africa/Lagos')::date::text,recipient,null,'registration','Programme reminder',left(pg.title||' starts '||to_char(pg.starts_at at time zone 'Africa/Lagos','DD Mon YYYY, HH24:MI')||' WAT. Please check your registration in My Oasis.',1600),coalesce(enabled,false));
    notice_count:=notice_count+1;
   end if;
  end loop;
  return jsonb_build_object('queued',notice_count);
 elsif p_action<>'decide' then raise exception 'Unknown registration action';end if;

 select * into s from public.submissions where id=p_receipt and form_slug='event-registration' and category='event' and status<>'archived' for update;
 if not found then raise exception 'Event registration not found';end if;
 if p_decision is null or p_decision not in ('approved','declined') then raise exception 'Choose approval or decline';end if;
 if s.event_decision is not null then raise exception 'Registration has already been decided; review its participant record instead';end if;
 if p_decision='approved' then
  perform pg_advisory_xact_lock(hashtextextended(p_programme::text,0));
  select * into pg from oasis_private.ops_programmes where id=p_programme and not archived and not attendance_test and start_time_confirmed and not attendance_complete for update;
  if not found then raise exception 'Select a valid, active programme with a confirmed start time';end if;
  if p_payment is null or p_payment not in ('not required','pending','paid','waived') then raise exception 'Choose the payment status';end if;
  if nullif(pg.fee_copy,'') is not null and p_payment='not required' then raise exception 'Select pending, paid or waived for this paid programme';end if;
  uid:=oasis_private.event_registration_account(s);
  if uid is not null then select a.member_id into mid from oasis_private.portal_accounts a where a.user_id=uid;
  elsif s.member_id is not null and coalesce(s.match_type,'')<>'ambiguous' then
   select m.id into mid from public.members m where m.id=s.member_id and oasis_private.member_name_key(m.full_name)=oasis_private.member_name_key(s.data->>'full_name')
   and length(public.normalize_phone(s.data->>'phone'))>=7 and m.normalized_phone=public.normalize_phone(s.data->>'phone') and lower(trim(m.email))=lower(trim(s.data->>'email'));
  end if;
  select count(*) into candidate_count from oasis_private.ops_participants z where z.programme_id=pg.id and z.attendance_superseded_by is null and
    ((uid is not null and z.user_id=uid) or (mid is not null and z.member_id=mid) or z.guest_submission_id=s.id);
  if candidate_count>1 then raise exception 'Multiple participant records match; reconcile the duplicate attendance before approval';end if;
  select * into t from oasis_private.ops_participants z where z.programme_id=pg.id and z.attendance_superseded_by is null and
    ((uid is not null and z.user_id=uid) or (mid is not null and z.member_id=mid) or z.guest_submission_id=s.id) limit 1 for update;
  if t.id is null and uid is null and mid is null then
   -- Match repeated guest submissions by all three details; never merge by name alone.
   select count(distinct z.id) into candidate_count from oasis_private.ops_participants z join public.submissions old on old.id=z.guest_submission_id
    where z.programme_id=pg.id and z.attendance_superseded_by is null and old.form_slug='event-registration'
    and old.data->>'full_name' is not null and lower(trim(old.data->>'full_name'))=lower(trim(s.data->>'full_name'))
    and length(public.normalize_phone(s.data->>'phone'))>=7 and public.normalize_phone(old.data->>'phone')=public.normalize_phone(s.data->>'phone')
    and nullif(trim(s.data->>'email'),'') is not null and lower(trim(old.data->>'email'))=lower(trim(s.data->>'email'));
   if candidate_count>1 then raise exception 'Multiple guest records match; reconcile before approval';end if;
   if candidate_count=1 then
    select z.* into t from oasis_private.ops_participants z join public.submissions old on old.id=z.guest_submission_id
    where z.programme_id=pg.id and z.attendance_superseded_by is null and old.form_slug='event-registration'
    and lower(trim(old.data->>'full_name'))=lower(trim(s.data->>'full_name'))
    and public.normalize_phone(old.data->>'phone')=public.normalize_phone(s.data->>'phone')
    and lower(trim(old.data->>'email'))=lower(trim(s.data->>'email')) limit 1 for update of z;
   end if;
  end if;
  if t.id is null then
   insert into oasis_private.ops_participants(programme_id,user_id,member_id,display_name,guest_submission_id,payment_status,event_registration_no)
   values(pg.id,uid,mid,trim(s.data->>'full_name'),case when uid is null and mid is null then s.id end,p_payment,nextval('oasis_private.event_registration_number_seq')) returning * into t;
  else
   -- Preserve existing attendance, certificate and payment; a reused record must be edited in Programme Management.
   update oasis_private.ops_participants set event_registration_no=coalesce(event_registration_no,nextval('oasis_private.event_registration_number_seq')) where id=t.id returning * into t;
  end if;
  update public.submissions set event_decision='approved',event_programme_id=pg.id,event_participant_id=t.id,event_decided_at=now(),
   status='reviewed',reviewed_at=coalesce(reviewed_at,now()) where id=s.id;
  notice_title:='Programme registration approved';msg:=pg.title||' registration confirmed. Your registration number is OWBC-E-'||t.event_registration_no||'. Open My Oasis for your pass and payment status.';
 else
  if p_programme is not null then select * into pg from oasis_private.ops_programmes where id=p_programme and not attendance_test; if not found then raise exception 'Programme not found';end if;end if;
  uid:=oasis_private.event_registration_account(s);
  update public.submissions set event_decision='declined',event_programme_id=pg.id,event_decided_at=now(),status='reviewed',reviewed_at=coalesce(reviewed_at,now()) where id=s.id;
  notice_title:='Programme registration update';msg:='Your registration for '||coalesce(pg.title,s.data->>'event','the programme')||' was not approved. Please contact the church for assistance.';
 end if;
 if uid is not null and exists(select 1 from oasis_private.portal_accounts a where a.user_id=uid and oasis_private.manual_recipient_ok(a.user_id,a.member_id)) then
  select email_enabled into enabled from oasis_private.connect_settings;
  perform oasis_private.connect_notice('event-decision:'||s.id::text,uid,null,'registration',notice_title,left(msg,1600),coalesce(enabled,false));
  notice_count:=1;
 end if;
 insert into oasis_private.ops_audit(actor,object_type,row_key,action) values(auth.uid(),'event registration',s.id::text,'Registration '||p_decision);
 return jsonb_build_object('receipt',oasis_private.event_registration_receipt(s.id),'staff_pass',(select pt.pass_code from oasis_private.ops_participants pt where pt.id=s.event_participant_id and pt.attendance_superseded_by is null),'queued',notice_count);
end $$;
revoke all on function oasis_private.event_registration_staff(text,uuid,uuid,text,text) from public,anon,authenticated;
grant execute on function oasis_private.event_registration_staff(text,uuid,uuid,text,text) to authenticated;
create or replace function public.oasis_event_registration_staff(p_action text,p_receipt uuid default null,p_programme uuid default null,p_decision text default null,p_payment text default null)
returns jsonb language sql security invoker set search_path='' as $$select oasis_private.event_registration_staff(p_action,p_receipt,p_programme,p_decision,p_payment)$$;
revoke all on function public.oasis_event_registration_staff(text,uuid,uuid,text,text) from public,anon;
grant execute on function public.oasis_event_registration_staff(text,uuid,uuid,text,text) to authenticated;
