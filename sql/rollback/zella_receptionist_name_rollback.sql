-- Zella Voice: undo sql/zella_receptionist_name.sql: the seven functions come back from zella_function_archive exactly, each
-- article that file changed and nobody has touched since reads as first published again (its second version is removed),
-- and the suggested questions go back while they are still that file's. An article or question changed since is left as it
-- is. The Audit logs entries stay (they are append only), and the suggested questions' updated_at is the time of this run.
-- Refuses, changing nothing:
--   ROLLBACK_DRIFT   a function is neither that file's version nor the one before it
--   ROLLBACK_ARCHIVE an archived original is missing or doesn't come back exactly
-- Read committed only, under the zella_schema_change lock. Safe to run twice.
-- Verify: tests/receptionist_name/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;

do $$
declare f record; d text; n_old int := 0; n_new int := 0; r record;
begin
  create temp table zella_rn (sig text primary key, was text not null, now_is text not null) on commit drop;
  insert into zella_rn values
    ('public.zella_admin_signup_decide(uuid,text,text,jsonb,text)', '6e7a201c3f14d728aa4ddfb51e084610', 'a0114a0b2be4e0c2bad5c56b05b5b06d'),
    ('public.zella_signup_auto_decide(uuid)', 'fbad8cd8d2816472c4b90dfdcc38e448', '619f48fe50f2ed493003dbad2b919633'),
    ('public.zella_signup_checklist_items(public.signup_applications)', 'f975c29bcd191cc36cb8304987538b0c', '954f63b13df811fec3fc72079ef558ce'),
    ('public.zella_signup_gate(text,integer)', '5db3963b17d4280b9e6f2073b94e200b', '4a00684c7cdf98d07fe0856c6eef7456'),
    ('public.zella_signup_hold_notice(uuid,text)', '3805011637a27a6c27fb908172f03f01', 'baf0d235443584f34f0acf1b24611bb2'),
    ('public.zella_signup_reasons()', '3b50109c9f75ac974e2df8e6bfc7d1ff', '60d740c7f806a8ded69ce228553e092d'),
    ('public.zella_support_reason_words(text)', 'd6f6b03db799a159a72d8f09561e7902', '2e4897164baa2d0c89a16b4f8f12811b');
  for f in select * from zella_rn order by sig loop
    d := md5(pg_get_functiondef(to_regprocedure(f.sig)));
    if d = f.was then n_old := n_old + 1; elsif d = f.now_is then n_new := n_new + 1;
    else raise exception 'ROLLBACK_DRIFT: % is not that file''s version (md5 %)', f.sig, d; end if;
  end loop;
  if n_old > 0 then
    if n_new > 0 or exists (select 1 from public.zella_function_archive where migration = 'zella_receptionist_name') then
      raise exception 'ROLLBACK_DRIFT: the old versions are already there, but part of that file still is';
    end if;
    return;   -- never applied, or already rolled back
  end if;
  for f in select * from zella_rn order by sig loop
    select z.definition into d from public.zella_function_archive z where z.migration = 'zella_receptionist_name' and z.signature = f.sig and z.definition_md5 = f.was;
    if not found then raise exception 'ROLLBACK_ARCHIVE: the archived original of % is missing', f.sig; end if;
    execute d;
    if md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.was then raise exception 'ROLLBACK_ARCHIVE: % did not come back as archived', f.sig; end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_receptionist_name';

  for r in select a.id, v.title, v.body, v.changed_at, v2.id as v2 from public.help_articles a
      join public.help_article_versions v on v.article_id = a.id and v.version = 1 and v.action = 'seeded'
      join public.help_article_versions v2 on v2.article_id = a.id and v2.version = 2 and v2.action = 'published' and v2.changed_by is null
     where a.status = 'published' and a.version = 2 and a.draft_title is null and a.draft_body is null and a.updated_by is null and a.published_by is null
       and a.title = regexp_replace(v.title, '\mAva\M', 'Siva', 'g') and a.body = regexp_replace(v.body, '\mAva\M', 'Siva', 'g')
       and (select count(*) from public.help_article_versions x where x.article_id = a.id) = 2
     for update of a loop
    update public.help_articles set title = r.title, body = r.body, version = 1, published_at = r.changed_at, updated_at = r.changed_at where id = r.id;
    delete from public.help_article_versions where id = r.v2;
  end loop;

  update public.platform_settings set value = '["What does Ava do?", "Which plan fits me?", "Why is my card held?", "I''m stuck on this step"]'::jsonb, updated_at = now()
   where key = 'support_chat_chips' and value = '["What does Siva do?", "Which plan fits me?", "Why is my card held?", "I''m stuck on this step"]'::jsonb;
end $$;
commit;
