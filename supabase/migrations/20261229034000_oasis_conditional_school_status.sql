-- Align the backend with the public form's school-status visibility rule.
-- Existing forms and versions are intentionally unchanged so open forms can retry.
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
  -- The public intake form hides education unless Student or Both is selected.
  -- Preserve all other required fields and keep school status required when visible.
  if coalesce((field->>'required')::boolean,false)
     and not (f.slug in ('member-update','youth-update') and k='student_status'
              and coalesce(p_data->>'work_study_status','') not in ('Student','Both (studying and working)'))
     and (v='' or (field->>'type'='checkbox' and v<>'true')) then raise exception 'Required field missing: %',field->>'label'; end if;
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
 -- Privacy-preserving duplicate throttle by same exact payload or phone within the same form.
 submit_phone:=regexp_replace(coalesce(p_data->>'phone',''),'[^0-9]','','g');
 if exists(select 1 from public.submissions s where s.form_slug=p_slug and s.created_at>now()-interval '20 seconds'
   and (s.data=p_data or (length(submit_phone)>6 and regexp_replace(coalesce(s.data->>'phone',''),'[^0-9]','','g')=submit_phone))) then raise exception 'Please wait before sending another response'; end if;
 insert into public.submissions(form_slug,form_title,category,version,schema_snapshot,data) values(f.slug,f.title,f.category,f.version,f.fields,p_data) returning id into r;
 return r;
end $function$;
