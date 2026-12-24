-- Zella Voice: "ready to go live" includes the fallback number (D-228; UX-1). Found while repairing the tests, 23 Dec 2026.
-- WHY: since sql/zella_fallback_number_required.sql a business can't go live without a valid fallback number, but the go live checklist
--   (zella_activation_checks) didn't look at it: every item could be ticked, "Go live" was offered, and then refused.
-- WHAT: one more item, "A fallback number a person answers", by the very function the refusal uses (zella_fallback_number). It shows on
--   the CRM's go live card, the business's page in the admin dashboard and in the weekly "still to do" notice, which all print what the
--   server sends. Until it is done the report isn't ready, so "Go live" says what is missing instead of failing. The refusal stays.
--   A business that is live already isn't stopped; one with no number (from before the rule) now sees that something needs attention.
-- VERSION GUARD (DB-3): production's version of the function (its original in zella_function_archive) or this file's; otherwise
--   VERSION_MISMATCH and nothing changes. No table, row or permission changes. Safe to run twice (DB-2).
-- NEEDS: sql/zella_fallback_number_required.sql (applied).
-- TESTS: tests/activation_fallback/run.sh. Isolated Postgres only.
-- ROLLBACK: sql/rollback/zella_activation_fallback_rollback.sql (exact). DEPLOY: with the owner's approval (NN-4). Database only.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
set local client_min_messages = warning;
do $do$
declare sig constant text := 'public.zella_activation_checks(uuid)'; v text; d text;
begin
  if to_regclass('public.zella_function_archive') is null or to_regprocedure(sig) is null
     or to_regprocedure('public.zella_fallback_number(uuid,text)') is null then raise exception 'VERSION_MISMATCH: something this file needs is missing'; end if;
  d := pg_get_functiondef(to_regprocedure(sig)); v := md5(d);
  if v = '06b35b46f32f33d52688605420265167' then
    if not exists (select 1 from public.zella_function_archive where migration = 'zella_activation_fallback' and signature = sig and definition_md5 = '695095b914c7022f1ce4c965dccd4662') then
      raise exception 'VERSION_MISMATCH: % is this file''s version, but its archived original is missing', sig;
    end if;
    return;   -- applied already
  end if;
  if v <> '695095b914c7022f1ce4c965dccd4662' then raise exception 'VERSION_MISMATCH: % is not the version this file replaces (md5 %)', sig, v; end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_activation_fallback', sig, d, v);
  execute replace(d, $old$      ('knowledge', 'At least one approved answer is ready',$old$, $new$      ('fallback', 'A fallback number a person answers', public.zella_fallback_number(p_business_id) is not null),
      ('knowledge', 'At least one approved answer is ready',$new$);
  if md5(pg_get_functiondef(to_regprocedure(sig))) <> '06b35b46f32f33d52688605420265167' then raise exception 'VERSION_MISMATCH: the edit of % gave another version', sig; end if;
end $do$;
commit;
