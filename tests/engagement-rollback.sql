begin;
do $$
declare u uuid:=gen_random_uuid(); v uuid:=gen_random_uuid(); d date:=(now() at time zone 'Africa/Lagos')::date; r jsonb;
begin
 insert into auth.users(id,email,email_confirmed_at,role,aud,raw_app_meta_data,raw_user_meta_data,created_at,updated_at) values(u,'test-engagement-'||u||'@example.invalid',now(),'authenticated','authenticated','{}','{}',now(),now()),(v,'test-engagement-'||v||'@example.invalid',now(),'authenticated','authenticated','{}','{}',now(),now());
 insert into oasis_private.portal_accounts(user_id,display_name,state) values(u,'Synthetic engagement test','approved'),(v,'Synthetic unrelated account','approved');
 perform set_config('request.jwt.claim.sub',u::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'role','authenticated','aal','aal1')::text,true);
 r:=public.oasis_engagement('status');if (r->>'checked_in')::boolean or (r->>'streak')::int<>0 then raise exception 'Expected empty streak';end if;
 perform public.oasis_engagement('checkin');r:=public.oasis_engagement('checkin');if (r->>'streak')::int<>1 then raise exception 'Duplicate check-in';end if;
 insert into oasis_private.engagement_days(user_id,day) values(u,d-2);
 r:=public.oasis_engagement('restore');if (r->>'streak')::int<>3 then raise exception 'Restore failed';end if;
 perform public.oasis_engagement('preference','{"enabled":true}');perform public.oasis_engagement('record','{"kind":"audio","item":"synthetic-sermon"}');perform public.oasis_engagement('record','{"kind":"audio","item":"synthetic-sermon"}');
 r:=public.oasis_engagement('wrapped',jsonb_build_object('year',extract(year from d)::int));if (r->>'audio_sermons')::int<>1 then raise exception 'Duplicate media counted';end if;
 perform set_config('request.jwt.claim.sub',v::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',v,'role','authenticated','aal','aal1')::text,true);
 r:=public.oasis_engagement('status');if (r->>'checked_in')::boolean or (r->>'wrapped_enabled')::boolean then raise exception 'Cross-account leak';end if;
end $$;
rollback;
