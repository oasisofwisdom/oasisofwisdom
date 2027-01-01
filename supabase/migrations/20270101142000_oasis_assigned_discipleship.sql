
create table if not exists oasis_private.assigned_discipleship (
 id uuid primary key default gen_random_uuid(),
 title text not null check (length(title) between 1 and 160),
 description text not null default '' check (length(description)<=6000),
 published boolean not null default false,
 members uuid[] not null default '{}',
 departments text[] not null default '{}',
 lessons jsonb not null default '[]' check (jsonb_typeof(lessons)='array'),
 updated_at timestamptz not null default now()
);
alter table oasis_private.assigned_discipleship enable row level security;
revoke all on oasis_private.assigned_discipleship from public, anon, authenticated;
create or replace function oasis_private.assigned_discipleship_action(action text,p jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $fn$
declare uid uuid:=auth.uid(); mid uuid; staff_role text; course_id uuid; member_ids uuid[]; department_ids text[]; lesson_list jsonb; lesson jsonb; course_title text; course_description text; is_published boolean;
begin
 if uid is null or not exists(select 1 from auth.users u where u.id=uid and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)) or not oasis_private.mfa_ok() then raise exception 'Sign in to My Oasis' using errcode='42501'; end if;
 if action='catalog' then
  select a.member_id into mid from oasis_private.portal_accounts a join public.members m on m.id=a.member_id where a.user_id=uid and a.state='approved';
  if mid is null then return '[]';end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'title',c.title,'description',c.description,'lessons',c.lessons) order by c.updated_at desc) from oasis_private.assigned_discipleship c where c.published and (mid=any(c.members) or exists(select 1 from oasis_private.ops_units ou where ou.member_id=mid and ou.status='active' and ou.unit_slug=any(c.departments)))),'[]'::jsonb);
 end if;
 staff_role:=oasis_private.my_role();
 if coalesce(staff_role,'') not in ('owner','devotional') then raise exception 'Discipleship management access required' using errcode='42501';end if;
 if action='manage' then
  return jsonb_build_object('courses',coalesce((select jsonb_agg(to_jsonb(c) order by c.updated_at desc) from oasis_private.assigned_discipleship c),'[]'::jsonb),
   'members',coalesce((select jsonb_agg(jsonb_build_object('id',m.id,'name',m.full_name,'number',m.membership_number) order by m.full_name) from public.members m where exists(select 1 from oasis_private.portal_accounts a join auth.users u on u.id=a.user_id where a.member_id=m.id and a.state='approved' and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false))),'[]'::jsonb),
   'departments',coalesce((select jsonb_agg(jsonb_build_object('id',c.slug,'name',c.title) order by c.title) from public.content c where c.kind='ministry' and c.published),'[]'::jsonb));
 end if;
 if action<>'save' or p is null or jsonb_typeof(p)<>'object' or length(p::text)>1000000 then raise exception 'Invalid discipleship request';end if;
 course_id:=coalesce(nullif(p->>'id','')::uuid,gen_random_uuid());
 course_title:=trim(coalesce(p->>'title',''));course_description:=trim(coalesce(p->>'description',''));is_published:=coalesce((p->>'published')::boolean,false);
 if length(course_title) not between 1 and 160 or length(course_description)>6000 then raise exception 'Enter a programme title and description';end if;
 if jsonb_typeof(p->'members') is distinct from 'array' or jsonb_typeof(p->'departments') is distinct from 'array' or jsonb_typeof(p->'lessons') is distinct from 'array' then raise exception 'Invalid assignments or lessons';end if;
 select coalesce(array_agg(distinct v::uuid),'{}'::uuid[]) into member_ids from jsonb_array_elements_text(p->'members') v;
 select coalesce(array_agg(distinct v),'{}'::text[]) into department_ids from jsonb_array_elements_text(p->'departments') v;
 if exists(select 1 from unnest(member_ids) v where not exists(select 1 from public.members m where m.id=v)) or exists(select 1 from unnest(department_ids) v where not exists(select 1 from public.content c where c.kind='ministry' and c.slug=v)) then raise exception 'An assigned member or department no longer exists';end if;
 lesson_list:=p->'lessons';
 if jsonb_array_length(lesson_list)>100 then raise exception 'A programme may contain up to 100 lessons';end if;
 for lesson in select value from jsonb_array_elements(lesson_list) loop
  if jsonb_typeof(lesson)<>'object' or length(trim(coalesce(lesson->>'title',''))) not between 1 and 160 or length(coalesce(lesson->>'body','')) not between 1 and 30000 or length(coalesce(lesson->>'scripture',''))>500 then raise exception 'Each lesson needs a title and text';end if;
 end loop;
 if is_published and (cardinality(member_ids)+cardinality(department_ids)=0 or jsonb_array_length(lesson_list)=0) then raise exception 'Select recipients and add at least one lesson before publishing';end if;
 insert into oasis_private.assigned_discipleship(id,title,description,published,members,departments,lessons,updated_at) values(course_id,course_title,course_description,is_published,member_ids,department_ids,lesson_list,now())
 on conflict(id) do update set title=excluded.title,description=excluded.description,published=excluded.published,members=excluded.members,departments=excluded.departments,lessons=excluded.lessons,updated_at=now();
 return jsonb_build_object('id',course_id,'ok',true);
end $fn$;
revoke all on function oasis_private.assigned_discipleship_action(text,jsonb) from public,anon;
grant execute on function oasis_private.assigned_discipleship_action(text,jsonb) to authenticated;
create or replace function public.oasis_discipleship(action text,payload jsonb default '{}')
returns jsonb language sql security invoker set search_path='' as $fn$ select oasis_private.assigned_discipleship_action(action,payload) $fn$;
revoke all on function public.oasis_discipleship(text,jsonb) from public,anon;
grant execute on function public.oasis_discipleship(text,jsonb) to authenticated;
