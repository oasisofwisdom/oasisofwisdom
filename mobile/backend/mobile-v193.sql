-- Existing private operations RPC receives two mobile-only, assignment-scoped workspaces.
create or replace function oasis_private.mobile_staff_work(a text,p jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid(); role_name text:=oasis_private.my_role(); is_owner boolean:=coalesce(role_name='owner',false); item_id uuid; expected_at timestamptz;
begin
 if uid is null or not oasis_private.mfa_ok() or not exists(select 1 from auth.users where id=uid and email_confirmed_at is not null and not coalesce(is_anonymous,false)) then raise exception 'Verified account required' using errcode='42501';end if;
 if jsonb_typeof(p) is distinct from 'object' or octet_length(p::text)>10000 then raise exception 'Invalid work request';end if;
 if a in ('mobile_followups','mobile_followup_update') then
  if coalesce(role_name,'') not in ('owner','membership','records') then raise exception 'Membership follow-up access required' using errcode='42501';end if;
  if a='mobile_followups' then
   return coalesce((select jsonb_agg(to_jsonb(x) order by x.next_contact nulls last,x.updated_at desc) from (
    select s.id,s.data->>'full_name' name,s.data->>'phone' phone,s.data->>'whatsapp_phone' whatsapp,s.data->>'interested_unit' interested_unit,f.state,f.next_contact,f.last_contact,f.notes,f.updated_at
    from oasis_private.ops_followups f join public.submissions s on s.id=f.visitor_id
    where s.category='visitor' and s.status<>'archived' and s.data->>'follow_up'='Yes' and (is_owner or f.assigned_to=uid)
    order by f.next_contact nulls last,f.updated_at desc limit 500) x),'[]'::jsonb);
  end if;
  item_id:=(p->>'id')::uuid;expected_at:=(p->>'updated_at')::timestamptz;
  if coalesce(p->>'state','') not in ('new','assigned','contacted','returned','closed') or length(coalesce(p->>'notes',''))>3000 then raise exception 'Invalid follow-up update';end if;
  update oasis_private.ops_followups f set state=p->>'state',next_contact=nullif(p->>'next_contact','')::date,last_contact=nullif(p->>'last_contact','')::date,notes=coalesce(p->>'notes',''),updated_at=now()
   where f.visitor_id=item_id and (is_owner or f.assigned_to=uid) and f.updated_at=expected_at and exists(select 1 from public.submissions s where s.id=f.visitor_id and s.status<>'archived' and s.category='visitor' and s.data->>'follow_up'='Yes');
  if not found then raise exception 'Assignment changed, was removed, or consent was withdrawn. Refresh and try again.' using errcode='42501';end if;
  return '{"ok":true}'::jsonb;
 elsif a in ('mobile_care','mobile_care_update') then
  if coalesce(role_name,'') not in ('owner','prayer') then raise exception 'Pastoral care access required' using errcode='42501';end if;
  if a='mobile_care' then
   return coalesce((select jsonb_agg(to_jsonb(x) order by x.preferred_date nulls last,x.created_at desc) from (select id,display_name,category,request,preferred_date,status,confidential_note,created_at from oasis_private.ops_care where is_owner or assigned_to=uid order by preferred_date nulls last,created_at desc limit 500) x),'[]'::jsonb);
  end if;
  if coalesce(p->>'status','') not in ('new','assigned','attended','closed') or length(coalesce(p->>'note',''))>4000 then raise exception 'Invalid pastoral care update';end if;
  update oasis_private.ops_care c set status=p->>'status',confidential_note=coalesce(p->>'note',''),preferred_date=nullif(p->>'preferred_date','')::date
   where c.id=(p->>'id')::uuid and (is_owner or c.assigned_to=uid)
   and c.status=p->>'expected_status' and coalesce(c.confidential_note,'')=coalesce(p->>'expected_note','') and c.preferred_date is not distinct from nullif(p->>'expected_date','')::date;
  if not found then raise exception 'Case changed or is no longer assigned to you. Refresh and try again.' using errcode='42501';end if;
  return '{"ok":true}'::jsonb;
 end if;
 raise exception 'Unsupported mobile staff action' using errcode='42501';
end $$;
revoke all on function oasis_private.mobile_staff_work(text,jsonb) from public,anon,authenticated;
-- Insert the dispatch in place without replacing the surrounding current server logic.
do $$
declare body text:=pg_get_functiondef('oasis_private.ops_dispatch(text,jsonb)'::regprocedure); marker text:=' -- Staff-only operations. Caller privileges are checked again for each data category.';
begin
 if position('return oasis_private.mobile_staff_work(a,p)' in body)>0 then return; end if;
 if position(marker in body)=0 then raise exception 'Operations dispatcher changed; review integration';end if;
 execute replace(body,marker,' if a in (''mobile_followups'',''mobile_followup_update'',''mobile_care'',''mobile_care_update'') then return oasis_private.mobile_staff_work(a,p); end if;'||chr(10)||marker);
end $$;
-- Add generic, recipient-specific due reminders to the existing daily 8 AM WAT job.
do $$
declare body text:=pg_get_functiondef('oasis_private.staff_followup_reminders(date)'::regprocedure); marker text:=' return n;';
begin
 if position('leadership-deadline:' in body)>0 then return; end if;
 if position(marker in body)=0 then raise exception 'Daily reminder function changed; review integration';end if;
 execute replace(body,marker,$add$
 for uid in
  select distinct z.user_id
  from oasis_private.leadership_care_assignments z join oasis_private.leadership_care c on c.id=z.case_id
  where not c.archived and c.status not in ('closed','completed') and z.status<>'completed'
   and c.due_date in (p_day+2,p_day,p_day-1,p_day-7)
   and oasis_private.leadership_eligible(z.user_id)
 loop
  perform oasis_private.connect_notice('leadership-deadline:'||uid||':'||p_day,uid,null,'account','Leadership assignment reminder','You have a private leadership assignment approaching its deadline or requiring follow-up. Open My Oasis to review your assignments.',false);
  n:=n+1;
 end loop;
$add$||marker);
end $$;
-- Allow the maintenance release while preserving existing private metrics authorization.
create or replace function oasis_private.app_metric_dispatch(a text,p jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare d date:=(now() at time zone 'Africa/Lagos')::date;cl text:=p->>'client';ver text:=p->>'version';ev text:=p->>'event';f date;
begin
 if jsonb_typeof(p) is distinct from 'object' or octet_length(p::text)>500 then raise exception 'Invalid request';end if;
 if a='record' then
  if cl not in ('android','ios','pwa') or ver is null or ver not in ('1.9.0','1.9.1','1.9.2','1.9.3') or ev not in ('launch','home','media','grow','events','profile','search','notes','bible','calendar','resume','js_error') or cl is null or ev is null then raise exception 'Invalid metric';end if;
  insert into oasis_private.app_daily_metrics(day,client,version,event) values(d,cl,ver,ev)
   on conflict(day,client,version,event) do update set total=least(oasis_private.app_daily_metrics.total+1,100000);
  return '{"ok":true}';
 elsif a='report' then
  if auth.uid() is null or oasis_private.my_role() is distinct from 'owner' or not oasis_private.mfa_ok() then raise exception 'Full access administrator required' using errcode='42501';end if;
  f:=greatest(d-89,coalesce((p->>'from')::date,d-29));
  return coalesce((select jsonb_agg(to_jsonb(j) order by j.client,j.event) from (select client,event,sum(total) total from oasis_private.app_daily_metrics where day between f and d group by client,event)j),'[]'::jsonb);
 end if;
 raise exception 'Unknown analytics action';
end $$;
