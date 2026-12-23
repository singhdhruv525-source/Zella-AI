-- Rollback of sql/zella_opt_out_at_send.sql, exact: drops its four triggers and eight functions and brings the six functions it
-- replaced back from zella_function_archive. Messages it cancelled or blocked stay so (those people opted out). Refuses, changing
-- nothing: ROLLBACK_DRIFT when a function is neither that file's version nor the one before; ROLLBACK_ARCHIVE when an archived
-- original is missing or altered. The workflows may stay: they send the same with the functions of before. Before the rollbacks of
-- zella_send_unknown and zella_email_same_key. Read committed only, under the zella_schema_change lock. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
set local client_min_messages = warning;
do $$
declare e record; a record; v_live text;
begin
  for e in select * from (values ('public.zella_contact_address_lock(uuid,text,text,uuid,boolean)', 'af2a226f27b26459b2ee8b57a0ad9359'), ('public.zella_item_purpose(text)', 'bf8559f6403f354abc3d859cedd5dbda'),
      ('public.zella_send_purpose(uuid,jsonb)', '333360b0bbc374398da21fb065fcd177'), ('public.zella_send_refused(uuid,uuid,text,text,jsonb,text)', '7acbfad3da949b9e64eb44ee17bd4105'),
      ('public.zella_opt_out_cancel(uuid,uuid,text[],text)', 'd7b69daca05d2d38086e4432ddf34699'), ('public.zella_opt_out_lock_trg()', 'aba2d5879e90c8723d5c9f9f45094c2e'),
      ('public.zella_opt_out_cancel_trg()', '9f687aefeafdd0daac000df9258ccf1e'), ('public.zella_opt_out_flags_trg()', '6d0e71639baef8c7fa283daecfb58865')) v(sig, want) loop
    if to_regprocedure(e.sig) is not null and md5(pg_get_functiondef(to_regprocedure(e.sig))) <> e.want then
      raise exception 'ROLLBACK_DRIFT: % changed since', e.sig;
    end if;
  end loop;
  for e in select * from (values
      ('public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)', '4e198fda7b1958308d41b112b535013d', '185f2f4ff94c77c2fa23013363d5e15a'),
      ('public.zella_log_outbound_email(uuid,uuid,text,text,text,text,text,text,text,jsonb)', 'f87599969aa2f6d731eabceb3712707a', '8ab8010497e0deeb77a763833f3523d2'),
      ('public.zella_email_send_begin(uuid,jsonb)', '238773a803e6c5aad5e14b08830b1898', '00a993fbc792fbbad984725656aef825'),
      ('public.zella_business_email_mailbox_credentials(uuid)', '5b865c1980c24c489815a21505dd8be8', '9cba4df45560e032dfc042d0b0514593'),
      ('public.zella_call_attempt_begin(text,uuid,text,text)', '2c63fe4aa7e96bf16ef2b46f59919f24', '2a152bf414e3cb1b1a563420fff9ded7'),
      ('public.zella_meta_send_token(uuid)', 'e3302a77e0cb66d5af86a45064a8c626', '85befd0cf7e6f3969e3fa5a288ad672e')) v(sig, base, want) loop
    if to_regprocedure(e.sig) is null then raise exception 'ROLLBACK_DRIFT: % is missing', e.sig; end if;
    v_live := md5(pg_get_functiondef(e.sig::regprocedure));
    if v_live = e.base then continue; end if;
    if v_live <> e.want then raise exception 'ROLLBACK_DRIFT: % changed since (md5 %)', e.sig, v_live; end if;
    select * into a from public.zella_function_archive where migration = 'zella_opt_out_at_send' and signature = e.sig;
    if not found or a.definition_md5 <> e.base or md5(a.definition) <> e.base then
      raise exception 'ROLLBACK_ARCHIVE: the archived original of % is missing or altered', e.sig;
    end if;
    execute a.definition;
    if md5(pg_get_functiondef(e.sig::regprocedure)) <> e.base then raise exception 'ROLLBACK_DRIFT: % did not go back exactly', e.sig; end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_opt_out_at_send';
end $$;
drop trigger if exists aaa_zella_opt_out_lock on public.contact_consents;
drop trigger if exists zzz_zella_opt_out_cancel on public.contact_consents;
drop trigger if exists aaa_zella_opt_out_lock on public.customers;
drop trigger if exists zzz_zella_opt_out_flags on public.customers;
drop function if exists public.zella_opt_out_lock_trg(), public.zella_opt_out_cancel_trg(), public.zella_opt_out_flags_trg(),
  public.zella_opt_out_cancel(uuid, uuid, text[], text), public.zella_send_refused(uuid, uuid, text, text, jsonb, text),
  public.zella_send_purpose(uuid, jsonb), public.zella_item_purpose(text), public.zella_contact_address_lock(uuid, text, text, uuid, boolean);
commit;
