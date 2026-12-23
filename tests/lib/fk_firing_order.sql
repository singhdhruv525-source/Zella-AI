-- Read only (catalogs): foreign keys whose delete check would fire before the rule that makes it pass.
-- Many tables have two keys to the same parent: the first clears or removes the row when the parent goes (set null, cascade), the
-- second ("..._same_biz") only checks. Postgres fires both by trigger name, and that name ends in the key's OID AS TEXT: 100001
-- sorts before 99999. Where the check comes first, deleting the parent (a customer, a call) fails with a foreign key error. The
-- OIDs are given when a database is made, restored or upgraded, so the same schema can work in one copy and fail in another
-- (found 23 Dec 2026 on a new PostgreSQL 17 server). Expect wrong_order = 0.
with fk as (select c.oid, c.conname, c.conrelid, c.confrelid, c.confdeltype, c.conkey, t.tgname
  from pg_constraint c join pg_trigger t on t.tgconstraint = c.oid and t.tgrelid = c.confrelid
  join pg_proc p on p.oid = t.tgfoid and p.proname ~ '_del$' where c.contype = 'f' and c.connamespace = 'public'::regnamespace)
select count(*) as pairs, count(*) filter (where chk.tgname collate "C" < act.tgname collate "C") as wrong_order,
  string_agg(chk.conname, ', ' order by chk.conname) filter (where chk.tgname collate "C" < act.tgname collate "C") as names, min(chk.oid), max(chk.oid)
from fk chk join fk act on act.conrelid = chk.conrelid and act.confrelid = chk.confrelid and act.oid <> chk.oid and act.conkey && chk.conkey
where chk.confdeltype = 'a' and act.confdeltype in ('c', 'n', 'd');
