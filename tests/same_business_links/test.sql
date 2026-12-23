-- zella_same_business_links checks on an ISOLATED copy of production (tests/same_business_links/run.sh). Synthetic data
-- only: the Batch 3 fixture (business Alpha and business Beta). Rolled back. Runs as the server (postgres), so only
-- the database's keys can refuse: no app permission is involved.
\set ON_ERROR_STOP on
\timing off
begin;
\ir ../batch3/fixture.sql
insert into public.conversations (id, business_id, channel) values ('b3000000-0000-0000-0000-00000000c0a1', 'b3000000-0000-0000-0000-0000000000a1', 'sms');
-- a note in Beta pointing at Alpha's conversation: refused by the database itself
do $$ begin
  begin
    insert into public.conversation_notes (business_id, conversation_id, body) values ('b3000000-0000-0000-0000-0000000000b1', 'b3000000-0000-0000-0000-00000000c0a1', 'cross');
    raise exception 'a note linked to another business''s conversation was accepted';
  exception when foreign_key_violation then null;
  end;
end $$;
select 'PASS a row linking two businesses is refused by the database (conversation_notes -> conversations)';
-- the same business still works, and deleting the parent still follows its own rule (cascade, set null)
insert into public.conversation_notes (business_id, conversation_id, body) values ('b3000000-0000-0000-0000-0000000000a1', 'b3000000-0000-0000-0000-00000000c0a1', 'same');
insert into public.customers (id, business_id, first_name, phone) values ('b3000000-0000-0000-0000-00000000c0c1', 'b3000000-0000-0000-0000-0000000000a1', 'Linked', '+15553339876');
update public.conversations set customer_id = 'b3000000-0000-0000-0000-00000000c0c1' where id = 'b3000000-0000-0000-0000-00000000c0a1';
delete from public.customers where id = 'b3000000-0000-0000-0000-00000000c0c1';
do $$ begin
  if (select customer_id from public.conversations where id = 'b3000000-0000-0000-0000-00000000c0a1') is not null then raise exception 'set null did not run'; end if;
end $$;
delete from public.conversations where id = 'b3000000-0000-0000-0000-00000000c0a1';
do $$ begin
  if exists (select 1 from public.conversation_notes where conversation_id = 'b3000000-0000-0000-0000-00000000c0a1') then raise exception 'cascade did not run'; end if;
end $$;
select 'PASS same-business links still work, and parent deletes still cascade or set null as before';
-- every link between two business-owned tables has its validated same-business key
do $$ declare missing text; begin
  select string_agg(cl.relname || '.' || a.attname, ', ') into missing
    from pg_constraint c join pg_class cl on cl.oid = c.conrelid join pg_class pcl on pcl.oid = c.confrelid
    join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1]
   where c.contype = 'f' and array_length(c.conkey, 1) = 1 and c.conparentid = 0
     and cl.relnamespace = 'public'::regnamespace and pcl.relnamespace = 'public'::regnamespace and pcl.relname <> 'businesses' and a.attname <> 'business_id'
     and exists (select 1 from pg_attribute x where x.attrelid = c.conrelid and x.attname = 'business_id' and not x.attisdropped)
     and exists (select 1 from pg_attribute x where x.attrelid = c.confrelid and x.attname = 'business_id' and not x.attisdropped)
     -- one exception, by name: a Help chat keeps its business while its person's next sign-up application has none yet
     -- (zella_support_chat_bind), so a key would refuse the chat's own step. The trigger zz_support_chat_link
     -- (sql/zella_tenant_server_links.sql) refuses another person's or another business's application instead; without
     -- that trigger the link is reported like any other
     and not (cl.relname = 'support_chats' and a.attname = 'application_id'
              and exists (select 1 from pg_trigger g where g.tgrelid = c.conrelid and g.tgname = 'zz_support_chat_link' and g.tgenabled <> 'D'))
     and not exists (select 1 from pg_constraint k where k.conrelid = c.conrelid and k.confrelid = c.confrelid and k.contype = 'f'
                      and k.convalidated and array_length(k.conkey, 1) = 2 and c.conkey[1] = any(k.conkey)
                      and (select attnum from pg_attribute where attrelid = c.conrelid and attname = 'business_id') = any(k.conkey));
  if missing is not null then raise exception 'links without a same-business key: %', missing; end if;
end $$;
select 'PASS every link between two business-owned tables has a validated same-business key';
do $$ begin
  if has_table_privilege('authenticated', 'public.zella_same_business_links', 'select') or has_table_privilege('anon', 'public.zella_same_business_links', 'select') then
    raise exception 'the record table is readable by app users'; end if;
end $$;
select 'PASS the record table is server only';
rollback;
