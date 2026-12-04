-- Async Friends Groups (Training Crew) schema for Supabase
-- Run this once in the Supabase SQL Editor after enabling Anonymous Sign-Ins
-- (Authentication -> Providers -> Anonymous Sign-Ins).

create extension if not exists pgcrypto;

-- 1. Tables -------------------------------------------------------------------

create table if not exists public.groups (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(trim(name)) between 1 and 40),
  invite_code text not null unique check (char_length(invite_code) = 6),
  owner_id uuid not null references auth.users(id) on delete cascade,
  max_members int not null default 20 check (max_members between 2 and 50),
  created_at timestamptz not null default now()
);

create table if not exists public.group_members (
  group_id uuid not null references public.groups(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  display_name text not null check (char_length(trim(display_name)) between 1 and 30),
  role text not null default 'member' check (role in ('owner', 'member')),
  joined_at timestamptz not null default now(),
  primary key (group_id, user_id)
);

create index if not exists idx_group_members_user_id
  on public.group_members(user_id);

create table if not exists public.workout_activities (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  local_session_id int not null,
  display_name text not null check (char_length(trim(display_name)) between 1 and 30),
  program_name text not null default '',
  day_name text not null,
  workout_kind text not null default 'general'
    check (workout_kind in ('strength', 'endurance', 'mobility', 'general')),
  duration_minutes int not null default 0,
  total_sets int not null default 0,
  total_volume_kg double precision not null default 0,
  distance_meters double precision not null default 0,
  top_lift_summary text,
  streak_days int not null default 0,
  finished_at timestamptz not null,
  created_at timestamptz not null default now(),
  unique (group_id, user_id, local_session_id)
);

create index if not exists idx_workout_activities_group_finished
  on public.workout_activities(group_id, finished_at desc);

create table if not exists public.activity_reactions (
  activity_id uuid not null references public.workout_activities(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  emoji text not null check (emoji in ('🔥', '💪', '👏')),
  created_at timestamptz not null default now(),
  primary key (activity_id, user_id, emoji)
);

-- 2. Helper functions ---------------------------------------------------------

create or replace function public.is_group_member(p_group_id uuid)
returns boolean
language sql
security definer
stable
set search_path = public
as $$
  select exists (
    select 1
    from public.group_members gm
    where gm.group_id = p_group_id
      and gm.user_id = auth.uid()
  );
$$;

create or replace function public.generate_invite_code()
returns text
language plpgsql
volatile
set search_path = public, extensions
as $$
declare
  -- Excludes ambiguous characters (0, O, 1, I, L).
  alphabet constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  code text;
  i int;
begin
  loop
    code := '';
    for i in 1..6 loop
      code := code || substr(
        alphabet,
        1 + (get_byte(gen_random_bytes(1), 0) % length(alphabet)),
        1
      );
    end loop;
    exit when not exists (select 1 from public.groups where invite_code = code);
  end loop;
  return code;
end;
$$;

-- 3. Row-Level Security -------------------------------------------------------

alter table public.groups enable row level security;
alter table public.group_members enable row level security;
alter table public.workout_activities enable row level security;
alter table public.activity_reactions enable row level security;

drop policy if exists "members read groups" on public.groups;
create policy "members read groups"
  on public.groups for select
  using (public.is_group_member(id));

drop policy if exists "owner updates group" on public.groups;
create policy "owner updates group"
  on public.groups for update
  using (owner_id = auth.uid());

drop policy if exists "owner deletes group" on public.groups;
create policy "owner deletes group"
  on public.groups for delete
  using (owner_id = auth.uid());

drop policy if exists "members read group_members" on public.group_members;
create policy "members read group_members"
  on public.group_members for select
  using (public.is_group_member(group_id));

drop policy if exists "member updates own display_name" on public.group_members;
create policy "member updates own display_name"
  on public.group_members for update
  using (user_id = auth.uid());

drop policy if exists "member leaves or owner removes" on public.group_members;
create policy "member leaves or owner removes"
  on public.group_members for delete
  using (
    user_id = auth.uid()
    or exists (
      select 1 from public.groups g
      where g.id = group_id and g.owner_id = auth.uid()
    )
  );

drop policy if exists "members read activities" on public.workout_activities;
create policy "members read activities"
  on public.workout_activities for select
  using (public.is_group_member(group_id));

drop policy if exists "members insert own activities" on public.workout_activities;
create policy "members insert own activities"
  on public.workout_activities for insert
  with check (user_id = auth.uid() and public.is_group_member(group_id));

drop policy if exists "members update own activities" on public.workout_activities;
create policy "members update own activities"
  on public.workout_activities for update
  using (user_id = auth.uid());

drop policy if exists "members delete own activities" on public.workout_activities;
create policy "members delete own activities"
  on public.workout_activities for delete
  using (user_id = auth.uid());

drop policy if exists "members read reactions" on public.activity_reactions;
create policy "members read reactions"
  on public.activity_reactions for select
  using (
    exists (
      select 1 from public.workout_activities wa
      where wa.id = activity_id and public.is_group_member(wa.group_id)
    )
  );

drop policy if exists "members insert own reactions" on public.activity_reactions;
create policy "members insert own reactions"
  on public.activity_reactions for insert
  with check (
    user_id = auth.uid()
    and exists (
      select 1 from public.workout_activities wa
      where wa.id = activity_id and public.is_group_member(wa.group_id)
    )
  );

drop policy if exists "members delete own reactions" on public.activity_reactions;
create policy "members delete own reactions"
  on public.activity_reactions for delete
  using (user_id = auth.uid());

-- 4. RPC Functions (SECURITY DEFINER) -----------------------------------------

create or replace function public.create_group(
  p_name text,
  p_display_name text
)
returns public.groups
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_group public.groups;
begin
  if v_uid is null then
    raise exception 'Not authenticated';
  end if;

  insert into public.groups (name, invite_code, owner_id)
  values (trim(p_name), public.generate_invite_code(), v_uid)
  returning * into v_group;

  insert into public.group_members (group_id, user_id, display_name, role)
  values (v_group.id, v_uid, trim(p_display_name), 'owner');

  return v_group;
end;
$$;

create or replace function public.join_group_by_code(
  p_code text,
  p_display_name text
)
returns public.groups
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_normalized text := upper(regexp_replace(trim(p_code), '[^A-Za-z0-9]', '', 'g'));
  v_group public.groups;
  v_count int;
begin
  if v_uid is null then
    raise exception 'Not authenticated';
  end if;

  select * into v_group
  from public.groups
  where invite_code = v_normalized;

  if not found then
    raise exception 'Group not found for invite code';
  end if;

  if exists (
    select 1 from public.group_members
    where group_id = v_group.id and user_id = v_uid
  ) then
    update public.group_members
    set display_name = trim(p_display_name)
    where group_id = v_group.id and user_id = v_uid;
    return v_group;
  end if;

  select count(*) into v_count
  from public.group_members
  where group_id = v_group.id;

  if v_count >= v_group.max_members then
    raise exception 'This group is full';
  end if;

  insert into public.group_members (group_id, user_id, display_name, role)
  values (v_group.id, v_uid, trim(p_display_name), 'member');

  return v_group;
end;
$$;

create or replace function public.rotate_invite_code(p_group_id uuid)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_new_code text;
begin
  if not exists (
    select 1 from public.groups
    where id = p_group_id and owner_id = auth.uid()
  ) then
    raise exception 'Only the group owner can rotate the invite code';
  end if;

  v_new_code := public.generate_invite_code();
  update public.groups
  set invite_code = v_new_code
  where id = p_group_id;

  return v_new_code;
end;
$$;

create or replace function public.delete_my_cloud_data()
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'Not authenticated';
  end if;

  delete from public.activity_reactions where user_id = v_uid;
  delete from public.workout_activities where user_id = v_uid;
  delete from public.group_members where user_id = v_uid;
  delete from public.groups where owner_id = v_uid;
end;
$$;

-- 5. Grants -------------------------------------------------------------------

grant usage on schema public to anon, authenticated;

grant select, update, delete on table public.groups to authenticated;
grant select, update, delete on table public.group_members to authenticated;
grant select, insert, update, delete on table public.workout_activities to authenticated;
grant select, insert, delete on table public.activity_reactions to authenticated;

revoke all on function public.is_group_member(uuid) from public;
grant execute on function public.is_group_member(uuid) to authenticated;

revoke all on function public.create_group(text, text) from public;
grant execute on function public.create_group(text, text) to authenticated;

revoke all on function public.join_group_by_code(text, text) from public;
grant execute on function public.join_group_by_code(text, text) to authenticated;

revoke all on function public.rotate_invite_code(uuid) from public;
grant execute on function public.rotate_invite_code(uuid) to authenticated;

revoke all on function public.delete_my_cloud_data() from public;
grant execute on function public.delete_my_cloud_data() to authenticated;
