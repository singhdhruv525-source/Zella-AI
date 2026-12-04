-- sql/zella_preset_privacy_guard.sql: a private preset field can't be made public, on update or in a new preset
-- started from the general set. Test rows only; everything is rolled back.
\set ON_ERROR_STOP on
begin;
create function pg_temp.refused(p_sql text) returns text language plpgsql as $$
begin execute p_sql; return 'saved';
exception when raise_exception then return sqlerrm; end $$;
delete from public.industry_crm_presets where key in ('ztest_private', 'other');
insert into public.industry_crm_presets (key, match, config) values
  ('other', '{}', '{"types": [{"key": "jobs", "fields": [{"key": "gate_code", "type": "text", "sensitive": true}, {"key": "notes", "type": "text"}]}]}'),
  ('ztest_private', '{ztest}', '{"types": [{"key": "properties", "fields": [{"key": "access", "type": "text", "sensitive": true}, {"key": "notes", "type": "text"}]}]}');
do $$
declare r text;
begin
  -- updates: dropping the flag, setting it false, or changing the type without it are refused
  r := pg_temp.refused($q$update public.industry_crm_presets set config = '{"types": [{"key": "properties", "fields": [{"key": "access", "type": "text"}]}]}' where key = 'ztest_private'$q$);
  assert r = 'PRIVATE_FIELD_STAYS_PRIVATE', 'flag dropped: ' || r;
  r := pg_temp.refused($q$update public.industry_crm_presets set config = '{"types": [{"key": "properties", "fields": [{"key": "access", "type": "longtext", "sensitive": false}]}]}' where key = 'ztest_private'$q$);
  assert r = 'PRIVATE_FIELD_STAYS_PRIVATE', 'flag false: ' || r;
  -- allowed: keeping it private (relabelled, retyped), making another field private, removing the field
  r := pg_temp.refused($q$update public.industry_crm_presets set config = '{"types": [{"key": "properties", "fields": [{"key": "access", "label": "Entry code", "type": "longtext", "sensitive": true}, {"key": "notes", "type": "text", "sensitive": true}]}]}' where key = 'ztest_private'$q$);
  assert r = 'saved', 'kept private: ' || r;
  r := pg_temp.refused($q$update public.industry_crm_presets set config = '{"types": [{"key": "properties", "fields": [{"key": "notes", "type": "text", "sensitive": true}]}]}' where key = 'ztest_private'$q$);
  assert r = 'saved', 'field removed: ' || r;
  -- the same field key in another record type is a different field
  r := pg_temp.refused($q$update public.industry_crm_presets set config = '{"types": [{"key": "properties", "fields": [{"key": "notes", "type": "text", "sensitive": true}]}, {"key": "rooms", "fields": [{"key": "notes", "type": "text"}]}]}' where key = 'ztest_private'$q$);
  assert r = 'saved', 'other type: ' || r;
  -- a new preset starts from the general set: its private field stays private
  r := pg_temp.refused($q$insert into public.industry_crm_presets (key, match, config) values ('ztest_new', '{ztestnew}', '{"types": [{"key": "jobs", "fields": [{"key": "gate_code", "type": "text"}]}]}')$q$);
  assert r = 'PRIVATE_FIELD_STAYS_PRIVATE', 'new preset: ' || r;
  r := pg_temp.refused($q$insert into public.industry_crm_presets (key, match, config) values ('ztest_new', '{ztestnew}', '{"types": [{"key": "jobs", "fields": [{"key": "gate_code", "type": "text", "sensitive": true}]}]}')$q$);
  assert r = 'saved', 'new preset kept private: ' || r;
end $$;
-- browsers can't write presets at all
set local role authenticated;
do $$ begin
  begin update public.industry_crm_presets set match = match where key = 'ztest_private'; raise exception 'a browser wrote a preset';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select 'PASS preset privacy: private fields stay private on update and in new presets; removal and other types allowed';
rollback;
