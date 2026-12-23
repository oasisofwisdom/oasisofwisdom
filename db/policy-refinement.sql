-- Explicit default deny for admin role assignments; they are managed only by an owner through trusted project administration.
create policy "Admin role assignments deny client access" on public.admin_roles for all to anon,authenticated using(false) with check(false);

-- Separate read and write policies to avoid multiple permissive policies on the same action.
drop policy "Public published content" on public.content;
drop policy "Content editor read all" on public.content;
drop policy "Content editor write" on public.content;
create policy "Published public content" on public.content for select to anon using(published);
create policy "Content authenticated read" on public.content for select to authenticated using(published or (select oasis_private.can_manage('content')));
create policy "Content authenticated insert" on public.content for insert to authenticated with check((select oasis_private.my_role())='owner' or (kind<>'settings' and (select oasis_private.my_role())='editor'));
create policy "Content authenticated update" on public.content for update to authenticated using((select oasis_private.my_role())='owner' or (kind<>'settings' and (select oasis_private.my_role())='editor')) with check((select oasis_private.my_role())='owner' or (kind<>'settings' and (select oasis_private.my_role())='editor'));
create policy "Content authenticated delete" on public.content for delete to authenticated using((select oasis_private.my_role())='owner' or (kind<>'settings' and (select oasis_private.my_role())='editor'));

drop policy "Active form definitions" on public.forms;
drop policy "Form manager access" on public.forms;
drop policy "Form manager write" on public.forms;
create policy "Public active form definitions" on public.forms for select to anon using(active);
create policy "Authenticated form definitions" on public.forms for select to authenticated using(active or oasis_private.can_manage(category));
create policy "Form manager insert" on public.forms for insert to authenticated with check(oasis_private.can_manage(category));
create policy "Form manager update" on public.forms for update to authenticated using(oasis_private.can_manage(category)) with check(oasis_private.can_manage(category));
create policy "Form manager delete" on public.forms for delete to authenticated using(oasis_private.can_manage(category));

drop policy "Public exam schedule" on public.exams;
drop policy "Exam organisers schedule" on public.exams;
create policy "Published exam schedule" on public.exams for select to anon using(published);
create policy "Authenticated exam schedule" on public.exams for select to authenticated using(published or (select oasis_private.can_manage('bbc')));
create policy "Exam organiser insert" on public.exams for insert to authenticated with check((select oasis_private.can_manage('bbc')));
create policy "Exam organiser update" on public.exams for update to authenticated using((select oasis_private.can_manage('bbc'))) with check((select oasis_private.can_manage('bbc')));
create policy "Exam organiser delete" on public.exams for delete to authenticated using((select oasis_private.can_manage('bbc')));
