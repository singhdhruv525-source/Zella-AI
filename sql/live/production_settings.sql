-- Zella Voice, TEST BUILD ONLY (tests/lib/build_live.sh, so every production copy, the release rehearsal's included):
-- the platform configuration rows production held that sql/baseline plus sql/MANIFEST don't create, because they were
-- set in the admin and not by a migration. build_live.sh runs this just before sql/zella_cartesia_only_voices.sql in
-- the MANIFEST replay (that file changed them in production on 21 Dec 2026, log 20261221095502), or at the end of the
-- replay while that file isn't in sql/MANIFEST yet; never in a state built --until an earlier file. A pending file that guards on production's exact configuration (for example
-- sql/zella_cartesia_only_voices.sql: VERSION_MISMATCH unless these are production's values) then meets what it will
-- meet in production. Configuration only, never customer data (QA-1). Read only from production on 21 Dec 2026:
-- voice_tts_provider "11labs", voice_tts_model "eleven_v4_turbo", voice_tts_voice_id "burt", voice_cartesia_model
-- "sonic-3", voice_tts_choices md5 e3f64edfbcf1f9ecd9c57538461cbc1f (21 voices: the admin's 15 Vapi preset voices,
-- then the six sql/zella_cartesia_voices.sql adds; the migrations alone leave only the six, md5 5d8305a0...).
-- A key is set to production's value only where the build holds what the migrations alone leave: missing, or (the
-- voice list) exactly the six (5d8305a08b4da061cefbb2b6b588944f). Any other value means a later migration in
-- sql/MANIFEST changed it: it is left as it is and reported (ZRR_SETTINGS kept <key>), so this file never puts back an
-- old value. When production's value changes in the admin, update it here in the same pull request as the file that
-- guards on it. Prints ZRR_SETTINGS set <n> | has | none, then one ZRR_SETTINGS kept line per key left as it is.
do $zps$
declare
  r record;
  cur jsonb;
  n integer := 0;
  same integer := 0;
begin
  if to_regclass('public.platform_settings') is null then raise notice 'ZRR_SETTINGS none'; return; end if;
  for r in select * from (values
    ('voice_tts_provider', '"11labs"'::jsonb, null::text),
    ('voice_tts_model', '"eleven_v4_turbo"'::jsonb, null::text),
    ('voice_tts_voice_id', '"burt"'::jsonb, null::text),
    ('voice_cartesia_model', '"sonic-3"'::jsonb, null::text),
    ('voice_tts_choices', '[{"id": "burt", "name": "Burt"}, {"id": "marissa", "name": "Marissa"}, {"id": "andrea", "name": "Andrea"}, {"id": "sarah", "name": "Sarah"}, {"id": "phillip", "name": "Phillip"}, {"id": "steve", "name": "Steve"}, {"id": "joseph", "name": "Joseph"}, {"id": "myra", "name": "Myra"}, {"id": "paula", "name": "Paula"}, {"id": "ryan", "name": "Ryan"}, {"id": "drew", "name": "Drew"}, {"id": "paul", "name": "Paul"}, {"id": "mrb", "name": "Mr B"}, {"id": "matilda", "name": "Matilda"}, {"id": "mark", "name": "Mark"}, {"id": "f786b574-daa5-4673-aa0c-cbe3e8534c02", "name": "Katie", "gender": "female", "language": "en", "provider": "cartesia"}, {"id": "228fca29-3a0a-435c-8728-5cb483251068", "name": "Kiefer", "gender": "male", "language": "en", "provider": "cartesia"}, {"id": "9626c31c-bec5-4cca-baa8-f8ba9e84c8bc", "name": "Jacqueline", "gender": "female", "language": "en", "provider": "cartesia"}, {"id": "a167e0f3-df7e-4d52-a9c3-f949145efdab", "name": "Blake", "gender": "male", "language": "en", "provider": "cartesia"}, {"id": "5c5ad5e7-1020-476b-8b91-fdcbe9cc313c", "name": "Daniela", "gender": "female", "language": "es", "provider": "cartesia"}, {"id": "15d0c2e2-8d29-44c3-be23-d585d5f154a1", "name": "Pedro", "gender": "male", "language": "es", "provider": "cartesia"}]'::jsonb, '5d8305a08b4da061cefbb2b6b588944f')) t(k, v, migrations_md5)
  loop
    if r.k = 'voice_tts_choices' and md5(r.v::text) <> 'e3f64edfbcf1f9ecd9c57538461cbc1f' then
      raise exception 'ZRR_SETTINGS this file''s voice list is not production''s (md5 e3f64edf)';
    end if;
    select value into cur from public.platform_settings where key = r.k;
    if not found then
      insert into public.platform_settings (key, value) values (r.k, r.v); n := n + 1;
    elsif cur = r.v then
      same := same + 1;
    elsif r.migrations_md5 is not null and md5(cur::text) = r.migrations_md5 then
      update public.platform_settings set value = r.v where key = r.k; n := n + 1;
    else
      raise notice 'ZRR_SETTINGS kept %', r.k;
    end if;
  end loop;
  if n > 0 then raise notice 'ZRR_SETTINGS set %', n; else raise notice 'ZRR_SETTINGS has'; end if;
end $zps$;
