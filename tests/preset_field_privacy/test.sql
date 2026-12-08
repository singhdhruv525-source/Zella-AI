-- sql/zella_preset_field_privacy.sql: a private field in an industry's record types (industry_crm_presets) stays
-- private, on a save of that preset and in a new preset started from the general set ('other'). A preset is what
-- every new business of the industry gets; a field without "sensitive": true keeps its values in crm_records.data,
-- which staff and viewers read and staff edit (PRV-3, TEN-9). Test rows only; everything is rolled back.
\set ON_ERROR_STOP on
begin;
create function pg_temp.try(p_sql text) returns text language plpgsql as $$
begin execute p_sql; return 'saved';
exception when others then return sqlerrm; end $$;
delete from public.industry_crm_presets where key in ('zpfp_private', 'zpfp_new', 'zpfp_copy', 'other');
insert into public.industry_crm_presets (key, match, config) values
  ('other', '{}', '{"types": [{"key": "jobs", "fields": [{"key": "gate_code", "type": "text", "sensitive": true}, {"key": "notes", "type": "text"}]}]}'),
  ('zpfp_private', '{zpfptest}', '{"types": [{"key": "properties", "fields": [{"key": "access", "label": "Access", "type": "text", "sensitive": true}, {"key": "notes", "type": "text"}]}]}');
do $$
declare r text;
begin
  -- refused: the flag dropped, set to false, or a string; the field retyped without it
  r := pg_temp.try($q$update public.industry_crm_presets set config = '{"types": [{"key": "properties", "fields": [{"key": "access", "type": "text"}]}]}' where key = 'zpfp_private'$q$);
  assert r = 'PRIVATE_FIELD_STAYS_PRIVATE', 'flag dropped: ' || r;
  r := pg_temp.try($q$update public.industry_crm_presets set config = '{"types": [{"key": "properties", "fields": [{"key": "access", "type": "longtext", "sensitive": false}]}]}' where key = 'zpfp_private'$q$);
  assert r = 'PRIVATE_FIELD_STAYS_PRIVATE', 'flag false: ' || r;
  r := pg_temp.try($q$update public.industry_crm_presets set config = '{"types": [{"key": "properties", "fields": [{"key": "access", "type": "text", "sensitive": "true"}]}]}' where key = 'zpfp_private'$q$);
  assert r = 'PRIVATE_FIELD_STAYS_PRIVATE', 'flag a string: ' || r;
  -- a new preset copied from the general set keeps the general set's private fields private
  r := pg_temp.try($q$insert into public.industry_crm_presets (key, match, config) values ('zpfp_new', '{zpfpnew}', '{"types": [{"key": "jobs", "fields": [{"key": "gate_code", "type": "text"}]}]}')$q$);
  assert r = 'PRIVATE_FIELD_STAYS_PRIVATE', 'new preset: ' || r;
  assert (select config #> '{types,0,fields,0,sensitive}' from public.industry_crm_presets where key = 'zpfp_private') = 'true'::jsonb, 'the preset is unchanged';
  -- allowed: kept private (relabelled, retyped), another field made private, the field or its type removed, the same
  -- key in another record type (a different field), a new preset that keeps the flag, any other column
  r := pg_temp.try($q$update public.industry_crm_presets set config = '{"types": [{"key": "properties", "fields": [{"key": "access", "label": "Entry code", "type": "longtext", "sensitive": true}, {"key": "notes", "type": "text", "sensitive": true}]}]}' where key = 'zpfp_private'$q$);
  assert r = 'saved', 'kept private: ' || r;
  r := pg_temp.try($q$update public.industry_crm_presets set config = '{"types": [{"key": "properties", "fields": [{"key": "notes", "type": "text", "sensitive": true}]}, {"key": "rooms", "fields": [{"key": "access", "type": "text"}]}]}' where key = 'zpfp_private'$q$);
  assert r = 'saved', 'removed, other type: ' || r;
  r := pg_temp.try($q$update public.industry_crm_presets set config = '{"types": []}' where key = 'zpfp_private'$q$);
  assert r = 'saved', 'type removed: ' || r;
  r := pg_temp.try($q$insert into public.industry_crm_presets (key, match, config) values ('zpfp_new', '{zpfpnew}', '{"types": [{"key": "jobs", "fields": [{"key": "gate_code", "type": "text", "sensitive": true}]}]}')$q$);
  assert r = 'saved', 'new preset kept private: ' || r;
  r := pg_temp.try($q$update public.industry_crm_presets set match = '{zpfpnew,zpfpnew2}', updated_at = now() where key = 'zpfp_new'$q$);
  assert r = 'saved', 'match changed: ' || r;
end $$;
-- a first copy of the general set for an industry (zella_industry_preset_copy, server only): it is written only while
-- the general set is still the version the editor loaded, checked under a lock on the general set's row (CodeAnt, PR #264)
do $$
declare v timestamptz := (select updated_at from public.industry_crm_presets where key = 'other'); r text;
begin
  assert public.zella_industry_preset_copy('zpfp_copy', '{zpfpcopy}', '{"types": [{"key": "jobs", "fields": [{"key": "gate_code", "type": "text", "sensitive": true}]}]}',
                                           v - interval '1 second') = 'GENERAL_CHANGED', 'a copy of an older general set is refused';
  assert not exists (select 1 from public.industry_crm_presets where key = 'zpfp_copy'), 'nothing was written';
  r := pg_temp.try($q$select public.zella_industry_preset_copy('zpfp_copy', '{zpfpcopy}', '{"types": [{"key": "jobs", "fields": [{"key": "gate_code", "type": "text"}]}]}', (select updated_at from public.industry_crm_presets where key = 'other'))$q$);
  assert r = 'PRIVATE_FIELD_STAYS_PRIVATE', 'the copy still keeps private fields private: ' || r;
  assert public.zella_industry_preset_copy('zpfp_copy', '{zpfpcopy}', '{"types": [{"key": "jobs", "fields": [{"key": "gate_code", "type": "text", "sensitive": true}]}]}',
                                           v) = 'ok', 'a copy of the current general set is written';
  assert (select match = '{zpfpcopy}' and config #> '{types,0,fields,0,sensitive}' = 'true'::jsonb from public.industry_crm_presets where key = 'zpfp_copy'), 'written as sent';
  assert has_function_privilege('service_role', 'public.zella_industry_preset_copy(text,text[],jsonb,timestamptz)', 'execute')
     and not has_function_privilege('authenticated', 'public.zella_industry_preset_copy(text,text[],jsonb,timestamptz)', 'execute')
     and not has_function_privilege('anon', 'public.zella_industry_preset_copy(text,text[],jsonb,timestamptz)', 'execute'), 'server only';
end $$;
-- browsers can't write presets at all (unchanged)
set local role authenticated;
do $$ begin
  begin update public.industry_crm_presets set match = match where key = 'zpfp_new'; raise exception 'a browser wrote a preset';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select 'PASS preset privacy: 4 ways to make a private field public refused; keeping, adding, removing and other columns saved; a first copy is written only from the current general set, server only';
rollback;
