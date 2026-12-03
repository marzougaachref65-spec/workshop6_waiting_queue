-- Workshop 6 - Phase 1 Supabase migration (PREPARED ONLY, NOT EXECUTED).
--
-- Run this manually in the Supabase SQL editor only after reviewing it.
-- It extends the existing single-room `public.clients` table used by Workshop 5.
-- It does not drop data, tables, policies, grants or functions.

alter table public.clients
  add column if not exists lat double precision,
  add column if not exists lng double precision,
  add column if not exists location_accuracy_m double precision,
  add column if not exists location_captured_at timestamptz;

-- Add the checks only when they do not already exist.
do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'valid_latitude'
  ) then
    alter table public.clients
      add constraint valid_latitude
      check (lat is null or lat between -90 and 90);
  end if;

  if not exists (
    select 1 from pg_constraint where conname = 'valid_longitude'
  ) then
    alter table public.clients
      add constraint valid_longitude
      check (lng is null or lng between -180 and 180);
  end if;
end $$;

-- Realtime must be enabled for the clients table for Workshop 6 live updates.
-- If it is not already part of the publication, add it:
-- alter publication supabase_realtime add table public.clients;
