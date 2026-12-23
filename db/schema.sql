-- Oasis Digital. Run once in a new Supabase project's SQL editor.
-- Never place service-role keys in the public GitHub repository.
begin;
-- Explicit privileges; anonymous clients cannot access administrative records.
alter default privileges for role postgres in schema public revoke all on tables from anon, authenticated;
alter default privileges for role postgres in schema public revoke execute on functions from public, anon, authenticated;
create schema oasis_private;
revoke all on schema oasis_private from public;
grant usage on schema oasis_private to anon,authenticated;
create table public.admin_roles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null check (role in ('owner','editor','membership','prayer','events','bbc'))
);
alter table public.admin_roles enable row level security;
revoke all on public.admin_roles from anon, authenticated;
create function oasis_private.my_role() returns text language sql stable security definer set search_path='' as $$
  select role from public.admin_roles where user_id=auth.uid()
$$;
revoke all on function oasis_private.my_role() from public;
grant execute on function oasis_private.my_role() to authenticated;
create function oasis_private.can_manage(p text) returns boolean language sql stable security definer set search_path='' as $$
  select coalesce(oasis_private.my_role() = 'owner' or oasis_private.my_role() = any(
    case p when 'content' then array['editor'] when 'membership' then array['membership'] when 'visitor' then array['membership']
    when 'prayer' then array['prayer'] when 'event' then array['events'] when 'feedback' then array['membership']
    when 'testimony' then array['prayer'] when 'bbc' then array['bbc'] else array[]::text[] end
  ),false)
$$;
revoke all on function oasis_private.can_manage(text) from public;
grant execute on function oasis_private.can_manage(text) to authenticated;
create table public.content (
 kind text not null check(kind in ('settings','prophecy','monthly','event','weekly','recurring','ministry','news','resource','sermon','gallery','announcement','devotional','daily-prayer','testimony','bulletin','reading-plan')),
 slug text not null check(slug ~ '^[a-z0-9][a-z0-9-]{0,99}$'),
 title text not null check(length(title) between 1 and 200),
 description text not null default '' check(length(description)<=20000),
 payload jsonb not null default '{}' check(jsonb_typeof(payload)='object' and octet_length(payload::text)<=50000),
 published boolean not null default false,
 updated_at timestamptz not null default now(),
 primary key(kind,slug)
);
alter table public.content enable row level security;
create policy "Public published content" on public.content for select to anon,authenticated using(published);
create policy "Content editor read all" on public.content for select to authenticated using(oasis_private.can_manage('content'));
create policy "Content editor write" on public.content for all to authenticated using(oasis_private.my_role()='owner' or (kind<>'settings' and oasis_private.my_role()='editor')) with check(oasis_private.my_role()='owner' or (kind<>'settings' and oasis_private.my_role()='editor'));
grant select on public.content to anon,authenticated;
grant insert,update,delete on public.content to authenticated;
create table public.forms(
 slug text primary key check(slug ~ '^[a-z0-9][a-z0-9-]{0,79}$'),
 title text not null check(length(title) between 1 and 200),
 description text not null default '',
 category text not null check(category in ('visitor','membership','prayer','event','testimony','feedback')),
 fields jsonb not null check(jsonb_typeof(fields)='array' and jsonb_array_length(fields) between 1 and 35),
 active boolean not null default false,
 version integer not null default 1 check(version>=1),
 updated_at timestamptz not null default now()
);
alter table public.forms enable row level security;
create policy "Active form definitions" on public.forms for select to anon,authenticated using(active);
create policy "Form manager access" on public.forms for select to authenticated using(oasis_private.can_manage(category));
create policy "Form manager write" on public.forms for all to authenticated using(oasis_private.can_manage(category)) with check(oasis_private.can_manage(category));
grant select on public.forms to anon,authenticated;
grant insert,update,delete on public.forms to authenticated;
create function public.validate_form() returns trigger language plpgsql set search_path='' as $$
declare field jsonb; seen text[]:='{}';
begin
 for field in select value from jsonb_array_elements(new.fields) loop
  if coalesce(field->>'key','') !~ '^[a-z][a-z0-9_]{0,49}$' or field->>'key'=any(seen)
     or coalesce(length(field->>'label'),0) not between 1 and 140
     or coalesce(field->>'type','') not in ('text','tel','email','textarea','select','date','number','checkbox') then raise exception 'Invalid or duplicate form field'; end if;
  if field->>'type'='select' then
   if jsonb_typeof(field->'options') is distinct from 'array' then raise exception 'Select fields need an options array'; end if;
   if jsonb_array_length(field->'options') not between 1 and 60 then raise exception 'Select fields need options'; end if;
  end if;
  seen:=array_append(seen,field->>'key');
 end loop;
 if tg_op='UPDATE' then
  if new.slug<>old.slug or new.category<>old.category then raise exception 'Form slug and category cannot be changed'; end if;
  if new.fields is distinct from old.fields or new.title<>old.title or new.description<>old.description then new.version:=old.version+1; else new.version:=old.version; end if;
 end if;
 new.updated_at:=now(); return new;
