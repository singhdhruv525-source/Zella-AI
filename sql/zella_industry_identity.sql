-- Zella Voice: each industry's identity, its colors and picture, as configuration (admin redesign "industry spaces",
-- docs/superpowers/specs/2026-12-01-admin-redesign-design.md section 5.1; BIZ-4, BIZ-10, ARC-6). Before: industries had
-- no look of their own; a screen that wanted one would have needed a branch per industry.
-- Now:
--   - industries.identity jsonb: { tint, deep, ink, art }, never null, default the neutral identity; checked by
--     zella_industry_identity_valid (three #RRGGBB colors and one picture key from the list below, nothing else).
--   - the 28 industries production has get a seeded identity by slug (zella_industry_identity_seed); a slug that isn't
--     there is skipped. Seeding happens only when this file adds the column, so running the file again never touches
--     an owner's choice, even one that equals the neutral default.
--   - zella_contrast_ratio(a, b): the WCAG 2.2 contrast ratio of two colors, unrounded (the 4.5:1 check compares it
--     as it is; screens round only what they show).
--   - zella_admin_industry_identity_save(industry, identity): platform.configure; refuses INVALID_IDENTITY, NOT_FOUND
--     and CONTRAST_TOO_LOW (ink on tint under 4.5:1, NN-6); writes one industry.identity_updated audit row; returns
--     { identity, changed }.
-- Who can do what after it: signed in platform admins with platform.configure save identities; everyone who can read
-- industries reads them as before (row security and grants on the table are unchanged).
-- Guarded by fingerprint: an existing function of the same name that isn't this file's version stops the file
-- (VERSION_MISMATCH) and nothing changes. Safe to run twice. Needs the owner's approval before it is applied to
-- production.
-- Verify: select slug, identity from public.industries order by slug; every row has an identity, no row is the default
-- except 'other' and industries added later.
-- Rollback: sql/rollback/zella_industry_identity_rollback.sql (refuses while any owner edit exists, and on drift).
-- Tests: tests/industry_identity/run.sh.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; known constant jsonb := '{
  "public.zella_industry_identity_valid(jsonb)": "68c3b977a2037ab9aa4a060ae3238810",
  "public.zella_industry_identity_seed(text)": "e6c5aaae1a0ac4a383ebf7439f5cc545",
  "public.zella_contrast_ratio(text,text)": "f54b3c77e0324e1d3e6874bbb5aa31c7",
  "public.zella_admin_industry_identity_save(uuid,jsonb)": "401eec69d8c36b8de920aabfb30fa23e"
}';
begin
  if to_regprocedure('public.zella_admin_require(text)') is null or to_regprocedure('public.zella_admin_audit(text,text,uuid,uuid,jsonb,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: zella_admin_require or zella_admin_audit is missing';
  end if;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is not null then
      if md5(pg_get_functiondef(to_regprocedure(s))) <> known ->> s then
        raise exception 'VERSION_MISMATCH: a different % already exists', s;
      end if;
    end if;
  end loop;
end $$;

-- the one list of pictures (web/src/admin/spaces/identity.js ART_KEYS must match; web test checks)
create or replace function public.zella_industry_identity_valid(p_identity jsonb) returns boolean
language sql immutable set search_path = '' as $$
  select coalesce(jsonb_typeof(p_identity) = 'object'
    and (select array_agg(k order by k) from jsonb_object_keys(p_identity) k) = array['art','deep','ink','tint']
    and p_identity ->> 'tint' ~ '^#[0-9A-Fa-f]{6}$' and p_identity ->> 'deep' ~ '^#[0-9A-Fa-f]{6}$' and p_identity ->> 'ink' ~ '^#[0-9A-Fa-f]{6}$'
    and p_identity ->> 'art' = any (array['salon','spa','dental','health','plumbing','electrical','hvac','cleaning','home','landscaping','pest','vet','fitness','legal','finance','insurance','realestate','property','restaurant','hospitality','travel','auto','education','childcare','photo','retail','professional','generic']), false);
$$;

-- the seeded identity of an industry by slug; the neutral default for any other slug
create or replace function public.zella_industry_identity_seed(p_slug text) returns jsonb
language sql immutable set search_path = '' as $$
  select coalesce((select jsonb_build_object('tint', t, 'deep', d, 'ink', i, 'art', a) from (values
    ('automotive','#E3ECF7','#8BA8D0','#1F385C','auto'),
    ('beauty-salon','#F7E7E3','#D0998B','#5C2B1F','salon'),
    ('childcare','#F7F2E3','#D0BF8B','#5C4C1F','childcare'),
    ('cleaning-services','#E3F4F7','#8BC4D0','#1F525C','cleaning'),
    ('dental','#E3F7F2','#8BD0BF','#1F5C4C','dental'),
    ('ecommerce','#ECE3F7','#A88BD0','#381F5C','retail'),
    ('education','#E3E7F7','#8B97D0','#1F295C','education'),
    ('electrical','#F7F3E3','#D0C28B','#5C501F','electrical'),
    ('financial-services','#E3F7ED','#8BD0AD','#1F5C3D','finance'),
    ('fitness','#F7EDE3','#D0AD8B','#5C3D1F','fitness'),
    ('healthcare','#E3F7F5','#8BD0CA','#1F5C57','health'),
    ('home-services','#F7ECE3','#D0A88B','#5C381F','home'),
    ('hospitality','#F7E3EA','#D08BA2','#5C1F33','hospitality'),
    ('hvac','#E3F0F7','#8BB9D0','#1F475C','hvac'),
    ('insurance','#E3EAF7','#8BA2D0','#1F335C','insurance'),
    ('landscaping-lawn-care','#EAF7E3','#A2D08B','#335C1F','landscaping'),
    ('legal','#EDE3F7','#AD8BD0','#3D1F5C','legal'),
    ('other','#F7F0E3','#D0B98B','#5C471F','generic'),
    ('pest-control','#F0F7E3','#B9D08B','#475C1F','pest'),
    ('pet-care-veterinary','#ECF7E3','#A8D08B','#385C1F','vet'),
    ('photography-events','#F7E3F7','#D08BD0','#5C1F5C','photo'),
    ('plumbing','#E3EDF7','#8BADD0','#1F3D5C','plumbing'),
    ('professional-services','#E3E5F7','#8B91D0','#1F245C','professional'),
    ('property-management','#F7EAE3','#D0A28B','#5C331F','property'),
    ('real-estate','#E8E3F7','#9C8BD0','#2E1F5C','realestate'),
    ('restaurant','#F7E5E3','#D0918B','#5C241F','restaurant'),
    ('spa-wellness','#F7E3F0','#D08BB9','#5C1F47','spa'),
    ('travel','#E3F5F7','#8BCAD0','#1F575C','travel')
  ) v(slug, t, d, i, a) where v.slug = p_slug), '{"tint":"#F1EFEA","deep":"#C9C5BC","ink":"#3B3F4C","art":"generic"}'::jsonb);
$$;

-- WCAG 2.2 contrast ratio of two #RRGGBB colors, unrounded (rounding first would let 4.496:1 pass as 4.50)
create or replace function public.zella_contrast_ratio(p_a text, p_b text) returns numeric
language sql immutable set search_path = '' as $$
  with c(x, n) as (values (p_a, 1), (p_b, 2)),
  ch as (select n, ('x' || substr(x, k, 2))::bit(8)::int / 255.0 v, k from c, (values (2), (4), (6)) s(k)),
  lin as (select n, k, case when v <= 0.04045 then v / 12.92 else power((v + 0.055) / 1.055, 2.4) end l from ch),
  lum as (select n, sum(l * case k when 2 then 0.2126 when 4 then 0.7152 else 0.0722 end) y from lin group by n)
  select ((max(y) + 0.05) / (min(y) + 0.05))::numeric from lum;
$$;

-- the column, seeded only when this file adds it: a later run never overwrites an owner's choice (neutral or not)
do $$ begin
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'industries' and column_name = 'identity') then
    alter table public.industries add column identity jsonb not null
      default '{"tint":"#F1EFEA","deep":"#C9C5BC","ink":"#3B3F4C","art":"generic"}'::jsonb;
    update public.industries set identity = public.zella_industry_identity_seed(slug)
     where public.zella_industry_identity_seed(slug) <> identity;
  end if;
