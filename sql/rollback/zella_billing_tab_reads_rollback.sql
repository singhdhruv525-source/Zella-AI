-- Rollback of sql/zella_billing_tab_reads.sql: drops the new reads, the card reminder and the preview cache; gives the
-- three wrapped functions back their names and bodies; restores zella_billing_card and the one argument
-- zella_admin_business_billing exactly (from the archive). Refuses (ROLLBACK_DRIFT) if a function that file made has
-- changed since, and (ROLLBACK_HAS_DATA) while a cached preview exists. Safe to run twice.
begin;

do $$
declare s text; d text; v_has boolean;
  owned constant jsonb := '{
    "public.zella_admin_billing_next_bill(uuid)": "e660b0f6b1134159ac417153b85b2d25",
    "public.zella_admin_billing_next_bill_target(uuid)": "7aa1654f035323435ff4f2b9f4dd6a1d",
    "public.zella_admin_billing_timeline(uuid,integer,integer)": "a5c8b8c152e19b777a928d9da03cd871",
    "public.zella_admin_business_billing(uuid,integer,integer)": "2447ceab548d60fe83ded7a48747dba6",
    "public.zella_admin_card_reminder(uuid,text)": "42ae98f8cf05c939e8a3e8cee8fd6895",
    "public.zella_admin_disputes(uuid,integer)": "af34aa041bbd95e8fcf0cc3a2179f7c6",
    "public.zella_admin_document_link(uuid,text)": "2d3d11549d998fe662a1a1523b8e2ef9",
    "public.zella_admin_extras_page(uuid,boolean,integer,integer,uuid,boolean)": "1e254463a942939f775a651cb9340b63",
    "public.zella_billing_actor_role(uuid,uuid)": "36204062b31908aa0d102b6c41ecdb18",
    "public.zella_billing_next_bill_store(uuid,jsonb)": "d39503dab4f90e1e7a3a831b7e8e34a0",
    "public.zella_owner_billing_costs(uuid,integer)": "1f9b2ed240118e19ffc39f3e02386305"
  }';
  known constant jsonb := '{
    "public.zella_admin_business_billing(uuid)": ["194614ee9eacc2f3c4a429e4054efc33", "gone"],
    "public.zella_billing_card(uuid)": ["1ebed3586c6d3a65bdb8f558210bee02", "e630e97c5f3901ca6f862477f6007d5f"]
  }';
  renamed constant jsonb := '{
    "zella_admin_billing_payments(uuid,text,integer,integer)": ["zella_admin_billing_payments_v1", ["6f43237155f9ee505f7086afdbd350ba"], "0e696dcdc031470bb4a16e350598626e", "2469323b4367c5e1881befebf75e9e4e"],
    "zella_billing_overview(uuid)": ["zella_billing_overview_v1", ["60ff47ecb6c23b6bd7b82f0009096b34", "60ace1d47f5cf0701d64447deef81b87"], "0e78b95288b7580650f14fc542509f9f", "a6c2afce919ccd54ecd678ba663e287e"],
    "zella_stripe_on_customer_subscription_updated(billing_events,jsonb)": ["zella_stripe_subscription_updated_v1", ["2fb9b5068310359f6e63b2188a26b961"], "4429c64cf95c31009a50a2dd0d408875", "a3f530b482b5837872132ac84acc32b0"]
  }';
begin
  if not exists (select 1 from public.zella_function_archive where migration = 'zella_billing_tab_reads') then return; end if;   -- already rolled back
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_billing_tab_reads.sql made', s;
    end if;
  end loop;
  if md5(pg_get_functiondef('public.zella_billing_card(uuid)'::regprocedure)) <> known #>> '{public.zella_billing_card(uuid),1}' then
    raise exception 'ROLLBACK_DRIFT: zella_billing_card has changed';
  end if;
  for s in select jsonb_object_keys(renamed) loop
    if md5(pg_get_functiondef(('public.' || (renamed -> s ->> 0) || substring(s from '\(.*\)$'))::regprocedure)) <> renamed -> s ->> 2
       or md5(pg_get_functiondef(('public.' || s)::regprocedure)) <> renamed -> s ->> 3 then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_billing_tab_reads.sql', s;
    end if;
  end loop;
  lock table public.billing_next_bill_previews in access exclusive mode;
  execute 'select exists (select 1 from public.billing_next_bill_previews)' into v_has;
  if v_has then raise exception 'ROLLBACK_HAS_DATA: cached previews exist; a person decides'; end if;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null then execute format('drop function %s', s::regprocedure); end if;
  end loop;
  for s in select jsonb_object_keys(renamed) loop
    execute format('drop function public.%s', s);
    execute format('alter function public.%s rename to %I', (renamed -> s ->> 0) || substring(s from '\(.*\)$'), split_part(s, '(', 1));
  end loop;
  for s in select signature from public.zella_function_archive where migration = 'zella_billing_tab_reads' loop
    execute (select definition from public.zella_function_archive where migration = 'zella_billing_tab_reads' and signature = s);
  end loop;
  revoke execute on function public.zella_admin_business_billing(uuid) from public, anon;
  grant execute on function public.zella_admin_business_billing(uuid) to authenticated, service_role;
  delete from public.zella_function_archive where migration = 'zella_billing_tab_reads';
end $$;
drop table if exists public.billing_next_bill_previews;
commit;
