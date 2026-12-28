begin;
-- A generic account notice contains no names, case type, title, or confidential message.
-- Existing inbox/device preferences govern delivery; no email is requested.
create function oasis_private.leadership_share_notice() returns trigger language plpgsql security definer set search_path='' as $$
declare recipient uuid; item uuid; k text;
begin
 if tg_table_name='leadership_care_assignments' then
  if not exists(select 1 from oasis_private.leadership_care c where c.id=new.case_id and not c.archived) then return new; end if;
  recipient:=new.user_id; item:=new.case_id; k:='care';
 elsif tg_table_name='leadership_document_grants' then
  if not exists(select 1 from oasis_private.leadership_documents d where d.id=new.document_id and d.ready and not d.archived) then return new; end if;
  recipient:=new.user_id; item:=new.document_id; k:='document';
 elsif tg_table_name='leadership_documents' then
  if not new.ready or old.ready or new.archived then return new;end if;
  for recipient in select dg.user_id from oasis_private.leadership_document_grants dg where dg.document_id=new.id loop
   if oasis_private.leadership_eligible(recipient) then
    perform oasis_private.connect_notice('leadership:document:'||new.id::text||':'||recipient::text,recipient,null,'account','Private leadership update','A private item has been shared with you. Sign in and open Private leadership inbox to review it.',false);
   end if;
  end loop;
  return new;
 else return new;
 end if;
 if oasis_private.leadership_eligible(recipient) then
  perform oasis_private.connect_notice('leadership:'||k||':'||item::text||':'||recipient::text,recipient,null,'account','Private leadership update','A private item has been shared with you. Sign in and open Private leadership inbox to review it.',false);
 end if;
 return new;
end $$;
revoke all on function oasis_private.leadership_share_notice() from public,anon,authenticated;
create trigger leadership_care_alert after insert on oasis_private.leadership_care_assignments for each row execute function oasis_private.leadership_share_notice();
create trigger leadership_doc_grant_alert after insert on oasis_private.leadership_document_grants for each row execute function oasis_private.leadership_share_notice();
create trigger leadership_doc_ready_alert after update of ready on oasis_private.leadership_documents for each row execute function oasis_private.leadership_share_notice();
commit;