end $$;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'industries_identity_shape' and conrelid = 'public.industries'::regclass) then
    alter table public.industries add constraint industries_identity_shape check (public.zella_industry_identity_valid(identity));
  end if;
end $$;

create or replace function public.zella_admin_industry_identity_save(p_industry_id uuid, p_identity jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_old jsonb; v_new jsonb;
begin
  perform public.zella_admin_require('platform.configure');
  if not public.zella_industry_identity_valid(p_identity) then raise exception 'INVALID_IDENTITY'; end if;
  v_new := jsonb_build_object('tint', upper(p_identity ->> 'tint'), 'deep', upper(p_identity ->> 'deep'),
                              'ink', upper(p_identity ->> 'ink'), 'art', p_identity ->> 'art');
  select identity into v_old from public.industries where id = p_industry_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  if public.zella_contrast_ratio(v_new ->> 'ink', v_new ->> 'tint') < 4.5 then raise exception 'CONTRAST_TOO_LOW'; end if;
  if v_old = v_new then return jsonb_build_object('identity', v_new, 'changed', false); end if;
  update public.industries set identity = v_new where id = p_industry_id;
  perform public.zella_admin_audit('industry.identity_updated', 'industry', p_industry_id, null,
                                   jsonb_build_object('identity', v_old), jsonb_build_object('identity', v_new));
  return jsonb_build_object('identity', v_new, 'changed', true);
end $$;

revoke all on function public.zella_admin_industry_identity_save(uuid, jsonb) from public, anon;
grant execute on function public.zella_admin_industry_identity_save(uuid, jsonb) to authenticated, service_role;
revoke all on function public.zella_contrast_ratio(text, text) from public, anon;
revoke all on function public.zella_industry_identity_valid(jsonb) from public, anon;
grant execute on function public.zella_contrast_ratio(text, text) to authenticated, service_role;
grant execute on function public.zella_industry_identity_valid(jsonb) to authenticated, service_role;
revoke all on function public.zella_industry_identity_seed(text) from public, anon, authenticated;
grant execute on function public.zella_industry_identity_seed(text) to service_role;

commit;
