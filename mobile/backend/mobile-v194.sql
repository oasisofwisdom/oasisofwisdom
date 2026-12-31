-- Permit the next native release in the existing anonymous aggregated analytics RPC.
do $$
declare def text:=pg_get_functiondef('oasis_private.app_metric_dispatch(text,jsonb)'::regprocedure);
begin
  if strpos(def,'''1.9.4''')>0 then return; end if;
  if strpos(def,'''1.9.0'',''1.9.1'',''1.9.2'',''1.9.3''')=0 then
    raise exception 'Existing metric version validation changed; review before modifying';
  end if;
  execute replace(def,'''1.9.0'',''1.9.1'',''1.9.2'',''1.9.3''','''1.9.0'',''1.9.1'',''1.9.2'',''1.9.3'',''1.9.4''');
end $$;