end $$;
create trigger validate_form before insert or update on public.forms for each row execute function public.validate_form();
create table public.submissions (
 id uuid primary key default gen_random_uuid(),
 form_slug text not null,
 form_title text not null,
 category text not null,
 version integer not null,
 schema_snapshot jsonb not null,
 data jsonb not null,
 consent_at timestamptz not null default now(),
 created_at timestamptz not null default now(),
 status text not null default 'new' check(status in ('new','reviewed','merged','archived')),
 member_id uuid
);
alter table public.submissions enable row level security;
revoke all on public.submissions from anon,authenticated;
grant select,delete on public.submissions to authenticated;
grant update(status) on public.submissions to authenticated;
create policy "Private submission read" on public.submissions for select to authenticated using(oasis_private.can_manage(category));
create policy "Private submission review" on public.submissions for update to authenticated using(oasis_private.can_manage(category)) with check(oasis_private.can_manage(category) and status in ('new','reviewed','archived'));
create policy "Owner deletion" on public.submissions for delete to authenticated using(oasis_private.my_role()='owner');
create index on public.submissions(form_slug,created_at desc);
create function oasis_private.submit_form(p_slug text,p_version int,p_data jsonb,p_honeypot text default '',p_consent boolean default false) returns uuid language plpgsql security definer set search_path='' as $$
declare f public.forms%rowtype; field jsonb; k text; v text; r uuid; allowed text[]:='{}'; submit_phone text;
begin
 if p_consent is distinct from true then raise exception 'Consent is required'; end if;
 if coalesce(p_honeypot,'')<>'' then raise exception 'Submission rejected'; end if;
 select * into f from public.forms where slug=p_slug and active=true;
 if not found then raise exception 'This form is closed or unavailable'; end if;
 if p_version is distinct from f.version then raise exception 'This form changed. Refresh and try again.'; end if;
 if jsonb_typeof(p_data) is distinct from 'object' or octet_length(p_data::text)>25000 then raise exception 'Invalid or oversized response'; end if;
 for field in select value from jsonb_array_elements(f.fields) loop
  k:=field->>'key';allowed:=array_append(allowed,k);v:=trim(coalesce(p_data->>k,''));
  if coalesce((field->>'required')::boolean,false) and (v='' or (field->>'type'='checkbox' and v<>'true')) then raise exception 'Required field missing: %',field->>'label'; end if;
  if v<>'' then
   if jsonb_typeof(p_data->k) not in ('string','number','boolean') then raise exception 'Invalid answer'; end if;
   if length(v)>(case when field->>'type'='textarea' then 6000 else 500 end) then raise exception 'Answer too long'; end if;
   if field->>'type'='select' and not exists(select 1 from jsonb_array_elements_text(field->'options') o where o=v) then raise exception 'Invalid selection'; end if;
   if field->>'type'='email' and v !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then raise exception 'Invalid email address'; end if;
   if field->>'type'='tel' and v !~ '^[+0-9 ()-]{7,25}$' then raise exception 'Invalid phone number'; end if;
   if field->>'type'='date' then perform v::date; end if;
   if field->>'type'='number' then perform v::numeric; end if;
   if field->>'type'='checkbox' and v not in ('true','false') then raise exception 'Invalid checkbox'; end if;
  end if;
 end loop;
 if exists(select 1 from jsonb_object_keys(p_data) as a(key_name) where not (a.key_name=any(allowed))) then raise exception 'Unexpected field'; end if;
 -- Privacy-preserving duplicate throttle by same exact payload or phone within the same form.
 submit_phone:=regexp_replace(coalesce(p_data->>'phone',''),'[^0-9]','','g');
 if exists(select 1 from public.submissions s where s.form_slug=p_slug and s.created_at>now()-interval '20 seconds'
   and (s.data=p_data or (length(submit_phone)>6 and regexp_replace(coalesce(s.data->>'phone',''),'[^0-9]','','g')=submit_phone))) then raise exception 'Please wait before sending another response'; end if;
 insert into public.submissions(form_slug,form_title,category,version,schema_snapshot,data) values(f.slug,f.title,f.category,f.version,f.fields,p_data) returning id into r;
 return r;
