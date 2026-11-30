-- Undoes sql/zella_industry_identity.sql: removes the industries.identity column, its check and the four functions.
-- Refuses (ROLLBACK_DRIFT) if any of the functions isn't exactly that file's version, and (ROLLBACK_WOULD_LOSE_EDITS)
-- while any industry holds an identity an owner set (anything other than its seed or the default), so an owner's choice
-- is never thrown away. Safe to run twice.
begin;
do $$
declare s text; known constant jsonb := '{
  "public.zella_industry_identity_valid(jsonb)": "68c3b977a2037ab9aa4a060ae3238810",
  "public.zella_industry_identity_seed(text)": "e6c5aaae1a0ac4a383ebf7439f5cc545",
  "public.zella_contrast_ratio(text,text)": "4ef1d37236013130d394f4b48fc62b9b",
  "public.zella_admin_industry_identity_save(uuid,jsonb)": "401eec69d8c36b8de920aabfb30fa23e"
}';
begin
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> known ->> s then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s;
    end if;
  end loop;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'industries' and column_name = 'identity') then
    if to_regprocedure('public.zella_industry_identity_seed(text)') is not null and exists (
         select 1 from public.industries
          where identity <> public.zella_industry_identity_seed(slug)
            and identity <> '{"tint":"#F1EFEA","deep":"#C9C5BC","ink":"#3B3F4C","art":"generic"}'::jsonb) then
      raise exception 'ROLLBACK_WOULD_LOSE_EDITS: an industry has colors an owner chose; put them back to the seed first';
    end if;
    alter table public.industries drop constraint if exists industries_identity_shape;
    alter table public.industries drop column identity;
  end if;
  drop function if exists public.zella_admin_industry_identity_save(uuid, jsonb);
  drop function if exists public.zella_contrast_ratio(text, text);
  drop function if exists public.zella_industry_identity_seed(text);
  drop function if exists public.zella_industry_identity_valid(jsonb);
end $$;
commit;
