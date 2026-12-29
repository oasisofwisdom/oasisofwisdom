-- Schedule a special devotional or batch without discarding approved future entries.
do $migration$
declare def text; patched text; old text; replacement text;
begin
 select pg_get_functiondef('oasis_private.devotional_dispatch(text,jsonb)'::regprocedure) into def;
 old:=$old$  f:=nullif(p->>'start_day','')::date;if f is null or f<dt then raise exception 'Choose today or a future starting date';end if;
  for item in select value from jsonb_array_elements(p->'ids') loop$old$;
 replacement:=$new$  f:=nullif(p->>'start_day','')::date;if f is null or f<dt then raise exception 'Choose today or a future starting date';end if;
  if coalesce(p->>'mode','open') not in ('open','insert') then raise exception 'Invalid scheduling mode';end if;
  -- Serialize approval, date changes and publication operations with this short transaction.
  lock table oasis_private.devotionals in share row exclusive mode;
  if coalesce(p->>'mode','open')='insert' then
   if f<=dt then raise exception 'Insertions must start tomorrow or later; today is protected';end if;
   if exists(select 1 from oasis_private.devotionals where state='approved' and publish_day>=f and notified_at is not null) then raise exception 'Cannot move an already notified devotional';end if;
   if coalesce((p->>'expected_shifted')::int,-1)<>(select count(*) from oasis_private.devotionals where state='approved' and publish_day>=f) then raise exception 'Schedule has changed. Refresh and review the affected dates.';end if;
   -- Move latest first to avoid collisions with the unique approved-day index.
   for mid in select id from oasis_private.devotionals where state='approved' and publish_day>=f order by publish_day desc loop
    update oasis_private.devotionals set publish_day=publish_day+jsonb_array_length(p->'ids'),updated_at=now() where id=mid;
   end loop;
  end if;
  for item in select value from jsonb_array_elements(p->'ids') loop$new$;
 patched:=replace(def,old,replacement);
 if patched=def then raise exception 'Devotional dispatch has changed; review before applying';end if;
 execute patched;
end
$migration$;
