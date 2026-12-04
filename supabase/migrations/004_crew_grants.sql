-- Fix Training Crew table/RPC grants and pgcrypto search_path for Supabase.
-- Safe to run idempotently in the Supabase SQL Editor after 001_friends_groups.sql.

grant usage on schema public to anon, authenticated;

grant select, update, delete on table public.groups to authenticated;
grant select, update, delete on table public.group_members to authenticated;
grant select, insert, update, delete on table public.workout_activities to authenticated;
grant select, insert, delete on table public.activity_reactions to authenticated;

-- Ensure gen_random_bytes() from pgcrypto resolves in Supabase's extensions schema.
alter function public.generate_invite_code() set search_path = public, extensions;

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
