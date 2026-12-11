-- Outside testers get their own projects, and nothing of ours.
--
-- The gap this closes: handle_new_user() put every new account into every
-- existing project. Anyone who signed up landed inside the VMS project and
-- could read its 881 test cases, take them and record results.
--
-- Everything else was already project-scoped — every policy reads
-- has_project_access(project_id), which is "a member of that project, or an app
-- Admin" — so this migration works with that grain rather than against it:
--
--   handle_new_user      a new account joins nothing. It waits for an Admin.
--   role 'partner'       External Tester: may create and run its own projects,
--                        and has none of users.*, roles.manage or admin.*.
--   is_project_admin()   the owner of a project, which is who may invite to it.
--   add_project_member   invite by email, for your own project only.
--   profiles             a person is visible to those who share a project with
--                        them, and to Admins/Managers — not to the whole app.
--   audit_log            entries that belong to no project (accounts, roles)
--                        are Admin business, not everyone's.
--   projects.created_by  stamped from the caller, never taken from the client.
--
-- Nothing here changes an existing membership, role or project.

begin;

-- --------------------------------------------------------- the new role ---

-- is_system, like the four built-ins: its permissions are a security boundary,
-- so they are set here rather than editable in the Roles screen.
insert into roles (key, name, description, is_system)
values ('partner', 'External Tester',
        'Creates and runs their own projects. Cannot see, join or be assigned work in anyone else''s.',
        true)
on conflict (key) do nothing;

insert into role_permissions (role_id, permission_key)
select r.id, k
  from roles r
  cross join unnest(array[
    -- their own projects, start to finish
    'projects.create', 'projects.view', 'projects.edit', 'projects.delete',
    'test_plans.view', 'test_plans.create', 'test_plans.edit', 'test_plans.delete', 'test_plans.close',
    'test_cases.view', 'test_cases.create', 'test_cases.edit', 'test_cases.delete',
    'test_cases.execute', 'test_cases.execute_any', 'test_cases.assign', 'test_cases.self_assign',
    'test_runs.view', 'test_runs.create', 'test_runs.edit', 'test_runs.delete',
    'test_runs.execute', 'test_runs.update_results',
    'releases.manage',
    'reports.view', 'reports.create', 'reports.export',
    -- the activity log of their own project; entries with no project are
    -- excluded by the policy further down
    'admin.audit_logs'
  ]) as k
 where r.key = 'partner'
on conflict (role_id, permission_key) do nothing;

