# Workshop 6 - Resilient Single-Room Waiting Queue

A Flutter + Supabase waiting-room application with one shared queue for all
clients. Location is optional and informational only; it never affects queue
order or assignment.

## Features

- Optional geolocation with permission and GPS-denial handling. Registration
  continues even when location is unavailable.
- Connectivity monitoring that distinguishes device network availability from
  Supabase backend reachability, with an offline banner.
- SQLite local persistence with `pending`, `syncing`, `synced` and `failed`
  synchronization states.
- Automatic per-record synchronization when connectivity returns, retries on
  failure, idempotent upserts, and local sync metadata kept out of the server
  payload.
- Loading, empty, error and offline UI states.
- Pagination with a page size of 20 and Supabase Realtime updates merged without
  duplicate records.

## Supabase

The app reads credentials at build time and never stores secrets in the
repository:

```powershell
flutter run --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co --dart-define=SUPABASE_ANON_KEY=YOUR_PUBLISHABLE_KEY
```

Only a publishable/anon key is accepted. A secret or `service_role` key causes
the app to run in local-only mode instead.

The required Phase 1 database changes are prepared, not executed, in
`supabase/workshop6_phase1_migration.sql`. Review it and run it manually in the
Supabase SQL editor. Location accuracy/timestamp syncing, and therefore server
upserts for geolocated clients, depend on those columns.

## Development

```powershell
flutter pub get
flutter analyze
flutter test
```
