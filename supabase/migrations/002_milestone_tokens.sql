-- Milestone Reward Tokens (Calibrated Foundry Plates) for Training Crew
-- Run this once in the Supabase SQL Editor after 001_friends_groups.sql.

-- 1. Member & Activity Columns ------------------------------------------------

alter table public.group_members
  add column if not exists total_workouts integer not null default 0;

alter table public.group_members
  add column if not exists earned_milestones integer[] not null default '{}';

alter table public.workout_activities
  add column if not exists total_workouts integer not null default 0;

alter table public.workout_activities
  add column if not exists earned_milestones integer[] not null default '{}';

alter table public.workout_activities
  add column if not exists unlocked_milestone integer;

-- 2. Scoped Milestone Sync RPC ------------------------------------------------
-- Existing group_members UPDATE RLS covers display_name; this SECURITY DEFINER
-- RPC lets an authenticated member update only their own milestone fields
-- without broadening table-wide UPDATE policies (e.g. role stays immutable).

create or replace function public.sync_member_milestones(
  p_group_id uuid,
  p_total_workouts integer,
  p_earned_milestones integer[]
)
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

  if not exists (
    select 1
    from public.group_members gm
    where gm.group_id = p_group_id
      and gm.user_id = v_uid
  ) then
    raise exception 'Not a member of this group';
  end if;

  update public.group_members
  set
    total_workouts = greatest(
      total_workouts,
      greatest(coalesce(p_total_workouts, 0), 0)
    ),
    earned_milestones = array(
      select distinct m
      from unnest(
        coalesce(earned_milestones, '{}') ||
        coalesce(p_earned_milestones, '{}')
      ) as m
      where m in (1, 5, 10, 25, 50, 75, 100)
         or (m >= 150 and m % 50 = 0)
      order by m
    )
  where group_id = p_group_id
    and user_id = v_uid;
end;
$$;

revoke all on function public.sync_member_milestones(uuid, integer, integer[]) from public;
grant execute on function public.sync_member_milestones(uuid, integer, integer[]) to authenticated;
