-- Rollback of sql/zella_billing_tab_reads.sql: drops the new reads, the card reminder and the preview cache; gives the
-- two wrapped functions back their names and bodies (either starting version of zella_billing_overview); restores the
-- one argument zella_admin_business_billing exactly (from the archive). Refuses (ROLLBACK_DRIFT) if a function that file made has
-- changed since, and (ROLLBACK_HAS_DATA) while a cached preview exists. Safe to run twice.
begin;

do $$
declare s text; d text; v_has boolean;
  owned constant jsonb := '{
    "public.zella_admin_billing_next_bill(uuid)": "720b1d8462fe7a345ae84404c15e6d01",
    "public.zella_admin_billing_next_bill_target(uuid)": "7aa1654f035323435ff4f2b9f4dd6a1d",
    "public.zella_admin_billing_timeline(uuid,integer,integer)": "54f7e0605f9da24f8261ffe75fd0b08b",
    "public.zella_admin_business_billing(uuid,integer,integer)": "fdf938a659d0664b9e2d3e198e80b14a",
    "public.zella_admin_card_reminder(uuid,text)": "898476befca3ae72920e9f8efeb1a63c",
    "public.zella_admin_disputes(uuid,integer)": "af34aa041bbd95e8fcf0cc3a2179f7c6",
    "public.zella_admin_document_link(uuid,text)": "2d3d11549d998fe662a1a1523b8e2ef9",
    "public.zella_admin_extras_page(uuid,boolean,integer,integer,uuid,boolean)": "1ef0868a1ef8b213722e7ab2722ba8bd",
    "public.zella_billing_actor_role(uuid,uuid)": "36204062b31908aa0d102b6c41ecdb18",
    "public.zella_billing_next_bill_store(uuid,jsonb)": "3da4256e1af14c6edd7cb628790233c8",
    "public.zella_owner_billing_costs(uuid,integer)": "5493923893ccc9faea6165e4f9093870"
  }';
  -- name: [renamed to, [starting md5s], [renamed md5s, paired with the starting ones], md5 of that file's wrapper]
  renamed constant jsonb := '{
    "zella_admin_billing_payments(uuid,text,integer,integer)": ["zella_admin_billing_payments_v1", ["0f41e0aa81016474f21a4930fce99b35"], ["e2b799be38e665709132b6b24294050f"], "2469323b4367c5e1881befebf75e9e4e"],
    "zella_billing_overview(uuid)": ["zella_billing_overview_v1", ["60ff47ecb6c23b6bd7b82f0009096b34", "60ace1d47f5cf0701d64447deef81b87"], ["0e78b95288b7580650f14fc542509f9f", "dc9219c92f0ca789f53315f0b3733035"], "a6c2afce919ccd54ecd678ba663e287e"]
  }';
begin
  if not exists (select 1 from public.zella_function_archive where migration = 'zella_billing_tab_reads') then return; end if;   -- already rolled back
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_billing_tab_reads.sql made', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(renamed) loop
    if not (renamed -> s -> 2) ? md5(pg_get_functiondef(('public.' || (renamed -> s ->> 0) || substring(s from '\(.*\)$'))::regprocedure))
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
