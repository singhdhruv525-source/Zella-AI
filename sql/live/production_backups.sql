-- Zella Voice, TEST BUILD ONLY (tests/lib/build_live.sh, full builds after sql/live/production_text.sql): stand-ins for
-- production's three backup tables of 4 Nov 2026 (owner decision S1: kept), which sql/baseline leaves out. Same names
-- and columns, no rows, in the state production recorded for them before the held set (zella_mfa_policy_gap_prior,
-- read 12 Dec 2026: row security on, no grants to anon or authenticated). Then sql/zella_mfa_policy_gap.sql runs again,
-- as it did in production on 12 Dec: it protects them and keeps their previous state in its record table. After this
-- the build's fingerprint equals production's (sql/live/production.fingerprint). Never applied to production.
create table if not exists public.backup_20261104_presets (key text, match text[], config jsonb, updated_at timestamptz);
create table if not exists public.backup_20261104_records (id uuid, business_id uuid, type_key text, data jsonb);
create table if not exists public.backup_20261104_types (id uuid, business_id uuid, key text, singular text, plural text,
  icon text, title_label text, link_person boolean, statuses jsonb, closed_statuses text[], fields jsonb, columns text[],
  notice text, enabled boolean, position integer, preset_key text, created_at timestamptz, updated_at timestamptz);
alter table public.backup_20261104_presets enable row level security;
alter table public.backup_20261104_records enable row level security;
alter table public.backup_20261104_types enable row level security;
revoke all on public.backup_20261104_presets, public.backup_20261104_records, public.backup_20261104_types from public, anon, authenticated;
\ir ../zella_mfa_policy_gap.sql
