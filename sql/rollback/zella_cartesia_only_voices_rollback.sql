-- Zella Voice: undo sql/zella_cartesia_only_voices.sql exactly. The Cartesia-only guard (its trigger function and two
-- triggers) is dropped, then voice_tts_provider, voice_tts_model, voice_tts_voice_id and voice_tts_choices go back to the
-- values the file found (kept in zella_migration_values). Only while they are still the values the file wrote
-- (ROLLBACK_DRIFT otherwise: someone changed them since, so nothing is undone). The owners' M24 notices it recorded stay.
-- Read committed only, under the zella_schema_change lock. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';

do $$
declare v_katie constant text := 'f786b574-daa5-4673-aa0c-cbe3e8534c02';
begin
  if to_regclass('public.zella_migration_values') is null
     or not exists (select 1 from public.zella_migration_values where migration = 'zella_cartesia_only_voices') then
    -- never applied, or already rolled back: only make sure the guard is gone
    drop trigger if exists zella_voice_cartesia_only on public.platform_settings;
    drop trigger if exists zella_voice_cartesia_only on public.business_voice;
    drop function if exists public.zella_voice_cartesia_only_trg();
    return;
  end if;
  if (select value from public.platform_settings where key = 'voice_tts_provider') is distinct from '"cartesia"'::jsonb
     or (select value from public.platform_settings where key = 'voice_tts_voice_id') is distinct from to_jsonb(v_katie)
     or (select value from public.platform_settings where key = 'voice_tts_model') is distinct from 'null'::jsonb
     or (select value from public.platform_settings where key = 'voice_tts_choices') is distinct from
        (select jsonb_agg(c order by n) from jsonb_array_elements((select value from public.zella_migration_values
           where migration = 'zella_cartesia_only_voices' and key = 'voice_tts_choices')) with ordinality x(c, n) where c ->> 'provider' = 'cartesia') then
    raise exception 'ROLLBACK_DRIFT: the voice settings changed since zella_cartesia_only_voices ran';
  end if;
  drop trigger if exists zella_voice_cartesia_only on public.platform_settings;
  drop trigger if exists zella_voice_cartesia_only on public.business_voice;
  drop function if exists public.zella_voice_cartesia_only_trg();
  -- the list first, so the owners' notice names the old default (Burt) again
  update public.platform_settings s set value = v.value from public.zella_migration_values v
  where v.migration = 'zella_cartesia_only_voices' and v.key = s.key and s.key = 'voice_tts_choices';
  update public.platform_settings s set value = v.value from public.zella_migration_values v
  where v.migration = 'zella_cartesia_only_voices' and v.key = s.key and s.key in ('voice_tts_provider', 'voice_tts_model');
  update public.platform_settings s set value = v.value from public.zella_migration_values v
  where v.migration = 'zella_cartesia_only_voices' and v.key = s.key and s.key = 'voice_tts_voice_id';
  delete from public.zella_migration_values where migration = 'zella_cartesia_only_voices';
end $$;
commit;
