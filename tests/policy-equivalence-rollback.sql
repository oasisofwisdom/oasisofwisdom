-- Pre-migration rehearsal only: run against the policy layout before 20261229142228; always rolls back.
begin;
create temp table maintenance_subjects(role_key text, uid uuid, sid uuid, aal text, before_hash jsonb) on commit drop;
do $s$
declare k text; u uuid; s uuid; f uuid;
begin
 foreach k in array array['owner','forms','membership','usher','events','bbc','editor','prayer','records','communications','library','devotional','media','member_only'] loop
  u:=gen_random_uuid();s:=gen_random_uuid();
  insert into auth.users(id,email,email_confirmed_at,created_at,updated_at,aud,role) values(u,'policy-rehearsal-'||u||'@example.invalid',now(),now(),now(),'authenticated','authenticated');
  if k<>'member_only' then insert into public.admin_roles(user_id,role,assigned_roles) values(u,k,array[k]);end if;
  if k='owner' then
   f:=gen_random_uuid();insert into auth.mfa_factors(id,user_id,friendly_name,factor_type,status,created_at,updated_at) values(f,u,'synthetic-test','totp','verified',now(),now());
   insert into auth.sessions(id,user_id,created_at,updated_at,aal,factor_id) values(s,u,now(),now(),'aal2',f);
  else insert into auth.sessions(id,user_id,created_at,updated_at,aal) values(s,u,now(),now(),'aal1');end if;
  insert into maintenance_subjects values(k,u,s,case when k='owner' then 'aal2' else 'aal1' end,null);
 end loop;
end $s$;
do $s$
declare x record; result jsonb; is_after boolean;
begin
 select exists(select 1 from maintenance_subjects where before_hash is not null) into is_after;
 for x in select * from maintenance_subjects loop
  perform set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',x.uid,'session_id',x.sid,'aal',x.aal)::text,true);
  execute 'set local role authenticated';
  select jsonb_build_object(
  'content',(select md5(coalesce(string_agg(kind||':'||slug,',' order by kind,slug),'')) from public.content),
  'forms',(select md5(coalesce(string_agg(slug::text,',' order by slug::text),'')) from public.forms),
  'members',(select md5(coalesce(string_agg(id::text,',' order by id::text),'')) from public.members),
  'responses',(select md5(coalesce(string_agg(id::text,',' order by id::text),'')) from public.submissions),
  'history',(select md5(coalesce(string_agg(id::text,',' order by id::text),'')) from public.member_change_history)
  ) into result;
  execute 'reset role';
  if is_after then
   if result is distinct from x.before_hash then raise exception 'Role permissions changed: %',x.role_key;end if;
  else update maintenance_subjects set before_hash=result where uid=x.uid;end if;
 end loop;
