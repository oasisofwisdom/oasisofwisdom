insert into public.content(kind,slug,title,description,payload,published)
values('ministry','church-leadership','Church Leadership','Pastors, ministers and recognised church leaders serving through spiritual oversight, teaching and pastoral leadership. Membership is assigned by the church administration.','{"staff_assigned":true}'::jsonb,true)
on conflict (kind,slug) do nothing;

create or replace function oasis_private.family_dashboard()
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare u uuid:=auth.uid(); mid uuid; fam jsonb; children jsonb;
begin
 if u is null or not oasis_private.mfa_ok() or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null and not coalesce(is_anonymous,false)) then raise exception 'Verified sign-in required' using errcode='42501';end if;
 select member_id into mid from oasis_private.portal_accounts where user_id=u and state='approved';
 if mid is null then return jsonb_build_object('linked',false,'children','[]'::jsonb);end if;
 select jsonb_build_object('name',details#>>'{family_link,name}','relationship',details#>>'{family_link,relationship}') into fam from public.members where id=mid;
 select coalesce(jsonb_agg(jsonb_build_object('name',n.full_name,'group',n.details->>'member_group','code',oasis_private.display_member_number(n.membership_number),'recent_attendance',coalesce((select jsonb_agg(to_jsonb(s) order by s.starts_at desc) from (select e.title,e.starts_at from oasis_private.ops_participants t join oasis_private.ops_programmes e on e.id=t.programme_id where t.member_id=n.id and t.attended_at is not null and e.published and not e.archived and not e.attendance_test and e.kind='service' order by e.starts_at desc limit 12)s),'[]'::jsonb)) order by n.full_name),'[]'::jsonb) into children
 from public.members n where n.details->>'member_group' in ('Child','Teenager') and coalesce(n.details->>'guardian_verified_at','')<>'' and (n.details->>'guardian_member_id'=mid::text or n.details->'guardian_links' @> jsonb_build_array(jsonb_build_object('member_id',mid::text)));
 return jsonb_build_object('linked',true,'family',fam,'children',children);
end $$;

create or replace function oasis_private.leadership_dashboard()
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare u uuid:=auth.uid(); d date:=(now() at time zone 'Africa/Lagos')::date; start_at timestamptz; 
begin
 if u is null or not oasis_private.mfa_ok() or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null and not coalesce(is_anonymous,false)) then raise exception 'Verified sign-in required' using errcode='42501';end if;
 if oasis_private.my_role() is distinct from 'owner' and not exists(select 1 from oasis_private.portal_accounts a join oasis_private.ops_unit_leaders l on l.user_id=a.user_id join oasis_private.ops_units m on m.member_id=a.member_id and m.unit_slug=l.unit_slug and m.status='active' where a.user_id=u and a.state='approved' and l.unit_slug='church-leadership') then raise exception 'Leadership report access required' using errcode='42501';end if;
 start_at:=date_trunc('month',d::timestamp) at time zone 'Africa/Lagos';
 return jsonb_build_object('members',(select count(*) from public.members),
 'visitors_this_month',(select count(*) from public.submissions where category='visitor' and created_at>=start_at and status<>'archived'),
 'followup_open',(select count(*) from public.submissions s left join oasis_private.ops_followups f on f.visitor_id=s.id where s.category='visitor' and s.status<>'archived' and coalesce(f.state,'new') not in ('closed','returned')),
 'returned_this_month',(select count(*) from public.submissions s join oasis_private.ops_followups f on f.visitor_id=s.id where s.category='visitor' and s.status<>'archived' and s.created_at>=start_at and f.state='returned'),
 'growth',coalesce((select jsonb_agg(to_jsonb(x) order by x.day) from (select day,total from oasis_private.connect_member_snapshots where day>=d-90 order by day)x),'[]'::jsonb),
 'departments',coalesce((select jsonb_agg(to_jsonb(x) order by x.title) from (select c.title,count(m.member_id) as total from public.content c left join oasis_private.ops_units m on m.unit_slug=c.slug and m.status='active' where c.kind='ministry' and c.published group by c.title)x),'[]'::jsonb),
 'services',coalesce((select jsonb_agg(to_jsonb(x) order by x.starts_at desc) from (select e.title,e.starts_at,(select count(*) from oasis_private.ops_participants p where p.programme_id=e.id and p.attended_at is not null) as total from oasis_private.ops_programmes e where e.kind='service' and e.published and not e.archived and not e.attendance_test and e.attendance_complete and e.starts_at<=now() order by e.starts_at desc limit 8)x),'[]'::jsonb),
 'upcoming',coalesce((select jsonb_agg(to_jsonb(x) order by x.starts_at) from (select title,starts_at from oasis_private.ops_programmes where published and not archived and not attendance_test and start_time_confirmed and starts_at>now() order by starts_at limit 8)x),'[]'::jsonb));
end $$;
create or replace function public.oasis_family_dashboard() returns jsonb language sql stable set search_path='' as $$select oasis_private.family_dashboard()$$;
create or replace function public.oasis_leadership_dashboard() returns jsonb language sql stable set search_path='' as $$select oasis_private.leadership_dashboard()$$;
revoke all on function oasis_private.family_dashboard(),oasis_private.leadership_dashboard(),public.oasis_family_dashboard(),public.oasis_leadership_dashboard() from public,anon,authenticated;
grant execute on function oasis_private.family_dashboard(),oasis_private.leadership_dashboard(),public.oasis_family_dashboard(),public.oasis_leadership_dashboard() to authenticated;
