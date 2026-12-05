-- Read only, true/false only (no model names, no ids): run on production BEFORE applying sql/zella_voice_model_list.sql.
-- Every column must be true, or the file refuses and changes nothing:
--   list_setting_exists     the platform setting voice_llm_vapi_models exists
--   list_is_valid           it is a JSON array of model ids (letters, digits, dot, dash, underscore, colon), at least one
--   model_in_use_is_listed  the voice_llm_model in use is on that list, so the assistant stays ready (no live change)
--   model_setting_exists    the platform setting voice_llm_model exists
--   function_is_expected    zella_assistant_config is the version the file was written against
with l as (select value from public.platform_settings where key = 'voice_llm_vapi_models'),
     ids as (select x from l, jsonb_array_elements_text(case when jsonb_typeof(l.value) = 'array' then l.value end) x),
     m as (select nullif(trim(value #>> '{}'), '') as v from public.platform_settings where key = 'voice_llm_model')
select exists (select 1 from l) as list_setting_exists,
       coalesce((select jsonb_typeof(value) = 'array' from l), false) and exists (select 1 from ids)
         and not exists (select 1 from ids where x !~ '^[A-Za-z0-9][A-Za-z0-9._:-]{0,99}$') as list_is_valid,
       exists (select 1 from m join ids on ids.x = m.v) as model_in_use_is_listed,
       exists (select 1 from m) as model_setting_exists,
       md5(pg_get_functiondef('public.zella_assistant_config(uuid)'::regprocedure)) = '36ba71051bc6382c08e782d0a9754e20' as function_is_expected;
