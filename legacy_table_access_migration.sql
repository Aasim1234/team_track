-- Legacy tables were readable by anyone signed in.
--
-- comments, attachments, activity_log, plans and plan_projects belong to the
-- older issues/goals modules and all carry `select ... using (true)`: any
-- account could read every row, including attachment file names and URLs. That
-- was harmless while every account belonged to the same team. It stops being
-- harmless the moment outside testers have logins, so these get the same rule
-- as everything else: you see a row if you are on its project.
--
-- All five tables are empty today (plans holds one orphan row), so nothing
-- anyone can currently see changes.

begin;

-- an issue's project decides who may see what hangs off it
drop policy if exists comments_select on comments;
create policy comments_select on comments for select
  using (exists (select 1 from issues i where i.id = comments.issue_id and has_project_access(i.project_id)));

drop policy if exists attachments_select on attachments;
create policy attachments_select on attachments for select
  using (exists (select 1 from issues i where i.id = attachments.issue_id and has_project_access(i.project_id)));

drop policy if exists attachments_insert on attachments;
create policy attachments_insert on attachments for insert
  with check (
    (select has_permission('projects.edit'))
    and exists (select 1 from issues i where i.id = attachments.issue_id and has_project_access(i.project_id))
  );

drop policy if exists attachments_delete on attachments;
create policy attachments_delete on attachments for delete
  using (
    ((select has_permission('admin.data')) or (select has_permission('projects.edit')))
    and exists (select 1 from issues i where i.id = attachments.issue_id and has_project_access(i.project_id))
  );

-- the old activity feed, scoped like the audit log it was replaced by
drop policy if exists activity_log_select on activity_log;
create policy activity_log_select on activity_log for select
  using (case when project_id is null
              then (select has_permission('users.view'))
              else has_project_access(project_id) end);

-- goals: visible through the projects they are attached to
drop policy if exists plan_projects_select on plan_projects;
create policy plan_projects_select on plan_projects for select
  using (has_project_access(project_id));

drop policy if exists plans_select on plans;
create policy plans_select on plans for select
  using (
    created_by = auth.uid()
    or (select has_permission('users.view'))
    or exists (select 1 from plan_projects pp where pp.plan_id = plans.id and has_project_access(pp.project_id))
  );

-- These three carry a FOR ALL policy as well, and FOR ALL covers SELECT: with
-- projects.edit alone (which an External Tester has, for their own projects)
-- every row was readable through it. Scope it the same way.
drop policy if exists comments_write on comments;
create policy comments_write on comments for all
  using (
    (select has_permission('projects.edit'))
    and exists (select 1 from issues i where i.id = comments.issue_id and has_project_access(i.project_id))
  )
  with check (
    (select has_permission('projects.edit'))
    and exists (select 1 from issues i where i.id = comments.issue_id and has_project_access(i.project_id))
  );

drop policy if exists plan_projects_write on plan_projects;
create policy plan_projects_write on plan_projects for all
  using ((select has_permission('projects.edit')) and has_project_access(project_id))
  with check ((select has_permission('projects.edit')) and has_project_access(project_id));

drop policy if exists plans_write on plans;
create policy plans_write on plans for all
  using (
    (select has_permission('projects.edit'))
    and (created_by = auth.uid()
         or (select has_permission('users.view'))
         or exists (select 1 from plan_projects pp where pp.plan_id = plans.id and has_project_access(pp.project_id)))
  )
  with check ((select has_permission('projects.edit')));

commit;

notify pgrst, 'reload schema';
