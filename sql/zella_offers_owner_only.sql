-- Zella Voice: offers and discounts are set only by the owner (owner controls audit for Plans, 1 Dec 2026, item 7;
-- BIL-1, BIZ-7), and a business holds at most one discount a year (REQ-BIL-27).
-- Before: any admin with billing.manage could create, edit, submit, resume and apply an offer; the owner approved only
-- above the approval thresholds; nothing stopped a second discount in the same year.
-- After (exact text replacements, each function md5 checked and archived first):
--   zella_offer_save: a Zella Voice owner only (OWNER_ONLY), after the billing.manage check as before.
--   zella_offer_transition: submit, approve, reject, resume and back_to_draft are owner only (OWNER_ONLY). pause, end_now
--     and archive stay open to billing.manage, so any billing admin can still stop an offer at once (INC-1).
--     The second-person rule on approve is unchanged.
--   zella_offer_apply_admin (giving one business a discount): owner only.
--   zella_offer_redeem_core: refuses one_per_year when the business already holds a pending or confirmed redemption of
--     any offer made in the last 12 months (after the existing already_claimed and limit checks), under a per business
--     lock so two claims at the same moment can't both pass. A retry with the same key still answers the first result.
--   zella_offer_reason_text: the words for one_per_year.
-- Not changed (listed in docs/admin/PLANS_BACKEND_MAP.md for the owner): who may cancel or reverse a claim
-- (zella_offer_cancel_claim, zella_offer_set_redemption stay billing.manage), the approval thresholds, and whether custom
-- negotiated deals count toward one a year (owner question 4). No price, discount value or threshold is added (BIZ-7).
-- Each function must be production's version (md5 below, from the isolated copy built by tests/lib/build_live.sh) or
-- exactly this file's, otherwise VERSION_MISMATCH and nothing changes. Safe to run twice.
-- Needs the owner's approval before it is applied to production. Rollback: sql/rollback/zella_offers_owner_only_rollback.sql.
-- Tests: tests/offers_owner_only/run.sh.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

-- replace one exact, unique block of a function; skip when the function already holds the new text
create or replace function pg_temp.zella_offers_owner_only_swap(p_sig text, p_md5 text, p_old text, p_new text) returns void
language plpgsql as $$
declare d text := pg_get_functiondef(p_sig::regprocedure);
begin
  if position(p_new in d) > 0 then return; end if;
  -- the original, or this file's earlier swap of the same function (its original is archived first)
  if md5(d) <> p_md5 and not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_offers_owner_only'
                                       and a.signature = p_sig and a.definition_md5 = p_md5) then raise exception 'VERSION_MISMATCH: % is not a version this file was written for', p_sig; end if;
  if (length(d) - length(replace(d, p_old, ''))) / length(p_old) <> 1 then raise exception 'VERSION_MISMATCH: % block not found once', p_sig; end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_offers_owner_only', p_sig, d, md5(d)) on conflict (migration, signature) do nothing;
  execute replace(d, p_old, p_new);
end $$;

do $$
declare s text; known constant jsonb := '{
    "public.zella_offer_save(uuid,jsonb)": ["3b74b46c147dec6ca9079fa5980d2211", "fe1fdf2df7673c89e1e40bfaf5b7d2cc"],
    "public.zella_offer_transition(uuid,text,text)": ["87e36efff07d6b1d5118f77034bfc46a", "676bf09845fae5af1155a2abf6af79e8"],
    "public.zella_offer_apply_admin(uuid,uuid,text,text)": ["1544af760ec0cd2735e2b88ab0362405", "3f39c4397f18345b9feaf780b69e5d5a"],
    "public.zella_offer_redeem_core(uuid,uuid,text,text,text)": ["bbdabe8a60a313dee4cbd81b02718791", "d1617bad35a3e0f3a12ab22476b3b851"],
    "public.zella_offer_reason_text(text)": ["4c4a9dd0997c8cfcded277802bbf4905", "961a7b6246f6a9c49252615d3afe9070"]
  }';