end $s$;
-- Consolidate same-command permissive RLS policies using their exact existing OR predicates.
-- No predicate is removed, changed or broadened; owner-only deletion policies remain separate.
alter policy "Content authenticated delete" on public."content" to authenticated using ((((( SELECT oasis_private.my_role() AS my_role) = 'owner'::text) OR ((kind <> 'settings'::text) AND (( SELECT oasis_private.my_role() AS my_role) = 'editor'::text)))) OR ((((( SELECT oasis_private.my_role() AS my_role) = 'media'::text) AND (kind = ANY (ARRAY['sermon'::text, 'gallery'::text]))) OR ((( SELECT oasis_private.my_role() AS my_role) = 'devotional'::text) AND (kind = ANY (ARRAY['devotional'::text, 'daily-prayer'::text]))))));
drop policy "Scoped media and prayer content delete" on public."content";
alter policy "Content authenticated insert" on public."content" to authenticated with check ((((( SELECT oasis_private.my_role() AS my_role) = 'owner'::text) OR ((kind <> 'settings'::text) AND (( SELECT oasis_private.my_role() AS my_role) = 'editor'::text)))) OR ((((( SELECT oasis_private.my_role() AS my_role) = 'media'::text) AND (kind = ANY (ARRAY['sermon'::text, 'gallery'::text]))) OR ((( SELECT oasis_private.my_role() AS my_role) = 'devotional'::text) AND (kind = ANY (ARRAY['devotional'::text, 'daily-prayer'::text]))))));
drop policy "Scoped media and prayer content insert" on public."content";
alter policy "Content authenticated read" on public."content" to authenticated using (((published OR ( SELECT oasis_private.can_manage('content'::text) AS can_manage))) OR ((((( SELECT oasis_private.my_role() AS my_role) = 'media'::text) AND (kind = ANY (ARRAY['sermon'::text, 'gallery'::text]))) OR ((( SELECT oasis_private.my_role() AS my_role) = 'devotional'::text) AND (kind = ANY (ARRAY['devotional'::text, 'daily-prayer'::text]))))));
drop policy "Scoped media and prayer content read" on public."content";
alter policy "Content authenticated update" on public."content" to authenticated using ((((( SELECT oasis_private.my_role() AS my_role) = 'owner'::text) OR ((kind <> 'settings'::text) AND (( SELECT oasis_private.my_role() AS my_role) = 'editor'::text)))) OR ((((( SELECT oasis_private.my_role() AS my_role) = 'media'::text) AND (kind = ANY (ARRAY['sermon'::text, 'gallery'::text]))) OR ((( SELECT oasis_private.my_role() AS my_role) = 'devotional'::text) AND (kind = ANY (ARRAY['devotional'::text, 'daily-prayer'::text])))))) with check ((((( SELECT oasis_private.my_role() AS my_role) = 'owner'::text) OR ((kind <> 'settings'::text) AND (( SELECT oasis_private.my_role() AS my_role) = 'editor'::text)))) OR ((((( SELECT oasis_private.my_role() AS my_role) = 'media'::text) AND (kind = ANY (ARRAY['sermon'::text, 'gallery'::text]))) OR ((( SELECT oasis_private.my_role() AS my_role) = 'devotional'::text) AND (kind = ANY (ARRAY['devotional'::text, 'daily-prayer'::text]))))));
drop policy "Scoped media and prayer content update" on public."content";
alter policy "Authenticated form definitions" on public."forms" to authenticated using (((active OR oasis_private.can_manage(category))) OR (((( SELECT oasis_private.my_role() AS my_role) = 'forms'::text) AND (category = ANY (ARRAY['membership'::text, 'visitor'::text, 'event'::text, 'feedback'::text])))) OR (((( SELECT oasis_private.my_role() AS my_role) = 'membership'::text) AND (category = ANY (ARRAY['membership'::text, 'visitor'::text, 'feedback'::text])))) OR (((( SELECT oasis_private.my_role() AS my_role) = 'records'::text) AND (category = ANY (ARRAY['membership'::text, 'visitor'::text, 'feedback'::text])))));
drop policy "Forms reviewer ordinary definitions" on public."forms";
drop policy "Membership follow-up read only definitions" on public."forms";
drop policy "Records manager form read" on public."forms";
alter policy "Membership team history read" on public."member_change_history" to authenticated using ((( SELECT oasis_private.can_manage('membership'::text) AS can_manage)) OR ((( SELECT oasis_private.my_role() AS my_role) = 'records'::text)));
drop policy "Records manager history read" on public."member_change_history";
alter policy "Membership team insert" on public."members" to authenticated with check ((oasis_private.can_manage('membership'::text)) OR ((( SELECT oasis_private.my_role() AS my_role) = 'records'::text)));
drop policy "Records manager member insert" on public."members";
alter policy "Membership team read" on public."members" to authenticated using ((oasis_private.can_manage('membership'::text)) OR ((( SELECT oasis_private.my_role() AS my_role) = 'records'::text)));
drop policy "Records manager member read" on public."members";
alter policy "Membership team update" on public."members" to authenticated using ((oasis_private.can_manage('membership'::text)) OR ((( SELECT oasis_private.my_role() AS my_role) = 'records'::text))) with check ((oasis_private.can_manage('membership'::text)) OR ((( SELECT oasis_private.my_role() AS my_role) = 'records'::text)));
drop policy "Records manager member update" on public."members";
alter policy "Forms reviewer ordinary responses" on public."submissions" to authenticated using ((((( SELECT oasis_private.my_role() AS my_role) = 'forms'::text) AND (category = ANY (ARRAY['membership'::text, 'visitor'::text, 'event'::text, 'feedback'::text])))) OR (((( SELECT oasis_private.my_role() AS my_role) = 'membership'::text) AND (category = ANY (ARRAY['membership'::text, 'visitor'::text, 'feedback'::text])))) OR (oasis_private.can_manage(category)) OR (((( SELECT oasis_private.my_role() AS my_role) = 'records'::text) AND (category = ANY (ARRAY['membership'::text, 'visitor'::text, 'feedback'::text])))));
drop policy "Membership follow-up read only responses" on public."submissions";
drop policy "Private submission read" on public."submissions";
drop policy "Records manager response read" on public."submissions";
alter policy "Private submission review" on public."submissions" to authenticated using ((oasis_private.can_manage(category)) OR (((( SELECT oasis_private.my_role() AS my_role) = 'records'::text) AND (category = ANY (ARRAY['membership'::text, 'visitor'::text, 'feedback'::text]))))) with check (((oasis_private.can_manage(category) AND (status = ANY (ARRAY['new'::text, 'reviewed'::text, 'archived'::text])))) OR (((( SELECT oasis_private.my_role() AS my_role) = 'records'::text) AND (category = ANY (ARRAY['membership'::text, 'visitor'::text, 'feedback'::text])) AND (status = ANY (ARRAY['new'::text, 'reviewed'::text, 'archived'::text])))));
drop policy "Records manager response review" on public."submissions";
do $s$
declare x record; result jsonb; is_after boolean;
begin
 select exists(select 1 from maintenance_subjects where before_hash is not null) into is_after;
 for x in select * from maintenance_subjects loop
  perform set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',x.uid,'session_id',x.sid,'aal',x.aal)::text,true);
  execute 'set local role authenticated';
  select jsonb_build_object(
  'content',(select md5(coalesce(string_agg(kind||':'||slug,',' order by kind,slug),'')) from public.content),
  'forms',(select md5(coalesce(string_agg(slug::text,',' order by slug::text),'')) from public.forms),
  'members',(select md5(coalesce(string_agg(id::text,',' order by id::text),'')) from public.members),
  'responses',(select md5(coalesce(string_agg(id::text,',' order by id::text),'')) from public.submissions),
  'history',(select md5(coalesce(string_agg(id::text,',' order by id::text),'')) from public.member_change_history)
  ) into result;
  execute 'reset role';
  if is_after then
   if result is distinct from x.before_hash then raise exception 'Role permissions changed: %',x.role_key;end if;
  else update maintenance_subjects set before_hash=result where uid=x.uid;end if;
 end loop;
end $s$;
rollback;
