#!/usr/bin/env python3
"""Builds the date and time zone fix migrations (docs/admin date and time zone review, 2 Dec 2026) and their rollbacks.

Each migration replaces whole functions, exactly as the version guard expects (DB-3), and adds small helpers. The
function bodies are read from an ISOLATED database that holds production's state plus the pending time zone migrations
(sql/zella_customer_timezone, zella_reminder_times, zella_usage_month, zella_contact_window, zella_business_clock) and
the earlier files of this list; each edit is an exact text replacement that must match once. The md5 of every function
before and after is measured by applying the new bodies to a throwaway copy (zdt_gen_tmp_<pid>_<random>, one per run,
dropped when the measuring ends, also on failure), so the guard and the rollback carry real values. Isolated server
only (QA-1). Test: python3 tests/datetime/gen_test.py (no database).

  python3 sql/generators/datetime/gen.py <base database>     writes sql/<name>.sql and sql/rollback/<name>_rollback.sql
"""
import importlib.util, os, re, secrets, subprocess, sys

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..', '..'))
HOST, PORT = '/var/lib/postgresql/zella-sec', '55433'


def psql(db, sql=None, file=None, check=True):
    cmd = ['psql', '-h', HOST, '-p', PORT, '-U', 'postgres', '-qtAX', '-v', 'ON_ERROR_STOP=1', '-d', db]
    cmd += ['-f', file] if file else ['-c', sql]
    r = subprocess.run(cmd, capture_output=True, text=True)
    if check and r.returncode != 0:
        raise SystemExit(f'psql failed on {db}: {r.stderr.strip()[:2000]}')
    return r.stdout


def fdef(db, sig):
    out = psql(db, f"select pg_get_functiondef(to_regprocedure('{sig}'))")
    if not out.strip():
        raise SystemExit(f'{sig} is missing in {db}')
    return out.rstrip('\n')


def md5(db, sig):
    return psql(db, f"select md5(pg_get_functiondef(to_regprocedure('{sig}')))").strip()


SCRATCH = 'zdt_gen_tmp'


def recreate(src, dst):
    if src == dst:
        raise SystemExit(f'{src} is both the base and the scratch copy; pick another base database')
    psql('postgres', f"select pg_terminate_backend(pid) from pg_stat_activity where datname in ('{src}', '{dst}') and pid <> pg_backend_pid()")
    psql('postgres', f'drop database if exists "{dst}"')
    psql('postgres', f'create database "{dst}" template "{src}"')


def drop_scratch(name):
    psql('postgres', f"select pg_terminate_backend(pid) from pg_stat_activity where datname = '{name}' and pid <> pg_backend_pid()", check=False)
    psql('postgres', f'drop database if exists "{name}"', check=False)


def edit(text, edits, sig):
    if callable(edits):
        return edits(text)
    for old, new in edits:
        n = text.count(old)
        if n != 1:
            raise SystemExit(f'{sig}: expected one match of {old[:80]!r}, found {n}')
        text = text.replace(old, new)
    return text


def body(d):
    return d if d.endswith(';') else d + ';'


