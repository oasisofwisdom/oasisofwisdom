-- Non-destructive church operations improvements.
insert into public.content(kind,slug,title,description,payload,published)
values ('ministry','childrens-church','Children’s Church','Helping children grow in faith, learn the Bible and develop godly character in an age-appropriate environment.','{"meeting":"Contact the church for details."}'::jsonb,true)
on conflict(kind,slug) do nothing;

update public.forms f set fields=(select jsonb_agg(case when x->>'key' in ('unit','interested_unit') and jsonb_typeof(x->'options')='array' and not (x->'options' ? 'Children’s Church') then jsonb_set(x,'{options}',(x->'options')||'["Children’s Church"]'::jsonb) else x end order by ord) from jsonb_array_elements(f.fields) with ordinality t(x,ord))
where exists(select 1 from jsonb_array_elements(f.fields) x where x->>'key' in ('unit','interested_unit') and jsonb_typeof(x->'options')='array' and not (x->'options' ? 'Children’s Church'));

-- Allow a deliberate no-email exception for phone-based follow-up.
update public.forms f set fields=(select jsonb_agg(case when x->>'key'='email' then x||'{"required":false,"label":"Email address"}'::jsonb else x end order by ord) from jsonb_array_elements(f.fields) with ordinality t(x,ord)) ||
case when not exists(select 1 from jsonb_array_elements(f.fields) x where x->>'key'='email') then '[{"key":"email","type":"email","label":"Email address","required":false}]'::jsonb else '[]'::jsonb end ||
case when not exists(select 1 from jsonb_array_elements(f.fields) x where x->>'key'='no_email_available') then '[{"key":"no_email_available","type":"checkbox","label":"I do not have an email address; contact me by phone instead","required":false}]'::jsonb else '[]'::jsonb end
where slug in ('first-timer','member-update','youth-update','join-unit','new-convert','event-registration','bbc-registration','milestone','testimony','counselling');
update public.forms set fields=fields||'[{"key":"email","type":"email","label":"Email address (optional, for a reply)","required":false},{"key":"phone","type":"tel","label":"Phone number (optional, for a reply)","required":false}]'::jsonb where slug='feedback' and not exists(select 1 from jsonb_array_elements(fields) x where x->>'key'='email');
CREATE OR REPLACE FUNCTION oasis_private.submit_form(p_slug text, p_version integer, p_data jsonb, p_honeypot text DEFAULT ''::text, p_consent boolean DEFAULT false)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
   if field->>'type'='multiselect' and (jsonb_typeof(p_data->k)<>'string' or exists(select 1 from unnest(string_to_array(v,'; ')) x where not exists(select 1 from jsonb_array_elements_text(field->'options') o where o=x)) or cardinality(string_to_array(v,'; '))<>(select count(distinct x) from unnest(string_to_array(v,'; ')) x)) then raise exception 'Invalid department selection';end if;
   if field->>'type'='email' and v !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then raise exception 'Invalid email address'; end if;
   if field->>'type'='tel' and v !~ '^[+0-9 ()-]{7,25}$' then raise exception 'Invalid phone number'; end if;
   if (field->>'type'='birthday' or k='birthday_month_day') and not oasis_private.valid_birthday(v) then raise exception 'Choose a valid birthday day and month; no year is needed.'; end if;
   if field->>'type'='date' then perform v::date; end if;
   if field->>'type'='number' then perform v::numeric; end if;
   if field->>'type'='checkbox' and v not in ('true','false') then raise exception 'Invalid checkbox'; end if;
  end if;
 end loop;
 if exists(select 1 from jsonb_object_keys(p_data) as a(key_name) where not (a.key_name=any(allowed))) then raise exception 'Unexpected field'; end if;
 if exists(select 1 from jsonb_array_elements(f.fields) z where z->>'key'='no_email_available') and trim(coalesce(p_data->>'email',''))='' and p_data->>'no_email_available' is distinct from 'true' then raise exception 'Enter an email address or confirm that no email address is available.'; end if;
 -- Privacy-preserving duplicate throttle by same exact payload or phone within the same form.
 submit_phone:=regexp_replace(coalesce(p_data->>'phone',''),'[^0-9]','','g');
 if exists(select 1 from public.submissions s where s.form_slug=p_slug and s.created_at>now()-interval '20 seconds'
   and (s.data=p_data or (length(submit_phone)>6 and regexp_replace(coalesce(s.data->>'phone',''),'[^0-9]','','g')=submit_phone))) then raise exception 'Please wait before sending another response'; end if;
 insert into public.submissions(form_slug,form_title,category,version,schema_snapshot,data) values(f.slug,f.title,f.category,f.version,f.fields,p_data) returning id into r;
 return r;
