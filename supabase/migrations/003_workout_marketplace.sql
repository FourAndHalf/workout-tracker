-- Workout Marketplace schema for Supabase
-- Run after 001_friends_groups.sql and 002_milestone_tokens.sql.

create extension if not exists pgcrypto;

-- 1. Tables -------------------------------------------------------------------

create table if not exists public.marketplace_tracks (
  id uuid primary key default gen_random_uuid(),
  author_id uuid not null references auth.users(id) on delete cascade,
  author_display_name text not null check (char_length(trim(author_display_name)) between 1 and 40),
  title text not null check (char_length(trim(title)) between 2 and 80),
  description text not null default '' check (char_length(description) <= 1000),
  track_kind text not null default 'program' check (track_kind in ('program', 'split')),
  is_repeating_split boolean not null default false,
  setting text check (setting is null or setting in ('gym', 'home', 'both')),
  level text check (level is null or level in ('Beginner', 'Intermediate', 'Advanced')),
  days_per_week int not null default 1 check (days_per_week between 1 and 7),
  duration_weeks int not null default 1 check (duration_weeks between 1 and 52),
  tags text[] not null default '{}' check (coalesce(array_length(tags, 1), 0) <= 10),
  latest_version int not null default 1 check (latest_version >= 1),
  import_count int not null default 0 check (import_count >= 0),
  report_count int not null default 0 check (report_count >= 0),
  status text not null default 'published' check (status in ('published', 'hidden', 'removed')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.marketplace_track_versions (
  id uuid primary key default gen_random_uuid(),
  track_id uuid not null references public.marketplace_tracks(id) on delete cascade,
  version int not null check (version >= 1),
  changelog text not null default '' check (char_length(changelog) <= 500),
  payload_json jsonb not null check (
    jsonb_typeof(payload_json) = 'object'
    and payload_json ? 'weeks'
    and octet_length(payload_json::text) <= 262144
  ),
  exercise_count int not null default 0 check (exercise_count >= 0),
  created_at timestamptz not null default now(),
  unique (track_id, version)
);

create table if not exists public.marketplace_track_imports (
  track_id uuid not null references public.marketplace_tracks(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  imported_version int not null check (imported_version >= 1),
  imported_at timestamptz not null default now(),
  primary key (track_id, user_id)
);

create table if not exists public.marketplace_track_reports (
  id uuid primary key default gen_random_uuid(),
  track_id uuid not null references public.marketplace_tracks(id) on delete cascade,
  reporter_id uuid not null references auth.users(id) on delete cascade,
  reason text not null check (
    reason in ('spam', 'unsafe_training', 'offensive', 'broken_plan', 'copyright', 'other')
  ),
  details text not null default '' check (char_length(details) <= 500),
  status text not null default 'open' check (
    status in ('open', 'reviewed', 'dismissed', 'actioned')
  ),
  created_at timestamptz not null default now(),
  unique (track_id, reporter_id)
);

-- 2. Indexes ------------------------------------------------------------------

create index if not exists idx_marketplace_tracks_discover
  on public.marketplace_tracks (status, import_count desc, updated_at desc);

create index if not exists idx_marketplace_tracks_filter
  on public.marketplace_tracks (status, track_kind, setting, days_per_week);

create index if not exists idx_marketplace_tracks_author
  on public.marketplace_tracks (author_id, updated_at desc);

create index if not exists idx_marketplace_tracks_tags
  on public.marketplace_tracks using gin (tags);

create index if not exists idx_marketplace_track_versions_track_ver
  on public.marketplace_track_versions (track_id, version desc);

create index if not exists idx_marketplace_track_reports_track
  on public.marketplace_track_reports (track_id, status);

-- 3. Row-Level Security & Grants ----------------------------------------------

alter table public.marketplace_tracks enable row level security;
alter table public.marketplace_track_versions enable row level security;
alter table public.marketplace_track_imports enable row level security;
alter table public.marketplace_track_reports enable row level security;

grant select on public.marketplace_tracks, public.marketplace_track_versions to anon, authenticated;

drop policy if exists "read published or own marketplace tracks" on public.marketplace_tracks;
create policy "read published or own marketplace tracks"
  on public.marketplace_tracks for select
  using (status = 'published' or author_id = auth.uid());

drop policy if exists "author deletes own marketplace track" on public.marketplace_tracks;
create policy "author deletes own marketplace track"
  on public.marketplace_tracks for delete
  using (author_id = auth.uid());

drop policy if exists "read versions of accessible marketplace tracks" on public.marketplace_track_versions;
create policy "read versions of accessible marketplace tracks"
  on public.marketplace_track_versions for select
  using (
    exists (
      select 1
      from public.marketplace_tracks t
      where t.id = track_id
        and (t.status = 'published' or t.author_id = auth.uid())
    )
  );

drop policy if exists "user reads own marketplace track imports" on public.marketplace_track_imports;
create policy "user reads own marketplace track imports"
  on public.marketplace_track_imports for select
  using (user_id = auth.uid());

drop policy if exists "user reads own marketplace track reports" on public.marketplace_track_reports;
create policy "user reads own marketplace track reports"
  on public.marketplace_track_reports for select
  using (reporter_id = auth.uid());

-- 4. RPC Functions (SECURITY DEFINER) -----------------------------------------

create or replace function public.publish_marketplace_track(
  p_author_display_name text,
  p_title text,
  p_description text,
  p_track_kind text,
  p_is_repeating_split boolean,
  p_setting text,
  p_level text,
  p_days_per_week int,
  p_duration_weeks int,
  p_tags text[],
  p_payload_json jsonb,
  p_exercise_count int,
  p_changelog text default 'Initial release'
)
returns public.marketplace_tracks
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_track public.marketplace_tracks;
begin
  if v_uid is null then
    raise exception 'Not authenticated';
  end if;

  insert into public.marketplace_tracks (
    author_id,
    author_display_name,
    title,
    description,
    track_kind,
    is_repeating_split,
    setting,
    level,
    days_per_week,
    duration_weeks,
    tags
  )
  values (
    v_uid,
    trim(p_author_display_name),
    trim(p_title),
    coalesce(trim(p_description), ''),
    coalesce(p_track_kind, 'program'),
    coalesce(p_is_repeating_split, false),
    p_setting,
    p_level,
    coalesce(p_days_per_week, 1),
    coalesce(p_duration_weeks, 1),
    coalesce(p_tags, '{}')
  )
  returning * into v_track;

  insert into public.marketplace_track_versions (
    track_id,
    version,
    changelog,
    payload_json,
    exercise_count
  )
  values (
    v_track.id,
    1,
    coalesce(trim(p_changelog), ''),
    p_payload_json,
    greatest(coalesce(p_exercise_count, 0), 0)
  );

  return v_track;
end;
$$;

create or replace function public.publish_track_version(
  p_track_id uuid,
  p_title text,
  p_description text,
  p_track_kind text,
  p_is_repeating_split boolean,
  p_setting text,
  p_level text,
  p_days_per_week int,
  p_duration_weeks int,
  p_tags text[],
  p_payload_json jsonb,
  p_exercise_count int,
  p_changelog text default ''
)
returns public.marketplace_tracks
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_track public.marketplace_tracks;
  v_next_version int;
begin
  if v_uid is null then
    raise exception 'Not authenticated';
  end if;

  select * into v_track
  from public.marketplace_tracks
  where id = p_track_id
  for update;

  if not found then
    raise exception 'Track not found';
  end if;

  if v_track.author_id <> v_uid then
    raise exception 'Only the track author can publish a new version';
  end if;

  if v_track.status <> 'published' then
    raise exception 'Cannot publish a new version of a hidden or removed track';
  end if;

  v_next_version := v_track.latest_version + 1;

  update public.marketplace_tracks
  set
    title = trim(p_title),
    description = coalesce(trim(p_description), ''),
    track_kind = coalesce(p_track_kind, track_kind),
    is_repeating_split = coalesce(p_is_repeating_split, is_repeating_split),
    setting = p_setting,
    level = p_level,
    days_per_week = coalesce(p_days_per_week, days_per_week),
    duration_weeks = coalesce(p_duration_weeks, duration_weeks),
    tags = coalesce(p_tags, '{}'),
    latest_version = v_next_version,
    updated_at = now()
  where id = p_track_id
  returning * into v_track;

  insert into public.marketplace_track_versions (
    track_id,
    version,
    changelog,
    payload_json,
    exercise_count
  )
  values (
    p_track_id,
    v_next_version,
    coalesce(trim(p_changelog), ''),
    p_payload_json,
    greatest(coalesce(p_exercise_count, 0), 0)
  );

  return v_track;
end;
$$;

create or replace function public.record_track_import(
  p_track_id uuid,
  p_version int default null
)
returns int
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_track public.marketplace_tracks;
  v_version int;
  v_import_count int;
begin
  if v_uid is null then
    raise exception 'Not authenticated';
  end if;

  select * into v_track
  from public.marketplace_tracks
  where id = p_track_id
  for update;

  if not found or v_track.status <> 'published' then
    raise exception 'Track is not available for import';
  end if;

  v_version := greatest(coalesce(p_version, v_track.latest_version), 1);

  insert into public.marketplace_track_imports (
    track_id,
    user_id,
    imported_version
  )
  values (
    p_track_id,
    v_uid,
    v_version
  )
  on conflict (track_id, user_id) do nothing;

  if found then
    update public.marketplace_tracks
    set import_count = import_count + 1
    where id = p_track_id
    returning import_count into v_import_count;
  else
    update public.marketplace_track_imports
    set
      imported_version = greatest(imported_version, v_version),
      imported_at = now()
    where track_id = p_track_id
      and user_id = v_uid;
    v_import_count := v_track.import_count;
  end if;

  return v_import_count;
end;
$$;

create or replace function public.report_marketplace_track(
  p_track_id uuid,
  p_reason text,
  p_details text default ''
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_track public.marketplace_tracks;
  v_new_count int;
begin
  if v_uid is null then
    raise exception 'Not authenticated';
  end if;

  select * into v_track
  from public.marketplace_tracks
  where id = p_track_id
  for update;

  if not found or v_track.status <> 'published' then
    raise exception 'Track is not available';
  end if;

  if v_track.author_id = v_uid then
    raise exception 'You cannot report your own track';
  end if;

  insert into public.marketplace_track_reports (
    track_id,
    reporter_id,
    reason,
    details
  )
  values (
    p_track_id,
    v_uid,
    p_reason,
    coalesce(trim(p_details), '')
  )
  on conflict (track_id, reporter_id) do nothing;

  if found then
    v_new_count := v_track.report_count + 1;
    update public.marketplace_tracks
    set
      report_count = v_new_count,
      status = case when v_new_count >= 5 then 'hidden' else status end,
      updated_at = now()
    where id = p_track_id;
  end if;
end;
$$;

create or replace function public.unpublish_marketplace_track(
  p_track_id uuid
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_track public.marketplace_tracks;
begin
  if v_uid is null then
    raise exception 'Not authenticated';
  end if;

  select * into v_track
  from public.marketplace_tracks
  where id = p_track_id
  for update;

  if not found then
    raise exception 'Track not found';
  end if;

  if v_track.author_id <> v_uid then
    raise exception 'Only the track author can unpublish this track';
  end if;

  update public.marketplace_tracks
  set
    status = 'removed',
    updated_at = now()
  where id = p_track_id;
end;
$$;

revoke all on function public.publish_marketplace_track(
  text, text, text, text, boolean, text, text, int, int, text[], jsonb, int, text
) from public;
grant execute on function public.publish_marketplace_track(
  text, text, text, text, boolean, text, text, int, int, text[], jsonb, int, text
) to authenticated;

revoke all on function public.publish_track_version(
  uuid, text, text, text, boolean, text, text, int, int, text[], jsonb, int, text
) from public;
grant execute on function public.publish_track_version(
  uuid, text, text, text, boolean, text, text, int, int, text[], jsonb, int, text
) to authenticated;

revoke all on function public.record_track_import(uuid, int) from public;
grant execute on function public.record_track_import(uuid, int) to authenticated;

revoke all on function public.report_marketplace_track(uuid, text, text) from public;
grant execute on function public.report_marketplace_track(uuid, text, text) to authenticated;

revoke all on function public.unpublish_marketplace_track(uuid) from public;
grant execute on function public.unpublish_marketplace_track(uuid) to authenticated;
