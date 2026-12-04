"""Exercise rollback data boundaries with isolated synthetic tables, never production."""
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[2]
P = ['psql','-X','-h','/var/lib/postgresql/zella-sec','-p','55433','-U','postgres','-v','ON_ERROR_STOP=1']
subprocess.run(['bash','-c','source "$1"; zella_require_isolated /var/lib/postgresql/zella-sec 55433 zrbdata','_',str(ROOT/'tests/lib/isolated_guard.sh')],check=True)
subprocess.run(P+['-d','postgres','-c','drop database if exists zrbdata','-c','create database zrbdata'],check=True,capture_output=True)
def run(sql):
    r=subprocess.run(P+['-d','zrbdata'],input=sql,text=True,capture_output=True)
    if r.returncode: raise AssertionError(r.stderr)
part=(ROOT/'sql/rollback/industry_data_part.sql').read_text()
retire=part[part.index('create or replace function pg_temp.zella_rb_retire_table'):part.index('-- 2. the 15 starter')]
secrets_ddl='''create table crm_record_secrets(
  record_id int references crm_records, business_id int references businesses,
  field_key text, value text, updated_by uuid, updated_at timestamptz default now()
);
grant select on crm_record_secrets to service_role;
'''
archive='''select pg_temp.zella_rb_retire_table('crm_record_secrets');'''
run('''begin;
create table crm_records(id int primary key, business_id int, data jsonb);
create table businesses(id int primary key);
insert into businesses values (1);
insert into crm_records values (1,1,'{"existing":42}'),(2,1,'[]');
grant select on crm_records to authenticated;
'''+retire+secrets_ddl+'''
insert into crm_record_secrets(record_id,business_id,field_key,value)
values (1,1,'new','secret'),(1,1,'existing','different'),(2,1,'array','secret');
'''+archive+'''
set local role authenticated;
do $$ begin
 assert (select data='{"existing":42}'::jsonb from crm_records where id=1);
 assert (select data='[]'::jsonb from crm_records where id=2);
 begin
   perform value from zella_industry_rollback.crm_record_secrets;
   raise exception 'authenticated can read the archive';
 exception when insufficient_privilege then null;
 end;
end $$;
reset role;
'''+secrets_ddl+'''
insert into crm_record_secrets(record_id,business_id,field_key,value) values (1,1,'new','later secret');
'''+archive+'''
do $$ begin
 assert to_regclass('public.crm_record_secrets') is null;
 assert (select array_agg(value order by value)=array['different','later secret','secret','secret']
           from zella_industry_rollback.crm_record_secrets);
 assert not has_schema_privilege('anon','zella_industry_rollback','usage');
 assert not has_schema_privilege('service_role','zella_industry_rollback','usage');
 assert not has_table_privilege('service_role','zella_industry_rollback.crm_record_secrets','select');
end $$;
savepoint test_cascade;
delete from crm_records where id=2;
do $$ begin
 assert not exists (select from zella_industry_rollback.crm_record_secrets where record_id=2);
end $$;
rollback to savepoint test_cascade;
commit;''')
# Restore deleted presets and types with newly introduced NOT NULL defaults.
tables=(ROOT/'sql/baseline/01_tables.sql').read_text()
def ddl(name):
    start=tables.index('create table public.'+name+' (')
    return tables[start:tables.index('\n);',start)+4]