begin
  if to_regclass('public.zella_function_archive') is null or to_regprocedure('public.zella_is_zella_owner()') is null then
    raise exception 'VERSION_MISMATCH: zella_function_archive or zella_is_zella_owner is missing';
  end if;
  for s in select jsonb_object_keys(known) loop   -- every function checked before any is changed
    if to_regprocedure(s) is null or md5(pg_get_functiondef(s::regprocedure)) not in (known -> s ->> 0, known -> s ->> 1) then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
    end if;
  end loop;

  perform pg_temp.zella_offers_owner_only_swap('public.zella_offer_save(uuid,jsonb)', '3b74b46c147dec6ca9079fa5980d2211',
    E'  if not public.zella_admin_can(''billing.manage'') then raise exception ''NOT_ALLOWED''; end if;\n',
    E'  if not public.zella_admin_can(''billing.manage'') then raise exception ''NOT_ALLOWED''; end if;\n'
    || E'  if not public.zella_is_zella_owner() then raise exception ''OWNER_ONLY''; end if;   /* zella_offers_owner_only: BIL-1 */\n');

  perform pg_temp.zella_offers_owner_only_swap('public.zella_offer_transition(uuid,text,text)', '87e36efff07d6b1d5118f77034bfc46a',
    E'  if not public.zella_admin_can(''billing.manage'') then raise exception ''NOT_ALLOWED''; end if;\n',
    E'  if not public.zella_admin_can(''billing.manage'') then raise exception ''NOT_ALLOWED''; end if;\n'
    || E'  -- only the owner starts or changes an offer; any billing admin can still stop one /* zella_offers_owner_only: BIL-1 */\n'
    || E'  if coalesce(p_action, '''') not in (''pause'', ''end_now'', ''archive'') and not public.zella_is_zella_owner() then raise exception ''OWNER_ONLY''; end if;\n');

  perform pg_temp.zella_offers_owner_only_swap('public.zella_offer_apply_admin(uuid,uuid,text,text)', '1544af760ec0cd2735e2b88ab0362405',
    E'  if not public.zella_admin_can(''billing.manage'') then raise exception ''NOT_ALLOWED''; end if;\n',
    E'  if not public.zella_admin_can(''billing.manage'') then raise exception ''NOT_ALLOWED''; end if;\n'
    || E'  if not public.zella_is_zella_owner() then raise exception ''OWNER_ONLY''; end if;   /* zella_offers_owner_only: BIL-1 */\n');

  perform pg_temp.zella_offers_owner_only_swap('public.zella_offer_redeem_core(uuid,uuid,text,text,text)', 'bbdabe8a60a313dee4cbd81b02718791',
    E'    elsif o.max_redemptions is not null and v_total >= o.max_redemptions then v_reason := ''limit_reached'';\n',
    E'    elsif o.max_redemptions is not null and v_total >= o.max_redemptions then v_reason := ''limit_reached'';\n'
    || E'    -- REQ-BIL-27: at most one discount a year per business, across offers, one claim at a time /* zella_offers_owner_only */\n'
    || E'    elsif exists (\n'
    || E'      select 1 from public.offer_redemptions x where x.business_id = p_business and x.status in (''pending'', ''confirmed'')\n'
    || E'         and x.created_at > now() - interval ''1 year'') then\n'
    || E'      v_reason := ''one_per_year'';\n');

  perform pg_temp.zella_offers_owner_only_swap('public.zella_offer_redeem_core(uuid,uuid,text,text,text)', 'bbdabe8a60a313dee4cbd81b02718791',
    E'  perform pg_advisory_xact_lock(hashtextextended(p_key, 0));\n',
    E'  perform pg_advisory_xact_lock(hashtextextended(p_key, 0));\n'
    || E'  -- and one claim per business at a time, so two offers claimed at once can''t both pass one a year /* zella_offers_owner_only */\n'
    || E'  perform pg_advisory_xact_lock(hashtextextended(''zella_offer_business:'' || p_business::text, 0));\n');

  perform pg_temp.zella_offers_owner_only_swap('public.zella_offer_reason_text(text)', '4c4a9dd0997c8cfcded277802bbf4905',
    E'    when ''too_many_attempts'' then',
    E'    when ''one_per_year'' then ''Your business has already used a discount in the last 12 months. Only one discount a year can be used.''\n'
    || E'    when ''too_many_attempts'' then');

  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> known -> s ->> 1 then raise exception 'VERSION_MISMATCH: % after the change is not this file''s version', s; end if;
  end loop;
end $$;

commit;