end $$;
revoke all on function oasis_private.submit_form(text,int,jsonb,text,boolean) from public;
grant execute on function oasis_private.submit_form(text,int,jsonb,text,boolean) to anon,authenticated;
create table public.members (
 id uuid primary key default gen_random_uuid(),
 full_name text not null check(length(full_name) between 1 and 500),
 phone text not null default '',
 normalized_phone text not null default '',
 email text not null default '',
 details jsonb not null default '{}' check(jsonb_typeof(details)='object' and octet_length(details::text)<=25000),
 updated_at timestamptz not null default now()
);
alter table public.members enable row level security;
grant select,insert,update,delete on public.members to authenticated;
create policy "Membership team read" on public.members for select to authenticated using(oasis_private.can_manage('membership'));
create policy "Membership team insert" on public.members for insert to authenticated with check(oasis_private.can_manage('membership'));
create policy "Membership team update" on public.members for update to authenticated using(oasis_private.can_manage('membership')) with check(oasis_private.can_manage('membership'));
create policy "Membership owner deletion" on public.members for delete to authenticated using(oasis_private.my_role()='owner');
create function public.normalize_phone(v text) returns text language sql immutable set search_path='' as $$
 select case when n~'^234[0-9]{10}$' then '0'||right(n,10) when n~'^[0-9]{10}$' then '0'||n else n end from (select regexp_replace(coalesce(v,''),'[^0-9]','','g') n) q
$$;
create function public.update_member() returns trigger language plpgsql set search_path='' as $$
begin new.normalized_phone:=public.normalize_phone(new.phone); new.updated_at:=now(); return new; end $$;
create trigger update_member before insert or update on public.members for each row execute function public.update_member();
grant execute on function public.normalize_phone(text) to authenticated;
create index on public.members(normalized_phone);
create index on public.members(lower(email));
alter table public.submissions add constraint submissions_member foreign key(member_id) references public.members(id) on delete set null;
create function oasis_private.merge_member(p_submission uuid,p_member uuid default null) returns uuid language plpgsql security definer set search_path='' as $$
declare s public.submissions%rowtype; m public.members%rowtype; nid uuid; clean jsonb;
begin
 if not oasis_private.can_manage('membership') then raise exception 'Not authorised'; end if;
 select * into s from public.submissions where id=p_submission and category='membership' for update;
 if not found or s.status='merged' then raise exception 'Submission not available for merge'; end if;
 select coalesce(jsonb_object_agg(k,v),'{}') into clean from jsonb_each(s.data) as x(k,v) where v is not null and v<>'null'::jsonb and v<>'""'::jsonb;
 if p_member is null then
  if coalesce(clean->>'full_name','')='' then raise exception 'Name is needed to create a member'; end if;
  if exists(select 1 from public.members where (public.normalize_phone(clean->>'phone')<>'' and normalized_phone=public.normalize_phone(clean->>'phone')) or (coalesce(clean->>'email','')<>'' and lower(email)=lower(clean->>'email'))) then raise exception 'Possible duplicate found; select a member to review and merge'; end if;
  insert into public.members(full_name,phone,email,details) values(clean->>'full_name',coalesce(clean->>'phone',''),coalesce(clean->>'email',''),clean-'full_name'-'phone'-'email') returning id into nid;
 else
  select * into m from public.members where id=p_member for update;
  if not found then raise exception 'Member not found'; end if;
  update public.members set full_name=coalesce(clean->>'full_name',m.full_name),phone=coalesce(clean->>'phone',m.phone),email=coalesce(clean->>'email',m.email),details=m.details||(clean-'full_name'-'phone'-'email') where id=p_member;
  nid:=p_member;
 end if;
 update public.submissions set status='merged',member_id=nid where id=s.id;return nid;
