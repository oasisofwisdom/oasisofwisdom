-- Retain devotional content and member progress in the existing encrypted operations snapshot.
do $patch$ declare def text; patched text; begin
 select pg_get_functiondef('oasis_private.backup_capture()'::regprocedure) into def;
 if position('''oasis_private.devotionals''' in def)>0 then return;end if;
 patched:=replace(def,'''oasis_private.library_settings''','''oasis_private.library_settings'',''oasis_private.devotionals'',''oasis_private.devotional_reading'',''oasis_private.devotional_preferences'',''oasis_private.devotional_settings'',''oasis_private.devotional_activity''');
 if patched=def then raise exception 'Backup manifest changed; review before patching';end if;
 execute patched;
end $patch$;