-- Preserve approved pass identity during subsequent visitor-to-member reconciliation.
CREATE OR REPLACE FUNCTION oasis_private.reconcile_guest_attendance(mid uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  and (oasis_private.attendance_verified_member(s.id)=mid or
    (s.member_id is null or s.member_id=mid) and not (s.match_type='ambiguous' and s.duplicate_submission and s.status='new') and oasis_private.unique_attendance_member(s.data->>'full_name',s.data->>'phone',s.data->>'email')=mid
    or exists(select 1 from public.submissions f where f.attendance_identity_id=s.id and f.member_id=mid and f.status in ('reviewed','merged')))
  order by t.programme_id,t.id for update of t
 loop
  select count(*) into other_count from oasis_private.ops_participants t where t.programme_id=g.programme_id and t.attendance_superseded_by is null and (t.member_id=mid or (target_user is not null and t.user_id=target_user));
  if other_count>1 then continue;end if;
  select * into dest from oasis_private.ops_participants t where t.programme_id=g.programme_id and t.attendance_superseded_by is null and (t.member_id=mid or (target_user is not null and t.user_id=target_user)) for update;
  if not found then
   update oasis_private.ops_participants set member_id=mid,display_name=m.full_name where id=g.id;
  elsif dest.member_id is not null and dest.member_id<>mid then continue;
  elsif g.event_registration_no is not null then
   -- If membership is confirmed later, retain the approved event pass instead
   -- of retiring it in favour of a check-in-only entry.
   if dest.event_registration_no is not null or (target_user is not null and dest.user_id is not null and target_user<>dest.user_id) then continue;end if;
   update oasis_private.ops_participants set original_guest_attended_at=coalesce(original_guest_attended_at,attended_at),
    attended_at=null,member_id=null,user_id=null,guest_submission_id=null,attendance_superseded_by=g.id where id=dest.id;
   update oasis_private.ops_participants set member_id=mid,user_id=coalesce(target_user,dest.user_id),display_name=m.full_name,
    attended_at=case when dest.attended_at is null then attended_at else least(attended_at,dest.attended_at) end,
    attendance_method=case when dest.attended_at is not null and dest.attended_at<attended_at then dest.attendance_method else attendance_method end,
    attendance_entry_source=case when dest.attended_at is not null and dest.attended_at<attended_at then dest.attendance_entry_source else attendance_entry_source end,
    payment_status=case when dest.payment_status='paid' then 'paid' when dest.payment_status='waived' and payment_status in ('pending','not required') then 'waived' else payment_status end,
    certificate=certificate or dest.certificate,feedback=coalesce(nullif(feedback,''),dest.feedback,'') where id=g.id;
   insert into oasis_private.ops_audit(actor,object_type,row_key,action) values(auth.uid(),'attendance',dest.id::text,'Verified membership reconciliation retained approved event pass '||g.id::text);
  else
   update oasis_private.ops_participants set member_id=coalesce(member_id,mid),attended_at=case when attended_at is null then g.attended_at else least(attended_at,g.attended_at) end,
    attendance_method=case when attended_at is null then g.attendance_method else attendance_method end,
    attendance_entry_source=case when attended_at is null then g.attendance_entry_source else attendance_entry_source end where id=dest.id;
   update oasis_private.ops_participants set original_guest_attended_at=attended_at,attended_at=null,attendance_superseded_by=dest.id where id=g.id;
  end if;
  n:=n+1;
 end loop;
 return n;
end $function$;