-- ------------------------------------------------- a new account waits ----

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  -- A profile, and nothing else. Joining a project is an Admin's decision:
  -- signup is open, so whoever arrives here has not been vouched for yet.
  insert into public.profiles (id, name, email, role_id)
  values (
    new.id,
    coalesce(new.raw_user_meta_data->>'name', split_part(new.email, '@', 1)),
    new.email,
    (select id from public.roles where key = 'tester')
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

-- ------------------------------------------------------------ helpers -----

-- Who owns a project. SECURITY DEFINER so a policy on project_members can ask
-- about project_members without recursing through its own policy.
create or replace function public.is_project_admin(p_project_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from project_members
     where project_id = p_project_id and user_id = auth.uid() and role = 'admin')
$$;

-- Two people share a project when both are members of it.
create or replace function public.shares_project_with(p_user uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from project_members mine
      join project_members theirs on theirs.project_id = mine.project_id
     where mine.user_id = auth.uid() and theirs.user_id = p_user)
$$;

revoke all on function public.is_project_admin(uuid) from public, anon;
revoke all on function public.shares_project_with(uuid) from public, anon;
grant execute on function public.is_project_admin(uuid) to authenticated, service_role;
grant execute on function public.shares_project_with(uuid) to authenticated, service_role;

-- ---------------------------------------------------------- who is who ----

-- Was: every signed-in account could read every name and email.
drop policy if exists profiles_select on profiles;
create policy profiles_select on profiles for select
  using (
    id = auth.uid()
    or shares_project_with(id)
    or (select has_permission('users.view'))
  );

-- ------------------------------------------- membership of your project ---

-- Admins keep the app-wide controls (users.add / users.edit); a project's own
-- admin may now manage that project, and only that project.
drop policy if exists project_members_insert on project_members;
create policy project_members_insert on project_members for insert
  with check ((select has_permission('users.add')) or is_project_admin(project_id));

drop policy if exists project_members_update on project_members;
create policy project_members_update on project_members for update
  using ((select has_permission('users.edit')) or is_project_admin(project_id));

drop policy if exists project_members_delete on project_members;
create policy project_members_delete on project_members for delete
  using ((select has_permission('users.edit')) or is_project_admin(project_id));

-- --------------------------------------------------- invite and remove ----

-- Invite by email: the lookup runs as the definer, so it works without the
-- whole user list being readable.
create or replace function public.add_project_member(p_project_id uuid, p_email text, p_role text default 'tester')
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_actor uuid := auth.uid();
  v_project projects;
  v_user profiles;
  v_role text := lower(btrim(coalesce(p_role, 'tester')));
begin
  if v_actor is null then
    raise exception 'Sign in to add members.';
  end if;

  select * into v_project from projects where id = p_project_id;
  if v_project.id is null then
    raise exception 'That project no longer exists.';
  end if;
  if not (is_project_admin(p_project_id) or has_permission('users.add')) then
    raise exception 'Only this project''s admin can add members to it.';
  end if;
  if v_role not in ('admin', 'lead', 'tester') then
    raise exception 'Choose Admin, Lead or Tester.';
  end if;

  select * into v_user from profiles where lower(email) = lower(btrim(coalesce(p_email, '')));
  if v_user.id is null then
    -- Deliberately not "no such account": this is the one place a project admin
    -- could probe for addresses, and the answer is the same either way.
    raise exception 'No one with that email has an account here yet. Ask an Admin to create it first.';
  end if;

  if exists (select 1 from project_members where project_id = p_project_id and user_id = v_user.id) then
    raise exception '% is already a member of this project.', coalesce(nullif(v_user.name, ''), v_user.email);
  end if;

  insert into project_members (project_id, user_id, role) values (p_project_id, v_user.id, v_role);

  return jsonb_build_object(
    'userId', v_user.id, 'name', coalesce(nullif(v_user.name, ''), v_user.email),
    'email', v_user.email, 'role', v_role, 'project', v_project.name);
end;
$$;

create or replace function public.remove_project_member(p_project_id uuid, p_user_id uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_actor uuid := auth.uid();
  v_label text;
  v_admins integer;
  v_role text;
begin
  if v_actor is null then
    raise exception 'Sign in to remove members.';
  end if;
  if not (is_project_admin(p_project_id) or has_permission('users.edit')) then
    raise exception 'Only this project''s admin can remove its members.';
  end if;

  select role into v_role from project_members where project_id = p_project_id and user_id = p_user_id;
  if v_role is null then
    raise exception 'That person is not a member of this project.';
  end if;

  if v_role = 'admin' then
    select count(*) into v_admins from project_members
     where project_id = p_project_id and role = 'admin';
    if v_admins <= 1 then
      raise exception 'A project needs an admin. Make someone else admin first.';
    end if;
  end if;

  delete from project_members where project_id = p_project_id and user_id = p_user_id;
  select coalesce(nullif(name, ''), email) into v_label from profiles where id = p_user_id;
  return jsonb_build_object('userId', p_user_id, 'name', coalesce(v_label, 'That user'));
end;
$$;

revoke all on function public.add_project_member(uuid, text, text) from public, anon;
revoke all on function public.remove_project_member(uuid, uuid) from public, anon;
grant execute on function public.add_project_member(uuid, text, text) to authenticated;
grant execute on function public.remove_project_member(uuid, uuid) to authenticated;

-- ------------------------------------------------------- activity log -----

-- Entries that belong to no project — accounts created, roles granted — are
-- about the workspace itself, so they stay with the people who run it.
drop policy if exists audit_log_select on audit_log;
create policy audit_log_select on audit_log for select
  using (
    (select has_permission('admin.audit_logs'))
    and case when project_id is null
             then (select has_permission('users.view'))
             else has_project_access(project_id) end
  );

-- --------------------------------------------------- a project's owner ----

-- created_by decides who becomes the project's admin, so it comes from the
-- session rather than from whatever the client posted.
create or replace function public.set_project_creator()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null then
    new.created_by := auth.uid();
  end if;
  return new;
end;
$$;

drop trigger if exists trg_set_project_creator on projects;
create trigger trg_set_project_creator before insert on projects
  for each row execute function set_project_creator();

commit;

notify pgrst, 'reload schema';
