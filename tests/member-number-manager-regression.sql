-- Run as the database owner, never as a member. Synthetic rows and changes roll back.
do $test$
declare a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); na bigint; nb bigint; free bigint; numbers bigint[]; before_a jsonb; before_b jsonb; p jsonb; result jsonb; next_no bigint; rejected boolean; h int;
begin
 begin
  perform pg_advisory_xact_lock(hashtextextended('oasis_member_number',0));
  select array_agg(n order by n) into numbers from generate_series(11,(select last_value from oasis_private.member_number_seq)) n
  where not exists(select 1 from public.members where membership_number=n) and not oasis_private.number_pending_registration(n) and not exists(select 1 from oasis_private.member_number_reservations where number=n);
  if coalesce(cardinality(numbers),0)<3 then raise exception 'Need three unused numbers below sequence for rollback test';end if;
  na:=numbers[1];nb:=numbers[2];free:=numbers[3];
  insert into public.members(id,full_name,membership_number) values(a,'Number regression fixture A '||a::text,na),(b,'Number regression fixture B '||b::text,nb);
  select to_jsonb(m)-'membership_number'-'updated_at' into before_a from public.members m where id=a;
  select to_jsonb(m)-'membership_number'-'updated_at' into before_b from public.members m where id=b;
  p:=jsonb_build_object('member_id',a,'expected_number',na,'target_number',free,'reason','Synthetic regression test');
  result:=oasis_private.apply_member_number_action('reassign',p,null);
  if (select membership_number from public.members where id=a)<>free then raise exception 'Reassign failed';end if;
  rejected:=false;
  begin perform oasis_private.apply_member_number_action('reassign',p,null);exception when others then rejected:=true;end;
  if not rejected then raise exception 'Stale edit accepted';end if;
  p:=jsonb_build_object('member_id',a,'expected_number',free,'target_number',nb,'reason','Synthetic regression test','other_member_id',b,'other_expected_number',nb);
  rejected:=false;
  begin perform oasis_private.apply_member_number_action('reassign',p,null);exception when others then rejected:=true;end;
  if not rejected then raise exception 'Occupied number accepted';end if;
  result:=oasis_private.apply_member_number_action('swap',p,null);
  if (select membership_number from public.members where id=a)<>nb or (select membership_number from public.members where id=b)<>free then raise exception 'Swap failed';end if;
  p:=jsonb_build_object('member_id',a,'expected_number',nb,'target_number',free,'reason','Synthetic regression test','other_member_id',b,'other_expected_number',free,'replacement_number',na);
  result:=oasis_private.apply_member_number_action('replace',p,null);
  if (select membership_number from public.members where id=a)<>free or (select membership_number from public.members where id=b)<>na then raise exception 'Replace failed';end if;
  if before_a is distinct from (select to_jsonb(m)-'membership_number'-'updated_at' from public.members m where id=a) or before_b is distinct from (select to_jsonb(m)-'membership_number'-'updated_at' from public.members m where id=b) then raise exception 'Unexpected member field changed';end if;
  select count(*) into h from public.member_change_history where member_id in(a,b) and changes ? 'membership_number_operation';
  if h<>5 then raise exception 'Number change history mismatch: %',h;end if;
  next_no:=oasis_private.next_ordinary_number_preview();
  result:=oasis_private.apply_member_number_action('reserve',jsonb_build_object('number',next_no,'reason','Synthetic reservation test'),null);
  if oasis_private.number_available_automatically(next_no) or oasis_private.next_ordinary_number_preview()<=next_no then raise exception 'Reserved number not skipped';end if;
  result:=oasis_private.apply_member_number_action('release',jsonb_build_object('number',next_no,'reason','Synthetic release test'),null);
  if oasis_private.next_ordinary_number_preview()<>next_no then raise exception 'Release failed';end if;
  rejected:=false;
  begin perform oasis_private.apply_member_number_action('release',jsonb_build_object('number',1,'reason','Synthetic blocked release'),null);exception when others then rejected:=true;end;
  if not rejected then raise exception 'Permanent reservation released';end if;
  rejected:=false;
  begin perform public.oasis_manage_member_numbers('reserve',jsonb_build_object('number',next_no,'reason','Synthetic unauthorized request'));exception when insufficient_privilege then rejected:=true;end;
  if not rejected then raise exception 'Unauthorized RPC accepted';end if;
  raise sqlstate 'Z0001' using message='Rollback successful synthetic tests';
 exception when sqlstate 'Z0001' then null;
 end;
end $test$;
select 'passed: reassign, swap, replace, record invariance, history, reservation skip and release, stale and occupied guards, no-session rejection' as result,
 count(*) as members,count(distinct membership_number) as unique_numbers,md5(string_agg(md5(to_jsonb(m)::text),'' order by id)) as fingerprint,(select last_value from oasis_private.member_number_seq) as sequence,(select count(*) from oasis_private.member_number_reservations) reserved from public.members m;
