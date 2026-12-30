-- Private celebration schedule and scoped staff reminders. Never sends greetings automatically.
create or replace function oasis_private.celebration_next(p_md text,p_day date)
returns date language plpgsql immutable set search_path='' as $$
declare y integer; m integer; d integer; v date;
begin
 if not coalesce(oasis_private.valid_birthday(p_md),false) or p_day is null then return null;end if;
 y:=extract(year from p_day)::int;m:=left(p_md,2)::int;d:=right(p_md,2)::int;
 v:=make_date(y,m,least(d,extract(day from (make_date(y,m,1)+interval '1 month - 1 day'))::int));
 if v<p_day then
  y:=y+1;v:=make_date(y,m,least(d,extract(day from (make_date(y,m,1)+interval '1 month - 1 day'))::int));
 end if;
 return v;
end $$;
revoke all on function oasis_private.celebration_next(text,date) from public,anon,authenticated;
create or replace function oasis_private.celebration_schedule(p_day date)
returns table(kind text,due date,member_ids uuid[],source_date text)
language sql stable set search_path='' as $$
 with members as (
  select m.id,m.details->>'birthday_month_day' birthday,
   case when m.details->>'marital_status'='Married' and m.details->>'wedding_date' ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
      and oasis_private.valid_birthday(right(m.details->>'wedding_date',5))
      and left(m.details->>'wedding_date',4) between '1900' and to_char(p_day,'YYYY')
      then m.details->>'wedding_date' end wedding,
   m.details->>'marital_status' marital,
   case when coalesce(m.details#>>'{family_link,verified_at}','')<>'' then nullif(m.details#>>'{family_link,id}','') end family_id,
   m.details#>>'{family_link,relationship}' relationship
  from public.members m
  where coalesce(m.details->>'membership_status','') not in ('Deceased','Inactive')
 ), candidate_pairs as (
  select family_id,
    (array_agg(id order by id) filter(where relationship='Reference person'))[1] ref,
    (array_agg(id order by id) filter(where relationship='Spouse'))[1] spouse
  from members where family_id is not null and marital='Married'
  group by family_id having count(*) filter(where relationship='Reference person')=1 and count(*) filter(where relationship='Spouse')=1
 ), pairs as (
  select array[x.id,y.id] ids,coalesce(x.wedding,y.wedding) wedding
  from candidate_pairs p join members x on x.id=p.ref join members y on y.id=p.spouse
  where coalesce(x.wedding,y.wedding) is not null and (x.wedding is null or y.wedding is null or x.wedding=y.wedding)
 ), anniversaries as (
  select ids,wedding from pairs
  union all
  select array[m.id],m.wedding from members m where m.wedding is not null and not exists(select 1 from pairs p where m.id=any(p.ids))
 ), items as (
  select 'birthday'::text kind,oasis_private.celebration_next(m.birthday,p_day) due,array[m.id] member_ids,m.birthday source_date from members m
  union all
  select 'anniversary',oasis_private.celebration_next(right(a.wedding,5),p_day),a.ids,a.wedding from anniversaries a
 )
 select i.kind,i.due,i.member_ids,i.source_date from items i where i.due is not null
 and (i.kind='birthday' or left(i.source_date,4)<to_char(i.due,'YYYY'))
$$;
revoke all on function oasis_private.celebration_schedule(date) from public,anon,authenticated;
create or replace function oasis_private.celebration_overview()
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare r text:=oasis_private.my_role(); d date:=(now() at time zone 'Africa/Lagos')::date; stop date; result jsonb;
begin
 if auth.uid() is null or coalesce(r,'') not in ('owner','graphics','records','membership','communications') or not oasis_private.mfa_ok() then
  raise exception 'Celebration Centre staff access required' using errcode='42501';
 end if;
 stop:=greatest(d+7,(date_trunc('month',d)+interval '1 month - 1 day')::date);
 select coalesce(jsonb_agg(jsonb_build_object('kind',s.kind,'due',s.due,'days',s.due-d,'source_date',s.source_date,
   'people',p.people) order by s.due,s.kind,p.names),'[]'::jsonb) into result
 from oasis_private.celebration_schedule(d) s
 cross join lateral (
  select jsonb_agg(jsonb_build_object('id',m.id,'name',m.full_name,
    'has_photo',case when r in ('owner','graphics','records') then exists(select 1 from storage.objects z where z.bucket_id='member-portraits' and z.name=m.id::text||'/portrait.jpg') else false end,
    'phone',case when r in ('owner','records') then nullif(m.phone,'') end,
    'whatsapp',case when r in ('owner','records') then coalesce(nullif(m.details->>'whatsapp_phone',''),nullif(m.phone,'')) end,
    'notice_user',case when r in ('owner','communications') then account.uid end) order by k.n) people,
    string_agg(m.full_name,' & ' order by k.n) names
  from unnest(s.member_ids) with ordinality k(id,n) join public.members m on m.id=k.id
  left join lateral (select a.user_id uid from oasis_private.portal_accounts a where a.member_id=m.id and oasis_private.manual_recipient_ok(a.user_id,m.id) order by a.user_id limit 1) account on true
  where r<>'communications' or account.uid is not null
 ) p
 where s.due between d and stop and p.people is not null;
 return jsonb_build_object('date',d,'end_date',stop,'roles',jsonb_build_object('graphics',r in ('owner','graphics'),'contact',r in ('owner','records'),'notice',r in ('owner','communications')),'items',result);
end $$;
revoke all on function oasis_private.celebration_overview() from public,anon,authenticated;
grant execute on function oasis_private.celebration_overview() to authenticated;
create or replace function public.oasis_celebration_overview() returns jsonb language sql stable security invoker set search_path='' as $$ select oasis_private.celebration_overview() $$;
revoke all on function public.oasis_celebration_overview() from public,anon,authenticated;
grant execute on function public.oasis_celebration_overview() to authenticated;

-- Daily digest for eligible full-access, graphics and communications staff. The existing
-- My Oasis inbox / device-push pipeline handles delivery; no emails/SMS or member data.
create or replace function oasis_private.staff_celebration_reminders(p_day date default (now() at time zone 'Africa/Lagos')::date)
returns integer language plpgsql security definer set search_path='' as $$
declare uid uuid; n integer:=0; notices integer; b integer; a integer; heading text; message text;
begin
 select count(*) filter(where due=p_day),count(*) filter(where due=p_day+1),count(*) filter(where due=p_day+7)
 into notices,b,a from oasis_private.celebration_schedule(p_day) where due in (p_day,p_day+1,p_day+7);
 if notices+b+a=0 then return 0;end if;
 heading:='Celebration Centre reminder';
 message:='Celebration dates: '||notices||' today, '||b||' tomorrow, '||a||' in seven days. Open the authorised Celebration Centre in the admin dashboard to review and prepare greetings. No greetings were sent automatically.';
 for uid in select ar.user_id from public.admin_roles ar join auth.users u on u.id=ar.user_id
  where u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)
  and (ar.protected_owner or coalesce(ar.assigned_roles,array[ar.role]) && array['owner','graphics','communications']::text[])
 loop
  perform oasis_private.connect_notice('staff-celebration:'||uid||':'||p_day,uid,null,'account',heading,message,false);
  n:=n+1;
 end loop;
 return n;
end $$;
revoke all on function oasis_private.staff_celebration_reminders(date) from public,anon,authenticated;
-- 08:00 Lagos time; one digest per staff account per day.
select cron.schedule('oasis-staff-celebration-reminders','0 7 * * *',$job$select oasis_private.staff_celebration_reminders()$job$);