end $function$
;
alter table public.submissions add column if not exists followup_state text default 'new' check(followup_state in ('new','in_progress','responded','resolved'));
alter table public.submissions add column if not exists followup_log jsonb default '[]'::jsonb check(jsonb_typeof(followup_log)='array');
-- narrowly-scoped status/log write, without granting access to original answers.
create or replace function oasis_private.record_response_followup(p_id uuid,p_state text,p_channel text,p_note text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare s public.submissions%rowtype; r text:=oasis_private.my_role();
begin
 if auth.uid() is null or r is null then raise exception 'Staff access required' using errcode='42501'; end if;
 select * into s from public.submissions where id=p_id for update;
 if not found or not (oasis_private.can_manage(s.category) or (r='forms' and s.category in ('membership','visitor','event','feedback')) or (r='membership' and s.category in ('membership','visitor','feedback'))) then raise exception 'Response unavailable' using errcode='42501'; end if;
 if s.category in ('prayer','testimony') then raise exception 'Use the existing pastoral care workflow for confidential matters'; end if;
 if p_state not in ('new','in_progress','responded','resolved') or p_channel not in ('none','email','phone','whatsapp','my_oasis') or p_state is null or p_channel is null or length(coalesce(p_note,''))>1000 then raise exception 'Invalid follow-up'; end if;
 if jsonb_array_length(coalesce(s.followup_log,'[]'::jsonb))>=200 then raise exception 'Follow-up history limit reached';end if;
 update public.submissions set followup_state=p_state,followup_log=coalesce(s.followup_log,'[]'::jsonb)||jsonb_build_array(jsonb_build_object('at',now(),'actor',auth.uid(),'state',p_state,'channel',p_channel,'note',trim(coalesce(p_note,'')))) where id=p_id;
 return jsonb_build_object('ok',true);
end $$;
revoke all on function oasis_private.record_response_followup(uuid,text,text,text) from public,anon,authenticated;
grant execute on function oasis_private.record_response_followup(uuid,text,text,text) to authenticated;
create or replace function public.record_response_followup(p_id uuid,p_state text,p_channel text,p_note text)
returns jsonb language sql security invoker set search_path='' as $$ select oasis_private.record_response_followup(p_id,p_state,p_channel,p_note) $$;
revoke all on function public.record_response_followup(uuid,text,text,text) from public,anon,authenticated;
grant execute on function public.record_response_followup(uuid,text,text,text) to authenticated;

-- Child/teen guardian IDs are checked on writes; no new publicly exposed table.
create or replace function oasis_private.validate_young_guardian()
returns trigger language plpgsql set search_path='' as $$
declare gid uuid; g public.members%rowtype;
begin
 if new.details->>'member_group' not in ('Child','Teenager') or new.details->>'member_group' is null then return new; end if;
 if length(trim(coalesce(new.details->>'guardian_relationship','')))=0 then raise exception 'Record the guardian relationship'; end if;
 if nullif(new.details->>'guardian_member_id','') is not null then
  gid:=(new.details->>'guardian_member_id')::uuid;
  if gid=new.id then raise exception 'A member cannot be their own guardian'; end if;
  select * into g from public.members where id=gid;
  if not found or g.details->>'member_group' in ('Child','Teenager') then raise exception 'Choose a verified adult guardian record'; end if;
 elsif length(trim(coalesce(new.details->>'guardian_name','')))=0 or coalesce(new.details->>'guardian_phone','') !~ '^[+0-9 ()-]{7,25}$' then raise exception 'Supply a verified guardian name and phone'; end if;
 return new;
end $$;
revoke all on function oasis_private.validate_young_guardian() from public,anon,authenticated;
create trigger validate_young_guardian before insert or update of details on public.members for each row execute function oasis_private.validate_young_guardian();