run(ddl('industry_crm_presets')+ddl('crm_record_types')+'''
alter table industry_crm_presets add primary key(key);
insert into industry_crm_presets(key,match,config) values ('deleted','{}','{}'),('existing','{}','{}');
create table backup_20261104_presets as table industry_crm_presets;
delete from industry_crm_presets where key='deleted';
insert into crm_record_types(business_id,key,singular,plural,statuses) values ('00000000-0000-0000-0000-000000000001','deleted','Thing','Things','[]');
create table backup_20261104_types as table crm_record_types;
alter table crm_record_types add fields_seen text[] not null default '{}';
delete from crm_record_types;
alter table crm_records add type_key text;
alter table crm_records alter business_id type uuid using '00000000-0000-0000-0000-000000000001'::uuid;
'''+part[part.index('-- 3. presets'):part.index('-- 5. capability')]+'''
do $$ begin
 assert (select count(*)=2 from industry_crm_presets);
 assert (select count(*)=1 from crm_record_types);
 assert (select fields_seen='{}' from crm_record_types);
end $$;''')
# A replacement ID shares the backed-up business/key; records must keep resolving to it.
run('''
alter table crm_record_types add unique (business_id,key);
insert into backup_20261104_types select gen_random_uuid(), business_id, 'collision', singular, plural, icon, title_label, link_person, statuses, closed_statuses, fields, columns, notice, enabled, position, preset_key, created_at, updated_at from backup_20261104_types limit 1;
insert into crm_record_types(business_id,key,singular,plural,statuses) values ('00000000-0000-0000-0000-000000000001','collision','Replacement','Replacements','[]');
update crm_records set type_key='collision';
'''+part[part.index('-- 4. Restore'):part.index('-- 5. capability')]+'''
do $$ begin
 assert (select count(*)=2 from crm_record_types);
 assert (select count(*)=2 from crm_records r join crm_record_types t on t.business_id=r.business_id and t.key=r.type_key);
 assert (select t.id <> b.id and t.singular=b.singular from crm_record_types t join backup_20261104_types b using(business_id,key) where t.key='collision');
end $$;''')
run('''create table industry_automation_presets(industry_key text,name text,description text,trigger_type text,trigger_config jsonb);
alter table businesses add industry_key text;
update businesses set industry_key='legal' where id=1;
insert into businesses values (2,'dental');
create function zella_industry_key_for(int) returns text language sql as $$ select industry_key from businesses where id=$1 $$;
create table automations(id int,business_id int default 1,name text,description text default 'Starter',trigger_type text,trigger_config jsonb,created_by uuid,status text default 'active',actions jsonb default '[]',conditions jsonb default '{}');
create table industry_automation_runs(automation_id int);
insert into industry_automation_presets values ('legal','Deadline tomorrow','Starter','deadline','{"days":1}');
insert into automations(id,name,trigger_type,trigger_config,created_by) values
 (1,'Deadline tomorrow','deadline','{"days":1}',null),(2,'Deadline tomorrow','custom','{}',null),
 (3,'Deadline tomorrow','deadline','{"days":2}',null),(4,'Deadline tomorrow','deadline','{"days":1}',null),
 (5,'Deadline tomorrow','deadline','{"days":1}','00000000-0000-0000-0000-000000000005');
insert into industry_automation_runs values(4);
insert into automations select n,1,'Deadline tomorrow','Starter','deadline','{"days":1}',null,'active','[]','{}' from generate_series(6,10) n;
update automations set business_id=2 where id=6;
update automations set description='Owner edited' where id=7;
update automations set status='disabled' where id=8;
update automations set actions='[{"type":"email"}]' where id=9;
update automations set conditions='{"owner":true}' where id=10;
'''+part[part.index('with v(industry_key'):part.index('-- 3. presets')]+'''
do $$ begin assert (select array_agg(id order by id)=array[2,3,4,5,6,7,8,9,10] from automations); assert not exists(select from industry_automation_presets); end $$;''')
# Starter automations are removed while the deployed presets still decide the industry (CodeRabbit #49): an
# insurance business is only recognised by a preset the rollback then removes, so the old order (presets first) kept
# its starter rules. The control runs the old order and keeps the rule; the rollback's order removes it.
assert part.index('-- 2. the 15 starter') < part.index('-- 3. presets'), 'starter automations must go before the presets are restored'
automations_part=part[part.index('with v(industry_key'):part.index('-- 3. presets')]
presets_part=part[part.index('-- 3. presets'):part.index('-- 4. Restore')]
setup='''
truncate automations, industry_automation_presets, industry_automation_runs;
delete from industry_crm_presets; delete from backup_20261104_presets;
insert into industry_crm_presets(key,match,config) values ('insurance_v2','{insurance}','{}');
insert into businesses values (3,null);
create or replace function zella_industry_key_for(int) returns text language sql as $$
  select 'insurance' from industry_crm_presets where key = 'insurance_v2' and $1 = 3 $$;
insert into industry_automation_presets values ('insurance','Policy renewal coming up','Starter','renewal','{"days":30}');
insert into automations(id,business_id,name,trigger_type,trigger_config) values (20,3,'Policy renewal coming up','renewal','{"days":30}');
'''
run('begin;'+setup+presets_part+automations_part+'''
do $$ begin assert exists(select from automations where id=20), 'control: restoring presets first hides the insurance industry'; end $$;
rollback;''')
run('begin;'+setup+automations_part+presets_part+'''
do $$ begin assert not exists(select from automations where id=20); assert not exists(select from industry_crm_presets); end $$;
commit;''')
# Resource-only blocks are archived, others remain; repeat is a no-op.
sched=(ROOT/'sql/rollback/zella_scheduling_rollback.sql').read_text()
block=sched[sched.index('do $$'):sched.index('end $$;')+7]
run('''create table blocked_times(id int,resource_id int,staff_id int);
insert into blocked_times values(1,10,null),(2,10,20),(3,null,null);
'''+block+block+'''
do $$ begin
 assert (select array_agg(id order by id)=array[2,3] from blocked_times);
 assert (select array_agg(id)=array[1] from blocked_times_resources_rolled_back);
 assert not has_table_privilege('authenticated','blocked_times_resources_rolled_back','select');
end $$;''')
# Table rename loop survives rollback/redeploy/rollback and keeps both generations.
r=(ROOT/'sql/rollback/zella_report_schedules_rollback.sql').read_text();loop=r[r.index('do $$'):r.index('commit;')]
run('create table business_report_runs(id int); create index run_idx on business_report_runs(id); create table business_report_schedules(id int); insert into business_report_runs values(1);'+loop+loop+
    'create table business_report_runs(id int); create index run_idx on business_report_runs(id); create table business_report_schedules(id int); insert into business_report_runs values(2);'+loop+'''
do $$ begin
 assert (select id=2 from business_report_runs_rolled_back);
 assert (select count(*)=2 from pg_tables where tablename like 'business_report_runs_rb_%' or tablename='business_report_runs_rolled_back');
 assert not has_table_privilege('authenticated','business_report_runs_rolled_back','select');
end $$;''')
print('PASS private-value conflicts/tenant checks, backup reinsertion, automation matching, resource blocks, repeatable archives')
# Guarded reference rename is repeatable and preserves values.
r=(ROOT/'sql/rollback/zella_order_lookup_v2_rollback.sql').read_text();block=r[r.index('do $$'):r.index('end $$;')+7]
run("create table ai_tool_calls(lookup_ref text); insert into ai_tool_calls values('order-123');"+block+block+
    "alter table ai_tool_calls add lookup_ref text; update ai_tool_calls set lookup_ref='order-456';"+block+block+'''
do $$ declare archived text; original text; begin
 assert (select lookup_ref_rolled_back='order-456' from ai_tool_calls);
 select attname into strict archived from pg_attribute where attrelid='ai_tool_calls'::regclass and attname like 'lookup_ref_rb_%' and not attisdropped;
 execute format('select %I from ai_tool_calls', archived) into original;
 assert original='order-123';
end $$;''')
# Outlook archives must be private before accepting rows.
start=part.index('do $$ begin',part.index('-- 9. calendar'))
run('''create table calendar_connections(id int,provider text);
insert into calendar_connections values(1,'outlook'),(2,'google');
alter table blocked_times add connection_id int;
alter table blocked_times add end_time timestamptz;
'''+part[start:]+'''
do $$ begin
 assert (select id=2 from calendar_connections);
 assert (select id=1 from calendar_connections_outlook_rolled_back_20261104);
 assert (select relrowsecurity from pg_class where oid='calendar_connections_outlook_rolled_back_20261104'::regclass);
 assert not has_table_privilege('authenticated','calendar_connections_outlook_rolled_back_20261104','select');
 assert not has_table_privilege('anon','calendar_connections_outlook_rolled_back_20261104','select');
end $$;''')
print('PASS order references and private Outlook archive')

# Archive only non-null table data, including false/zero values, across repeated rollback.
r=(ROOT/'sql/rollback/zella_tables_rollback.sql').read_text()
start=r.rindex('do $$',0,r.index('create table if not exists public.table_data_rolled_back'))
archive=r[start:r.index('end $$;',start)+7]
run('''create table business_capabilities(business_id uuid, capability text);
create table appointments(business_id uuid, table_ids uuid[]);
create table waitlist_entries(business_id uuid, party_size int, preferences text[], contact_ok boolean);
create table table_states(business_id uuid);
insert into appointments values(null,null),(null,'{}');
insert into waitlist_entries values(null,null,null,null),(null,0,null,null),(null,null,'{}',null),(null,null,null,false);
insert into business_capabilities values(null,'tables'),(null,'other');
'''+archive+'''do $$ begin
 assert (select count(*)=1 from table_data_rolled_back where source_table='appointments');
 assert (select count(*)=3 from table_data_rolled_back where source_table='waitlist_entries');
 assert (select count(*)=1 from table_data_rolled_back where source_table='business_capabilities');
end $$;''')
print('PASS non-null table data archive filters')