end $$;
revoke all on function oasis_private.merge_member(uuid,uuid) from public;
grant execute on function oasis_private.merge_member(uuid,uuid) to authenticated;
-- Media bucket is public ONLY for approved, publishable photos. Never upload private submissions.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('gallery','gallery',true,3145728,array['image/jpeg','image/png','image/webp','image/gif']) on conflict(id) do nothing;
create policy "Content editors upload public photos" on storage.objects for insert to authenticated with check(bucket_id='gallery' and oasis_private.can_manage('content'));
create policy "Content editors remove photos" on storage.objects for delete to authenticated using(bucket_id='gallery' and oasis_private.can_manage('content'));
-- Public downloadable documents; use only for materials approved for public distribution.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('resources','resources',true,6291456,array['application/pdf']) on conflict(id) do nothing;
create policy "Content editors upload public PDFs" on storage.objects for insert to authenticated with check(bucket_id='resources' and oasis_private.can_manage('content'));
create policy "Content editors remove PDFs" on storage.objects for delete to authenticated using(bucket_id='resources' and oasis_private.can_manage('content'));
create policy "Content editors read upload metadata" on storage.objects for select to authenticated using(bucket_id in ('gallery','resources') and oasis_private.can_manage('content'));
-- BBC questions and marks stay private; a candidate receives question text/options only.
create table public.exams(id uuid primary key default gen_random_uuid(),title text not null,description text not null default '',opens_at timestamptz not null,closes_at timestamptz not null,duration_minutes int not null check(duration_minutes between 1 and 180),published boolean not null default false,check(closes_at>opens_at));
create table public.exam_questions(id uuid primary key default gen_random_uuid(),exam_id uuid not null references public.exams on delete cascade,question text not null,options jsonb not null check(jsonb_typeof(options)='array' and jsonb_array_length(options) between 2 and 6),correct int not null check(correct>=0 and correct<jsonb_array_length(options)));
create table public.exam_codes(id uuid primary key default gen_random_uuid(),exam_id uuid not null references public.exams on delete cascade,code uuid not null unique default gen_random_uuid(),candidate text not null,used boolean not null default false);
create table public.exam_attempts(id uuid primary key default gen_random_uuid(),exam_id uuid not null references public.exams on delete cascade,code_id uuid not null unique references public.exam_codes on delete cascade,secret uuid not null unique default gen_random_uuid(),candidate text not null,started_at timestamptz not null default now(),deadline timestamptz not null,questions jsonb not null,answers jsonb,score int,submitted_at timestamptz);
alter table public.exams enable row level security;alter table public.exam_questions enable row level security;alter table public.exam_codes enable row level security;alter table public.exam_attempts enable row level security;
grant select on public.exams to anon,authenticated;
create policy "Public exam schedule" on public.exams for select to anon,authenticated using(published);
grant select,insert,update,delete on public.exams,public.exam_questions,public.exam_codes to authenticated;
grant select on public.exam_attempts to authenticated;
create policy "Exam organisers schedule" on public.exams for all to authenticated using(oasis_private.can_manage('bbc')) with check(oasis_private.can_manage('bbc'));
create policy "Exam organisers questions" on public.exam_questions for all to authenticated using(oasis_private.can_manage('bbc')) with check(oasis_private.can_manage('bbc'));
create policy "Exam organisers codes" on public.exam_codes for all to authenticated using(oasis_private.can_manage('bbc')) with check(oasis_private.can_manage('bbc'));
create policy "Exam organisers results" on public.exam_attempts for select to authenticated using(oasis_private.can_manage('bbc'));
create function oasis_private.start_exam(p_code uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare c public.exam_codes%rowtype;e public.exams%rowtype;a public.exam_attempts%rowtype;q jsonb;
begin
 select * into c from public.exam_codes where code=p_code for update;
 if not found then raise exception 'Invalid examination code'; end if;
 select * into e from public.exams where id=c.exam_id and published=true;
 if not found or now()<e.opens_at or now()>e.closes_at then raise exception 'Examination is not open'; end if;
 if c.used then 
  select * into a from public.exam_attempts where code_id=c.id;
  if a.submitted_at is not null or now()>a.deadline then raise exception 'This code has already been used'; end if;
 else
  select jsonb_agg(jsonb_build_object('id',s.id,'question',s.question,'options',s.options,'correct',s.correct) order by s.ord) into q from (select *,random() ord from public.exam_questions where exam_id=e.id) s;
  if q is null or jsonb_array_length(q)=0 then raise exception 'No exam questions have been set'; end if;
  insert into public.exam_attempts(exam_id,code_id,candidate,deadline,questions) values(e.id,c.id,c.candidate,least(e.closes_at,now()+make_interval(mins=>e.duration_minutes)),q) returning * into a;
  update public.exam_codes set used=true where id=c.id;
 end if;
 return jsonb_build_object('attempt',a.secret,'title',e.title,'deadline',a.deadline,'questions',(select jsonb_agg(value-'correct') from jsonb_array_elements(a.questions)));
end $$;
revoke all on function oasis_private.start_exam(uuid) from public;grant execute on function oasis_private.start_exam(uuid) to anon,authenticated;
create function oasis_private.finish_exam(p_attempt uuid,p_answers jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare a public.exam_attempts%rowtype;v_score int;
begin
 select * into a from public.exam_attempts where secret=p_attempt for update;
 if not found then raise exception 'Attempt not found'; end if;
 if a.submitted_at is not null then return jsonb_build_object('score',a.score,'total',jsonb_array_length(a.questions)); end if;
 if now()>a.deadline+interval '8 seconds' then p_answers:='{}'; end if;
 if jsonb_typeof(p_answers) is distinct from 'object' or octet_length(p_answers::text)>40000 then raise exception 'Invalid answer payload'; end if;
 select count(*) into v_score from jsonb_array_elements(a.questions) q where p_answers->>(q->>'id') = q->>'correct';
 update public.exam_attempts set answers=p_answers,score=v_score,submitted_at=now() where id=a.id;
 return jsonb_build_object('score',v_score,'total',jsonb_array_length(a.questions),'late',now()>a.deadline+interval '8 seconds');
end $$;
revoke all on function oasis_private.finish_exam(uuid,jsonb) from public;grant execute on function oasis_private.finish_exam(uuid,jsonb) to anon,authenticated;

-- PostgREST entry points: invoker wrappers delegate only to bounded private functions.
create function public.my_role() returns text language sql stable security invoker set search_path='' as $$ select oasis_private.my_role() $$;
create function public.submit_form(p_slug text,p_version int,p_data jsonb,p_honeypot text default '',p_consent boolean default false) returns uuid language sql security invoker set search_path='' as $$ select oasis_private.submit_form(p_slug,p_version,p_data,p_honeypot,p_consent) $$;
create function public.merge_member(p_submission uuid,p_member uuid default null) returns uuid language sql security invoker set search_path='' as $$ select oasis_private.merge_member(p_submission,p_member) $$;
create function public.start_exam(p_code uuid) returns jsonb language sql security invoker set search_path='' as $$ select oasis_private.start_exam(p_code) $$;
create function public.finish_exam(p_attempt uuid,p_answers jsonb) returns jsonb language sql security invoker set search_path='' as $$ select oasis_private.finish_exam(p_attempt,p_answers) $$;
revoke all on function public.my_role(), public.submit_form(text,int,jsonb,text,boolean), public.merge_member(uuid,uuid), public.start_exam(uuid), public.finish_exam(uuid,jsonb) from public,anon,authenticated;
grant execute on function public.my_role(),public.merge_member(uuid,uuid) to authenticated;
grant execute on function public.submit_form(text,int,jsonb,text,boolean),public.start_exam(uuid),public.finish_exam(uuid,jsonb) to anon,authenticated;
create index on public.submissions(member_id);
create index on public.submissions(category,created_at desc);
create index on public.exam_questions(exam_id);
create index on public.exam_codes(exam_id);
create index on public.exam_attempts(exam_id);
commit;
