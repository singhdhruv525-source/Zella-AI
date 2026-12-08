-- Rollback of sql/zella_number_order_approvers.sql: puts the six changed number order functions back exactly as
-- production had them (from zella_function_archive), removes zella_number_orders_remind and its cron job and the
-- waiting index. number_orders.reminded_at is kept with its values (a rollback never deletes data). Refuses
-- (ROLLBACK_DRIFT) while an order the partner approved is still being placed (only an owner account could finish it
-- afterwards), or if any function differs from that file's version. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  f record; d text;
  mine constant jsonb := '{
    "public.zella_number_orders_remind()": "b70260e82721bb76898752b1d63ddb64"
  }';
  replaced constant jsonb := '{
    "public.zella_number_order_decide(uuid,uuid,boolean,text)": ["6bed4bb76fb04d690d6dba0bcf878556", "87881845d2ef72610b9784522a970e9a"],
    "public.zella_number_order_claim(uuid,uuid)": ["5be0217661298653400125c01497dd52", "a1a434572c60e6295af080c577150026"],
    "public.zella_number_order_finish(uuid,uuid,text,text,text,text,text)": ["2f70695a5cb57a24e454d0c19fbc99ed", "6b247b8a912c44e7ae4191c3750cb215"],
    "public.zella_number_order_resolve(uuid,uuid,text,text,text,text)": ["06f3385235c28d535a1bcf5b26d8a379", "48e89ab77ee79521866d80a1379cb8ab"],
    "public.zella_number_order_cancel(uuid,uuid,text)": ["2e3996e7bc6f13664d73e5a476c1abc9", "b5a21f78a6e6ccc6c9d7f8235cc9d9a2"],
    "public.zella_number_orders_list(uuid,integer)": ["2bfd73dc45d808eb281915eef75bf426", "c25a1977dc4dad1a8457a033e24baa96"]
  }';
begin
  if exists (select 1 from public.number_orders o left join public.platform_admins pa on pa.user_id = o.decided_by
              where o.status in ('approved', 'placing', 'needs_check') and coalesce(pa.role, '') <> 'zella_owner') then
    raise exception 'ROLLBACK_DRIFT: an order approved by the partner is still open; finish or resolve it first';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_number_order_approvers.sql', f.sig;
    end if;
  end loop;
  for f in select key as sig, value ->> 0 as before, value ->> 1 as after from jsonb_each(replaced) loop
    d := pg_get_functiondef(f.sig::regprocedure);
    if md5(d) = f.before then continue; end if;
    if md5(d) <> f.after then raise exception 'ROLLBACK_DRIFT: % has changed since zella_number_order_approvers.sql', f.sig; end if;
    select a.definition into d from public.zella_function_archive a where a.migration = 'zella_number_order_approvers' and a.signature = f.sig;
    if d is null or md5(d) <> f.before then raise exception 'ROLLBACK_DRIFT: no archived definition of %', f.sig; end if;
    execute d;
  end loop;
end $$;

do $$ begin
  -- two steps: cron.job is only named once the cron schema is known to exist (a database without pg_cron skips this)
  if to_regnamespace('cron') is not null then
    if exists (select 1 from cron.job where jobname = 'zella_number_orders_remind') then
      perform cron.unschedule('zella_number_orders_remind');
    end if;
  end if;
end $$;
drop function if exists public.zella_number_orders_remind();
drop index if exists public.number_orders_waiting_idx;
delete from public.zella_function_archive where migration = 'zella_number_order_approvers';

commit;
