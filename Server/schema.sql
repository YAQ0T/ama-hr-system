-- Basic Postgres schema for attendance kiosk
create extension if not exists "pgcrypto";

create table if not exists users (
  id text primary key,
  username text unique,
  name text not null,
  role text not null check (role in ('admin','manager','worker')),
  team text,
  active boolean default true,
  pin_hash text not null,
  target_hours int
);

create table if not exists punches (
  id uuid primary key default gen_random_uuid(),
  user_id text not null references users(id) on delete cascade,
  occurred_at timestamptz not null default now(),
  type text not null check (type in ('clockIn','clockOut')),
  source text default 'kiosk',
  created_by text references users(id),
  created_at timestamptz not null default now()
);
create index if not exists punches_user_idx on punches(user_id);
create index if not exists punches_occurred_idx on punches(occurred_at desc);

create table if not exists corrections (
  id uuid primary key default gen_random_uuid(),
  user_id text not null references users(id) on delete cascade,
  note text,
  suggested_in timestamptz,
  suggested_out timestamptz,
  status text not null check (status in ('pending','approved','rejected')) default 'pending',
  created_at timestamptz not null default now(),
  created_by text references users(id),
  acted_by text references users(id),
  acted_at timestamptz
);
create index if not exists corrections_status_idx on corrections(status);

create table if not exists shift_rules (
  id uuid primary key default gen_random_uuid(),
  team text not null unique,
  start_hour int not null,
  end_hour int not null
);

create table if not exists holidays (
  id uuid primary key default gen_random_uuid(),
  day date not null unique,
  label text not null
);

create table if not exists audit_log (
  id uuid primary key default gen_random_uuid(),
  actor_id text references users(id),
  action text not null,
  target_id text,
  meta jsonb default '{}'::jsonb,
  created_at timestamptz not null default now()
);

-- Backfill helpers for existing databases (safe no-ops if columns exist)
alter table users add column if not exists username text unique;
update users set username = coalesce(username, id);
alter table users add column if not exists target_hours int;

create table if not exists login_requests (
  id uuid primary key default gen_random_uuid(),
  user_id text not null references users(id) on delete cascade,
  device_id text not null,
  status text not null check (status in ('pending','approved','rejected')) default 'pending',
  created_at timestamptz not null default now(),
  acted_by text references users(id),
  acted_at timestamptz,
  used boolean default false
);
create index if not exists login_requests_status_idx on login_requests(status);
create index if not exists login_requests_user_idx on login_requests(user_id);

create table if not exists sessions (
  id uuid primary key default gen_random_uuid(),
  user_id text not null references users(id) on delete cascade,
  device_id text not null,
  created_at timestamptz not null default now(),
  revoked_at timestamptz,
  revoked_by text references users(id),
  approved_by text references users(id)
);
create index if not exists sessions_user_active_idx on sessions(user_id) where revoked_at is null;

create table if not exists settings (
  key text primary key,
  value jsonb not null
);
