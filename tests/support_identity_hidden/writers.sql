-- Every function that writes an audit entry, and whether someone at Zella Voice can be the one who made it (D-363). Reads the
-- catalog, so a function added tomorrow is judged too. Input: temp table sih_server(name), the functions Zella Voice's own server code
-- (web/supabase/functions/owner-provision-business and _shared) and its admin pages (admin_pages.mjs) name. Output: temp tables
--   sih_ours(fn, word)    every quoted word in a function that may act for Zella Voice, whether or not it writes the entry itself: an admin function, one that checks a platform
--                         right, one only the server calls, a trigger, one named by our server code or admin pages, and all they call
--   sih_member(fn, word)  the same for the writing functions only a signed-in member of the business can reach
create temp table sih_f as select p.oid, p.proname::text fn, p.prosrc s, p.prorettype = 'trigger'::regtype trg, has_function_privilege('authenticated', p.oid, 'execute') signed_in
  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.proname <> 'zella_audit_by_zella';   -- the rule holds the list itself
create temp table sih_calls as select distinct f.fn caller, m[1] callee from sih_f f, regexp_matches(f.s, '\m([a-z][a-z0-9_]+)\s*\(', 'g') m where m[1] <> f.fn and m[1] in (select fn from sih_f);
-- a small helper writes the row for its caller: the caller names the action
create temp table sih_helpers as select distinct fn from sih_f where s ~* 'insert into (public\.)?audit_logs' and fn ~ '(_audit|_log)$';
create temp table sih_w as select distinct f.* from sih_f f left join sih_calls c on c.caller = f.fn and c.callee in (select fn from sih_helpers)
 where f.s ~* 'insert into (public\.)?audit_logs' or c.caller is not null;
-- every function that reads who is Zella Voice staff, itself or through any function it calls. Not a right to act, so not followed:
-- zella_mfa_satisfied (asks our people for a second step, everywhere) and zella_platform_alert (tells them something)
create temp table sih_right as with recursive r(fn) as (
    select fn from sih_f where s ~ '\m(platform_admins|platform_role_permissions)\M' and fn not in ('zella_mfa_satisfied', 'zella_platform_alert')
    union select c.caller from r join sih_calls c on c.callee = r.fn and c.caller not in ('zella_mfa_satisfied', 'zella_platform_alert')) select distinct fn from r;
create temp table sih_bad as with recursive r(fn) as (
    select fn from sih_f where fn ~ '^zella_(admin|platform)_' or trg or (not signed_in and fn in (select fn from sih_w) and fn not in (select fn from sih_helpers))
      or fn in (select fn from sih_right)
      or fn in (select name from sih_server)
    union select c.callee from r join sih_calls c on c.caller = r.fn) select distinct fn from r;
-- A word an entry's action is only compared with, after where, and or or (where a.action = 'customer.added'), or
-- between when and then of a case, is read, not written: nothing can be assigned there. The same word anywhere else in the function still counts, and so does
-- every word of a function that copies an entry's action into a new one (insert into audit_logs ... select a.action). pending_words.mjs leaves out the same.
create temp table sih_words as select distinct w.fn, m[1] word from sih_f w, regexp_matches(case when w.s ~* 'insert\s+into\s+(public\.)?audit_logs[^;]*\mselect\M[^;]*\m[a-z_]+\.action\s*(,|\mfrom\M)' then w.s else regexp_replace(w.s, '\m(where|and|or)\s+[a-z_]+\.action\s*(=|<>)\s*''[^'']*''|\mwhen\s+''[^'']*''\s+then\M', ' ', 'gi') end, '''([a-z][a-z_]*(?:[._][a-z_]*)+)''', 'g') m;
create temp table sih_ours as select * from sih_words where fn in (select fn from sih_bad);
create temp table sih_member as select * from sih_words where fn in (select fn from sih_w) and fn not in (select fn from sih_bad) and fn not in (select fn from sih_helpers);
