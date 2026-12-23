-- Exact rollback of sql/zella_oauth_token_rotation.sql: drops its two functions (nothing else was changed; the tokens kept
-- meanwhile stay). ROLLBACK_DRIFT, changing nothing, when one is not that file's version. Roll the Calendar Sync, Email
-- Sender and Follow-up Emails workflows back first. Read committed only, under the zella_schema_change lock. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f record;
begin
  for f in select * from (values ('public.zella_oauth_token_rotated(text,uuid,text,text)', 'd57daf6b101823875d471da26a50ff57'),
      ('public.zella_oauth_sign_in_refused(text,uuid,text)', '168af5a1535e6518668c28b4a949b03f')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % changed since', f.sig;
    end if;
  end loop;
end $$;
drop function if exists public.zella_oauth_token_rotated(text,uuid,text,text);
drop function if exists public.zella_oauth_sign_in_refused(text,uuid,text);
commit;
