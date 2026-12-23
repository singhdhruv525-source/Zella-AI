-- Zella Voice: the AI receptionist's starting name in the database's own words is Siva (owner, 23 Dec 2026: "siva chnage
-- name to siva"; D-365). Rules DB-3 (version guards), ARC-1 (one source: web/src/receptionistName.js for the screens).
-- A name a business chose for its receptionist is data and is never touched.
-- Purpose:
--   1. Seven functions that say the name to applicants and the team (approval and hold notices, the checklist, the review
--      reasons, the chat's reasons): the same functions, "Ava" now "Siva". Nothing else in them changes.
--   2. The Help library: an article that still reads exactly as it was first published (sql/seed/zella_help_articles_seed.sql)
--      gets the new name as its next published version, in its history and in Audit logs. An article anyone has edited,
--      published again, archived or has a draft of is left alone and listed at the end, for the team to change in the
--      admin dashboard.
--   3. The Help chat's suggested questions: only while they are the four it started with; changed ones are listed.
-- Replaces (archived in zella_function_archive): the versions of sql/zella_signup_hold.sql, sql/zella_signup_approval.sql,
-- sql/zella_signup_provision.sql and sql/zella_support_chat.sql, by md5 below.
-- Version guard (DB-3): each function is the version before (first md5) or this file's (second); all seven the same way;
-- otherwise VERSION_MISMATCH and nothing changes. Owners and grants stay as they are (create or replace).
-- Read committed only, under the zella_schema_change lock. Safe to run twice.
-- Answers one row per text that still has the old name, or none.
-- Verify: tests/receptionist_name/run.sh (isolated database only).
-- Rollback: sql/rollback/zella_receptionist_name_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4).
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
declare f record; d text; n_old int := 0; n_new int := 0; h public.help_articles;
begin
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.help_articles') is null or to_regclass('public.platform_settings') is null then
    raise exception 'VERSION_MISMATCH: a table this file needs is missing (sql/zella_support_chat.sql goes first)';
  end if;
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
    if to_regprocedure(f.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', f.sig; end if;
    d := md5(pg_get_functiondef(to_regprocedure(f.sig)));
    if d = f.was then n_old := n_old + 1;
    elsif d = f.now_is then n_new := n_new + 1;
      if not exists (select 1 from public.zella_function_archive z where z.migration = 'zella_receptionist_name' and z.signature = f.sig and z.definition_md5 = f.was) then
        raise exception 'VERSION_MISMATCH: % is this file''s version, but its archived original is missing', f.sig;
      end if;
    else raise exception 'VERSION_MISMATCH: % is not the version this file replaces (md5 %)', f.sig, d; end if;
  end loop;
  if n_old > 0 and n_new > 0 then raise exception 'VERSION_MISMATCH: % of the 7 functions are this file''s and % are not', n_new, n_old; end if;

  -- 1. the functions
  if n_old > 0 then
    for f in select * from zella_rn order by sig loop
      d := pg_get_functiondef(to_regprocedure(f.sig));
      insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_receptionist_name', f.sig, d, f.was);
      execute regexp_replace(d, '\mAva\M', 'Siva', 'g');
      if md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.now_is then
        raise exception 'VERSION_MISMATCH: % did not become this file''s version (md5 %)', f.sig, md5(pg_get_functiondef(to_regprocedure(f.sig)));
      end if;
    end loop;
  end if;

  -- 2. the articles nobody has touched since they were first published
  for h in select a.* from public.help_articles a
      join public.help_article_versions v on v.article_id = a.id and v.version = 1 and v.action = 'seeded'
     where a.status = 'published' and a.version = 1 and a.draft_title is null and a.draft_body is null
       and a.updated_by is null and a.published_by is null and a.title = v.title and a.body = v.body
       and (select count(*) from public.help_article_versions x where x.article_id = a.id) = 1
       and (a.title ~ '\mAva\M' or a.body ~ '\mAva\M')
     order by a.slug for update of a loop
    update public.help_articles set title = regexp_replace(title, '\mAva\M', 'Siva', 'g'), body = regexp_replace(body, '\mAva\M', 'Siva', 'g'),
      version = 2, published_at = now(), updated_at = now() where id = h.id returning * into h;
    perform public.zella_help_article_log(h, 'published');
  end loop;

  -- 3. the suggested questions, only while they are the ones the chat started with
  update public.platform_settings set value = '["What does Siva do?", "Which plan fits me?", "Why is my card held?", "I''m stuck on this step"]'::jsonb, updated_at = now()
   where key = 'support_chat_chips' and value = '["What does Ava do?", "Which plan fits me?", "Why is my card held?", "I''m stuck on this step"]'::jsonb;
end $$;
commit;

-- texts someone has changed, or archived, that still have the old name: change them in the admin dashboard, Help assistant
select 'article' as what, a.slug as which, a.status from public.help_articles a
 where concat_ws(' ', a.title, a.body, a.draft_title, a.draft_body) ~ '\mAva\M'
union all
select 'setting', s.key, null from public.platform_settings s where s.key like 'support\_chat\_%' and s.value::text ~ '\mAva\M'
order by 1, 2;
