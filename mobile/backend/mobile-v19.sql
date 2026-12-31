-- Account-private journals and minimal anonymous app metrics. No user identifiers in metrics.
create table if not exists oasis_private.personal_journal (
 id uuid primary key default gen_random_uuid(), user_id uuid not null references auth.users(id) on delete cascade,
 kind text not null check(kind in ('note','verse')), ref text not null default '' check(length(ref)<=120),
 title text not null default '' check(length(title)<=180), body text not null default '' check(length(body)<=20000),
 color text not null default '' check(color in ('','gold','green','blue','rose')), bookmarked boolean not null default false,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create unique index if not exists personal_journal_verse_unique on oasis_private.personal_journal(user_id,ref) where kind='verse';
create index if not exists personal_journal_owner on oasis_private.personal_journal(user_id,updated_at desc);
alter table oasis_private.personal_journal enable row level security;
revoke all on oasis_private.personal_journal from public,anon,authenticated;
create or replace function oasis_private.personal_journal_dispatch(a text,p jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); row_id uuid; k text; r text; t text; b text; c text; bm boolean; old_row oasis_private.personal_journal%rowtype; inserted oasis_private.personal_journal%rowtype;
begin
 if u is null or not oasis_private.mfa_ok() or not exists(select 1 from auth.users x join oasis_private.portal_accounts pa on pa.user_id=x.id where x.id=u and x.email_confirmed_at is not null and not coalesce(x.is_anonymous,false) and pa.state<>'declined') then raise exception 'Verified My Oasis account required' using errcode='42501';end if;
 if jsonb_typeof(p) is distinct from 'object' or octet_length(p::text)>90000 then raise exception 'Invalid request';end if;
 if a='list' then return coalesce((select jsonb_agg(to_jsonb(j)-'user_id' order by j.updated_at desc) from (select * from oasis_private.personal_journal where user_id=u order by updated_at desc limit 1000)j),'[]'::jsonb);end if;
 if coalesce(p->>'id','')<>'' then row_id:=(p->>'id')::uuid;select * into old_row from oasis_private.personal_journal where user_id=u and id=row_id for update;if not found then raise exception 'Note unavailable' using errcode='42501';end if;
  if nullif(p->>'expected_updated_at','') is null or old_row.updated_at is distinct from (p->>'expected_updated_at')::timestamptz then raise exception 'This item changed on another device. Refresh and try again.';end if;
 end if;
 if a='delete' then if row_id is null then raise exception 'Choose an item';end if;delete from oasis_private.personal_journal where user_id=u and id=row_id;return '{"ok":true}';end if;
 if a<>'save' then raise exception 'Unknown journal action';end if;
 k:=coalesce(p->>'kind','note');r:=coalesce(p->>'ref','');t:=trim(coalesce(p->>'title',''));b:=coalesce(p->>'body','');c:=coalesce(p->>'color','');bm:=coalesce((p->>'bookmarked')::boolean,false);
 if k not in ('note','verse') or length(t)>180 or length(b)>20000 or c not in ('','gold','green','blue','rose') or length(r)>120 then raise exception 'Invalid journal values';end if;
 if k='verse' and r !~ '^[a-z]{2,8}:[A-Z0-9]{2,8}:[0-9]{1,3}:[0-9]{1,3}[a-z]?(-[0-9]{1,3}[a-z]?)?$' then raise exception 'Invalid verse reference';end if;
 if k='note' and (t='' or trim(b)='') then raise exception 'Add a title and note text';end if;
 if row_id is not null then
  if old_row.kind is distinct from k or old_row.ref is distinct from r then raise exception 'Cannot change the original item reference';end if;
  update oasis_private.personal_journal set title=t,body=b,color=c,bookmarked=bm,updated_at=clock_timestamp() where id=row_id and user_id=u returning * into inserted;
 else
  perform pg_advisory_xact_lock(hashtextextended(u::text,19));
  if (select count(*) from oasis_private.personal_journal where user_id=u)>=1000 then raise exception 'Journal limit reached. Remove an older item.';end if;
  insert into oasis_private.personal_journal(user_id,kind,ref,title,body,color,bookmarked) values(u,k,r,t,b,c,bm) returning * into inserted;
 end if;
 return to_jsonb(inserted)-'user_id';
end $$;
revoke all on function oasis_private.personal_journal_dispatch(text,jsonb) from public,anon;
grant execute on function oasis_private.personal_journal_dispatch(text,jsonb) to authenticated;
create or replace function public.oasis_personal_journal(action text,payload jsonb default '{}'::jsonb)
returns jsonb language sql set search_path='' as $$select oasis_private.personal_journal_dispatch(action,payload)$$;
revoke all on function public.oasis_personal_journal(text,jsonb) from public,anon;
grant execute on function public.oasis_personal_journal(text,jsonb) to authenticated;

create table if not exists oasis_private.app_daily_metrics (
 day date not null, client text not null check(client in ('android','ios','pwa')), version text not null,
 event text not null check(event in ('launch','home','media','grow','events','profile','search','notes','bible','calendar','resume','js_error')),
 total integer not null default 1 check(total between 1 and 100000),primary key(day,client,version,event)
);
alter table oasis_private.app_daily_metrics enable row level security;
revoke all on oasis_private.app_daily_metrics from public,anon,authenticated;
create or replace function oasis_private.app_metric_dispatch(a text,p jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare d date:=(now() at time zone 'Africa/Lagos')::date;cl text:=p->>'client';ver text:=p->>'version';ev text:=p->>'event';f date;
begin
 if jsonb_typeof(p) is distinct from 'object' or octet_length(p::text)>500 then raise exception 'Invalid request';end if;
 if a='record' then
  if cl not in ('android','ios','pwa') or ver is null or ver not in ('1.9.0') or ev not in ('launch','home','media','grow','events','profile','search','notes','bible','calendar','resume','js_error') or cl is null or ev is null then raise exception 'Invalid metric';end if;
  insert into oasis_private.app_daily_metrics(day,client,version,event) values(d,cl,ver,ev)
   on conflict(day,client,version,event) do update set total=least(oasis_private.app_daily_metrics.total+1,100000);
  return '{"ok":true}';
 elsif a='report' then
  if auth.uid() is null or oasis_private.my_role() is distinct from 'owner' or not oasis_private.mfa_ok() then raise exception 'Full access administrator required' using errcode='42501';end if;
  f:=greatest(d-89,coalesce((p->>'from')::date,d-29));
  return coalesce((select jsonb_agg(to_jsonb(j) order by j.client,j.event) from (select client,event,sum(total) total from oasis_private.app_daily_metrics where day between f and d group by client,event)j),'[]'::jsonb);
 end if;
 raise exception 'Unknown analytics action';
end $$;
revoke all on function oasis_private.app_metric_dispatch(text,jsonb) from public;
grant execute on function oasis_private.app_metric_dispatch(text,jsonb) to anon,authenticated;
create or replace function public.oasis_app_metrics(action text,payload jsonb default '{}'::jsonb)
returns jsonb language sql set search_path='' as $$ select oasis_private.app_metric_dispatch(action,payload) $$;
revoke all on function public.oasis_app_metrics(text,jsonb) from public;
grant execute on function public.oasis_app_metrics(text,jsonb) to anon,authenticated;
