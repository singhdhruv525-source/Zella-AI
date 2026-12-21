-- Zella Voice: Cartesia voices only (owner, 21 Dec 2026, D-335). Zella Voice uses Cartesia, never ElevenLabs. Until now the
-- platform default voice was "Burt", one of Vapi's preset ElevenLabs voices (voice_tts_provider "11labs", voice_tts_model
-- "eleven_v4_turbo", voice_tts_voice_id "burt"), and 15 of the 21 approved voices were those presets. This file:
--   1. makes Katie (Cartesia, English, female, f786b574-daa5-4673-aa0c-cbe3e8534c02) the default voice of every business
--      that hasn't chosen its own: voice_tts_voice_id = Katie, voice_tts_provider = "cartesia", voice_tts_model = null
--      (a Cartesia voice's model is voice_cartesia_model, "sonic-3", which zella_assistant_config already sends);
--   2. keeps only the six Cartesia voices in the approved list voice_tts_choices (Katie, Kiefer, Jacqueline, Blake;
--      Daniela, Pedro for Spanish);
--   3. the server refuses anything else, with the code CARTESIA_ONLY: a platform voice provider other than Cartesia, an
--      approved list entry that isn't Cartesia, an empty list, a list without the default voice or without a voice a
--      business uses, a default voice that isn't on the list, and a business voice (business_voice) from another
--      provider or not on the list.
-- The order matters: the default voice changes while Burt is still on the list, so the M24 notice each owner without a
-- voice of their own gets (zella_email_must) reads "Burt" to "Katie". With email_live off it is recorded, not sent.
-- zella_assistant_config (production 6d603e06...) already sends a Cartesia platform voice as Vapi's CartesiaVoice
-- (zella_cartesia_voices); it is md5 guarded and unchanged. Vapi calls Cartesia with the Cartesia key saved in the Vapi
-- dashboard (provider keys), not the edge function secret voice-sample uses: see the deploy steps.
-- Guards: production's exact current values (refused with VERSION_MISMATCH if any differs) and no business voice from
-- another provider. The old values are kept in zella_migration_values for the exact rollback. Safe to run twice.
-- Read committed only, under the zella_schema_change lock. Rollback: sql/rollback/zella_cartesia_only_voices_rollback.sql.
-- Tests: tests/cartesia_only_voices/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';

do $$
declare
  v_katie constant text := 'f786b574-daa5-4673-aa0c-cbe3e8534c02';
  v_choices_before constant jsonb := '[{"id": "burt", "name": "Burt"}, {"id": "marissa", "name": "Marissa"}, {"id": "andrea", "name": "Andrea"}, {"id": "sarah", "name": "Sarah"}, {"id": "phillip", "name": "Phillip"}, {"id": "steve", "name": "Steve"}, {"id": "joseph", "name": "Joseph"}, {"id": "myra", "name": "Myra"}, {"id": "paula", "name": "Paula"}, {"id": "ryan", "name": "Ryan"}, {"id": "drew", "name": "Drew"}, {"id": "paul", "name": "Paul"}, {"id": "mrb", "name": "Mr B"}, {"id": "matilda", "name": "Matilda"}, {"id": "mark", "name": "Mark"}, {"id": "f786b574-daa5-4673-aa0c-cbe3e8534c02", "name": "Katie", "gender": "female", "language": "en", "provider": "cartesia"}, {"id": "228fca29-3a0a-435c-8728-5cb483251068", "name": "Kiefer", "gender": "male", "language": "en", "provider": "cartesia"}, {"id": "9626c31c-bec5-4cca-baa8-f8ba9e84c8bc", "name": "Jacqueline", "gender": "female", "language": "en", "provider": "cartesia"}, {"id": "a167e0f3-df7e-4d52-a9c3-f949145efdab", "name": "Blake", "gender": "male", "language": "en", "provider": "cartesia"}, {"id": "5c5ad5e7-1020-476b-8b91-fdcbe9cc313c", "name": "Daniela", "gender": "female", "language": "es", "provider": "cartesia"}, {"id": "15d0c2e2-8d29-44c3-be23-d585d5f154a1", "name": "Pedro", "gender": "male", "language": "es", "provider": "cartesia"}]';
  v_choices_after jsonb;
  v_done boolean;
  s jsonb;
begin
  if to_regclass('public.zella_migration_values') is null or to_regclass('public.business_voice') is null
     or to_regprocedure('public.zella_assistant_config(uuid)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  if md5(pg_get_functiondef('public.zella_assistant_config(uuid)'::regprocedure)) <> '6d603e06934a166a52d2d3be94b254ea' then
    raise exception 'VERSION_MISMATCH: zella_assistant_config(uuid) is not production''s version this file was written for';
  end if;
  v_choices_after := (select jsonb_agg(c order by n) from jsonb_array_elements(v_choices_before) with ordinality x(c, n) where c ->> 'provider' = 'cartesia');
  v_done := exists (select 1 from public.zella_migration_values where migration = 'zella_cartesia_only_voices');
  if v_done then
    -- a second run: the values must be the ones this file wrote
    if (select value from public.platform_settings where key = 'voice_tts_provider') is distinct from '"cartesia"'::jsonb
       or (select value from public.platform_settings where key = 'voice_tts_voice_id') is distinct from to_jsonb(v_katie)
       or (select value from public.platform_settings where key = 'voice_tts_choices') is distinct from v_choices_after then
      raise exception 'VERSION_MISMATCH: the voice settings changed since this file ran';
    end if;
    return;
  end if;
  -- production's exact current values
  for s in select jsonb_build_object('k', k, 'v', v) from (values
      ('voice_tts_provider', '"11labs"'::jsonb), ('voice_tts_model', '"eleven_v4_turbo"'::jsonb), ('voice_tts_voice_id', '"burt"'::jsonb),
      ('voice_cartesia_model', '"sonic-3"'::jsonb), ('voice_tts_choices', v_choices_before)) t(k, v) loop
    if (select value from public.platform_settings where key = s ->> 'k') is distinct from s -> 'v' then
      raise exception 'VERSION_MISMATCH: % is not production''s value this file was written for', s ->> 'k';
    end if;
  end loop;
  if exists (select 1 from public.business_voice where provider <> 'cartesia') then
    raise exception 'VERSION_MISMATCH: a business has a voice that is not Cartesia; move it to a Cartesia voice first';
  end if;
  insert into public.zella_migration_values (migration, key, value)
  select 'zella_cartesia_only_voices', key, value from public.platform_settings
  where key in ('voice_tts_provider', 'voice_tts_model', 'voice_tts_voice_id', 'voice_tts_choices');
  -- the default first, while Burt is still on the list (the owners' notice names both voices)
  update public.platform_settings set value = to_jsonb(v_katie) where key = 'voice_tts_voice_id';
  update public.platform_settings set value = '"cartesia"'::jsonb where key = 'voice_tts_provider';
  update public.platform_settings set value = 'null'::jsonb where key = 'voice_tts_model';
  update public.platform_settings set value = v_choices_after where key = 'voice_tts_choices';
end $$;

-- 3. the server refuses anything but Cartesia
create or replace function public.zella_voice_cartesia_only_trg() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_list jsonb;
begin
  if tg_table_name = 'business_voice' then
    if new.provider is distinct from 'cartesia' then raise exception 'CARTESIA_ONLY: a business voice must be a Cartesia voice'; end if;
    v_list := (select value from public.platform_settings where key = 'voice_tts_choices');
    if not exists (select 1 from jsonb_array_elements(case when jsonb_typeof(v_list) = 'array' then v_list else '[]'::jsonb end) c
                   where c ->> 'id' = new.voice_id and c ->> 'provider' = 'cartesia') then
      raise exception 'CARTESIA_ONLY: a business voice must be on the approved list';
    end if;
    return new;
  end if;
  if new.key = 'voice_tts_provider' and new.value is distinct from '"cartesia"'::jsonb then
    raise exception 'CARTESIA_ONLY: the platform voice provider is Cartesia';
  elsif new.key = 'voice_tts_choices' and (jsonb_typeof(new.value) <> 'array'
        or exists (select 1 from jsonb_array_elements(new.value) c where jsonb_typeof(c) <> 'object' or c ->> 'provider' is distinct from 'cartesia')) then
    raise exception 'CARTESIA_ONLY: every approved voice is a Cartesia voice';
  elsif new.key = 'voice_tts_choices' and jsonb_array_length(new.value) = 0 then
    raise exception 'CARTESIA_ONLY: the approved list can''t be empty';
  elsif new.key = 'voice_tts_choices' and exists (
        select 1 from public.platform_settings d
        where d.key = 'voice_tts_voice_id' and nullif(nullif(d.value #>> '{}', ''), 'null') is not null
          and not exists (select 1 from jsonb_array_elements(new.value) c where c ->> 'id' = d.value #>> '{}')) then
    raise exception 'CARTESIA_ONLY: the default voice must stay on the approved list';
  elsif new.key = 'voice_tts_choices' and exists (
        select 1 from public.business_voice b
        where not exists (select 1 from jsonb_array_elements(new.value) c where c ->> 'id' = b.voice_id)) then
    raise exception 'CARTESIA_ONLY: a voice a business uses must stay on the approved list';
  elsif new.key = 'voice_tts_voice_id' and nullif(nullif(new.value #>> '{}', ''), 'null') is not null then
    v_list := (select value from public.platform_settings where key = 'voice_tts_choices');
    if not exists (select 1 from jsonb_array_elements(case when jsonb_typeof(v_list) = 'array' then v_list else '[]'::jsonb end) c
                   where c ->> 'id' = new.value #>> '{}' and c ->> 'provider' = 'cartesia') then
      raise exception 'CARTESIA_ONLY: the default voice must be a Cartesia voice on the approved list';
    end if;
  end if;
  return new;
end $$;
revoke all on function public.zella_voice_cartesia_only_trg() from public, anon, authenticated;
drop trigger if exists zella_voice_cartesia_only on public.platform_settings;
create trigger zella_voice_cartesia_only before insert or update of value on public.platform_settings for each row
  when (new.key in ('voice_tts_provider', 'voice_tts_choices', 'voice_tts_voice_id')) execute function public.zella_voice_cartesia_only_trg();
drop trigger if exists zella_voice_cartesia_only on public.business_voice;
create trigger zella_voice_cartesia_only before insert or update of provider, voice_id on public.business_voice for each row
  execute function public.zella_voice_cartesia_only_trg();

-- after: the values this file promises
do $$ begin
  if (select value from public.platform_settings where key = 'voice_tts_provider') is distinct from '"cartesia"'::jsonb
     or (select value from public.platform_settings where key = 'voice_tts_voice_id') is distinct from '"f786b574-daa5-4673-aa0c-cbe3e8534c02"'::jsonb
     or exists (select 1 from jsonb_array_elements((select value from public.platform_settings where key = 'voice_tts_choices')) c where c ->> 'provider' is distinct from 'cartesia')
     or jsonb_array_length((select value from public.platform_settings where key = 'voice_tts_choices')) <> 6
     or not exists (select 1 from jsonb_array_elements((select value from public.platform_settings where key = 'voice_tts_choices')) c
                    where c ->> 'id' = 'f786b574-daa5-4673-aa0c-cbe3e8534c02') then
    raise exception 'POST_CHECK: the voice settings are not the ones this file wrote';
  end if;
end $$;
commit;