def build(spec, base):
    name = spec.NAME
    # this run's own throwaway copy (two runs on the same server never measure each other's), dropped however it ends
    tmp = f'{SCRATCH}_{os.getpid()}_{secrets.token_hex(4)}'
    befores = {s: fdef(base, s) for s, _ in spec.REPLACED}
    afters = {s: edit(befores[s], e, s) for s, e in spec.REPLACED}
    # measure: apply to the throwaway copy without the guard
    try:
        recreate(base, tmp)
        psql(tmp, 'begin; ' + spec.ADDED + '\n' + '\n'.join(body(afters[s]) for s, _ in spec.REPLACED) + '\n' + spec.AFTER + '\ncommit;')
        before_md5 = {s: md5(base, s) for s, _ in spec.REPLACED}
        after_md5 = {s: md5(tmp, s) for s, _ in spec.REPLACED}
        added_md5 = {s: md5(tmp, s) for s in spec.ADDED_SIGS}
    finally:
        drop_scratch(tmp)
    for s in before_md5:
        if before_md5[s] == after_md5[s]:
            raise SystemExit(f'{s}: the edit changed nothing')
    replaced_json = ',\n'.join(f'    "{s}": [\n        "{before_md5[s]}",\n        "{after_md5[s]}"\n    ]' for s, _ in spec.REPLACED)
    added_json = ',\n'.join(f'    "{s}": "{added_md5[s]}"' for s in spec.ADDED_SIGS)
    needs = '\n'.join(f"  if to_regprocedure('{s}') is null then\n    raise exception 'VERSION_MISMATCH: apply {f} first';\n  end if;"
                      for s, f in spec.NEEDS)
    guard = f"""do $$
declare s text;
  replaced constant jsonb := '{{
{replaced_json}
}}';
  added constant jsonb := '{{
{added_json}
}}';
begin
{needs}
  for s in select jsonb_object_keys(replaced) loop
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    if not (md5(pg_get_functiondef(to_regprocedure(s))) in (replaced -> s ->> 0, replaced -> s ->> 1)) then
      raise exception 'VERSION_MISMATCH: % is not the version this file was written against', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(added) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> added ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists', s;
    end if;
  end loop;
end $$;
"""
    parts = [spec.HEADER.strip('\n'), 'begin;', '', guard, spec.ADDED.strip('\n'), '']
    for s, _ in spec.REPLACED:
        parts += [f'-- ---- replaced: public.{s.split("public.", 1)[-1]}', body(afters[s]), '']
    parts += [spec.AFTER.strip('\n'), '', 'commit;', '']
    open(os.path.join(REPO, 'sql', name + '.sql'), 'w').write('\n'.join(parts))

    rb_replaced = ',\n'.join(f'    "{s}": "{after_md5[s]}"' for s, _ in spec.REPLACED)
    rb_before = ', '.join(f"('{s}', '{before_md5[s]}')" for s, _ in spec.REPLACED)
    rguard = f"""do $$
declare s text;
  replaced constant jsonb := '{{
{rb_replaced}
}}';
  added constant jsonb := '{{
{added_json}
}}';
begin
  for s in select jsonb_object_keys(replaced) loop
    if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing', s; end if;
    if md5(pg_get_functiondef(to_regprocedure(s))) <> replaced ->> s and md5(pg_get_functiondef(to_regprocedure(s))) <> (select r.before from (values {rb_before}) r(sig, before) where r.sig = s) then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(added) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> added ->> s then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s;
    end if;
  end loop;
end $$;
""" if spec.REPLACED or spec.ADDED_SIGS else ''
    rparts = [spec.ROLLBACK_HEADER.strip('\n'), 'begin;', '', spec.ROLLBACK_FIRST.strip('\n'), rguard]
    for s, _ in spec.REPLACED:
        rparts += [f'-- ---- restored: public.{s.split("public.", 1)[-1]}', body(befores[s]), '']
    rparts += [spec.ROLLBACK.strip('\n'), '', 'commit;', '']
    open(os.path.join(REPO, 'sql', 'rollback', name + '_rollback.sql'), 'w').write('\n'.join(rparts))
    # advance the base: the real file, with its guard
    psql(base, file=os.path.join(REPO, 'sql', name + '.sql'))
    print(f'{name}: {len(spec.REPLACED)} replaced, {len(spec.ADDED_SIGS)} added')


def load(path):
    s = importlib.util.spec_from_file_location(os.path.basename(path)[:-3], path)
    m = importlib.util.module_from_spec(s)
    s.loader.exec_module(m)
    for k, v in dict(ADDED='', ADDED_SIGS=[], AFTER='', NEEDS=[], ROLLBACK='', ROLLBACK_FIRST='').items():
        if not hasattr(m, k):
            setattr(m, k, v)
    return m


if __name__ == '__main__':
    base = sys.argv[1]
    if not re.match(r'^z[a-z0-9_]{1,40}$', base) or base.startswith('zella_ui'):
        raise SystemExit('a test database name (z..., lower case) only')
    if base.startswith(SCRATCH):
        raise SystemExit(f'{SCRATCH}_... names are the scratch copies; pick another base database')
    here = os.path.dirname(os.path.abspath(__file__))
    only = sys.argv[2:]
    for f in sorted(os.listdir(here)):
        if re.match(r'^\d\d_.*\.py$', f):
            m = load(os.path.join(here, f))
            if not only or m.NAME in only:
                build(m, base)
            else:
                psql(base, file=os.path.join(REPO, 'sql', m.NAME + '.sql'))
