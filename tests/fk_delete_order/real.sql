-- The same with the app's own rows, triggers and functions: an assistant's version, a customer with a conversation, a knowledge answer with
-- history, and a cancelled business through the existing purge. Undone at the end. One line per step: "ok", or the error and its key.
begin;
do $$ begin perform set_config('request.jwt.claims', '{"role":"service_role"}', true); end $$;
create temp table zz_out (n serial, line text) on commit drop;
create function pg_temp.step(p_name text, p_sql text, p_check text) returns void language plpgsql as $$
declare v_con text; v_ok boolean;
begin
  begin execute p_sql; execute 'select ' || p_check into v_ok;
    insert into zz_out (line) values (p_name || ': ' || case when v_ok then 'ok' else 'WRONG RESULT' end);
  exception when others then get stacked diagnostics v_con = constraint_name; insert into zz_out (line) values (p_name || ': ' || sqlstate || ' ' || coalesce(nullif(v_con, ''), sqlerrm)); end;
end $$;
insert into auth.users (id, email, email_confirmed_at) values ('fd000000-0000-0000-0000-000000000001', 'admin@fkorder.test', now());
insert into auth.identities (user_id, provider, email, identity_data) values ('fd000000-0000-0000-0000-000000000001', 'email', 'admin@fkorder.test', '{"email": "admin@fkorder.test", "email_verified": true}');
insert into public.platform_admins (user_id, role) values ('fd000000-0000-0000-0000-000000000001', 'zella_owner');
insert into public.businesses (id, name, is_active) values ('fd000000-0000-0000-0000-0000000000c1', 'Order Test Salon', false);
update public.businesses set cancelled_at = now() - interval '120 days' where id = 'fd000000-0000-0000-0000-0000000000c1';
insert into public.customers (id, business_id, first_name, phone) select ('fd000000-0000-0000-0000-00000000010' || i)::uuid, 'fd000000-0000-0000-0000-0000000000c1', 'Test', '+1555555019' || i from generate_series(1, 2) i;
insert into public.conversations (id, business_id, customer_id, channel) select ('fd000000-0000-0000-0000-00000000020' || i)::uuid, 'fd000000-0000-0000-0000-0000000000c1', ('fd000000-0000-0000-0000-00000000010' || i)::uuid, 'sms' from generate_series(1, 2) i;
insert into public.conversation_notes (business_id, conversation_id, body) select business_id, id, 'Test note' from public.conversations where business_id = 'fd000000-0000-0000-0000-0000000000c1';
insert into public.calls (id, business_id, customer_id, conversation_id, direction, status) values ('fd000000-0000-0000-0000-000000000301', 'fd000000-0000-0000-0000-0000000000c1', 'fd000000-0000-0000-0000-000000000102', 'fd000000-0000-0000-0000-000000000202', 'inbound', 'completed');
insert into public.knowledge_items (id, business_id, kind, title, answer, status) select ('fd000000-0000-0000-0000-00000000040' || i)::uuid, 'fd000000-0000-0000-0000-0000000000c1', 'faq', 'Test ' || i, 'First', 'ready' from generate_series(1, 2) i;
update public.knowledge_items set answer = 'Second' where business_id = 'fd000000-0000-0000-0000-0000000000c1';
insert into public.ai_agents (id, business_id, name, agent_type) values ('fd000000-0000-0000-0000-000000000501', 'fd000000-0000-0000-0000-0000000000c1', 'Test', 'receptionist');
insert into public.agent_config_versions (id, business_id, agent_id, version, config) select ('fd000000-0000-0000-0000-00000000060' || i)::uuid, a.business_id, a.id, 100 + i, '{}' from generate_series(1, 3) i, public.ai_agents a where a.id = 'fd000000-0000-0000-0000-000000000501';
delete from public.business_assistants where business_id = 'fd000000-0000-0000-0000-0000000000c1';
insert into public.business_assistants (business_id, desired_version_id, synced_version_id) values ('fd000000-0000-0000-0000-0000000000c1', 'fd000000-0000-0000-0000-000000000601', 'fd000000-0000-0000-0000-000000000602');
select 'rows ready: ' || (select count(*) from public.knowledge_versions where business_id = 'fd000000-0000-0000-0000-0000000000c1') || ' answer versions' as "x" \gset
insert into zz_out (line) values (:'x');
select pg_temp.step('delete the assistant version it should have', $s$delete from public.agent_config_versions where id = 'fd000000-0000-0000-0000-000000000601'$s$,
  $s$(select desired_version_id is null and synced_version_id is not null from public.business_assistants where business_id = 'fd000000-0000-0000-0000-0000000000c1')$s$) \g /dev/null
select pg_temp.step('delete the assistant version it has', $s$delete from public.agent_config_versions where id = 'fd000000-0000-0000-0000-000000000602'$s$,
  $s$(select synced_version_id is null from public.business_assistants where business_id = 'fd000000-0000-0000-0000-0000000000c1')$s$) \g /dev/null
select pg_temp.step('delete a customer with a conversation', $s$delete from public.customers where id = 'fd000000-0000-0000-0000-000000000101'$s$,
  $s$(select customer_id is null and business_id = 'fd000000-0000-0000-0000-0000000000c1' from public.conversations where id = 'fd000000-0000-0000-0000-000000000201')$s$) \g /dev/null
select pg_temp.step('delete a knowledge answer with history', $s$delete from public.knowledge_items where id = 'fd000000-0000-0000-0000-000000000401'$s$,
  $s$not exists (select 1 from public.knowledge_versions where item_id = 'fd000000-0000-0000-0000-000000000401')$s$) \g /dev/null
update public.business_assistants set desired_version_id = 'fd000000-0000-0000-0000-000000000603', synced_version_id = 'fd000000-0000-0000-0000-000000000603' where business_id = 'fd000000-0000-0000-0000-0000000000c1';
set local zella.retention_switch = 'on';
update public.platform_settings set value = 'true' where key = 'retention_purge_enabled';
select public.zella_retention_policy_set('fd000000-0000-0000-0000-000000000001', 'cancelled_business', 30, 'approved', 'Test approval') \g /dev/null
select public.zella_business_purge_request('fd000000-0000-0000-0000-000000000001', 'fd000000-0000-0000-0000-0000000000c1', now() - interval '20 days', 'Emailed the export link', 'Past its date') ->> 'id' as run \gset
update public.retention_purge_runs set status = 'approved', owner_approved_by = 'fd000000-0000-0000-0000-000000000001' where id = :'run';
select pg_temp.step('purge a cancelled business', format($s$select public.zella_business_purge_execute('fd000000-0000-0000-0000-000000000001', %L, 'Order Test Salon')$s$, :'run'),
  $s$not exists (select 1 from public.businesses where id = 'fd000000-0000-0000-0000-0000000000c1') and not exists (select 1 from public.conversations where business_id = 'fd000000-0000-0000-0000-0000000000c1')
     and exists (select 1 from public.audit_logs where action = 'business.purged' and entity_id::text = 'fd000000-0000-0000-0000-0000000000c1')$s$) \g /dev/null
select line from zz_out order by n;
rollback;
