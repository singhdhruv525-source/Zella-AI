#!/usr/bin/env python3
"""Builds the date and time zone fix migrations (docs/admin date and time zone review, 2 Dec 2026) and their rollbacks.

Each migration replaces whole functions, exactly as the version guard expects (DB-3), and adds small helpers. The
function bodies are read from an ISOLATED database that holds production's state plus the pending time zone migrations
(sql/zella_customer_timezone, zella_reminder_times, zella_usage_month, zella_admin_access_safety and zella_live_switches
(applied before contact window: messaging safety order), zella_contact_window, zella_business_clock) and
the earlier files of this list; each edit is an exact text replacement that must match once. The md5 of every function
before and after is measured by applying the new bodies to a throwaway copy (zdt_gen_tmp_<pid>_<random>, one per run,
dropped when the measuring ends, also on failure; a copy that could not be dropped is named on stderr), so the guard
and the rollback carry real values. Each predecessor's text and md5 are read in one query, so the rollback restores
exactly the definition its guard accepts. One run at a time per checkout (a lock file outside the repository, keyed
by its path): a second run waits, so a migration and its rollback always come from the same run. Each file is written
beside its target and renamed into place only after the migration, from this run's own file, has been applied to the
base. psql gets the isolated server through -h; PGHOSTADDR and PGSERVICE are removed from its environment so nothing
inherited can send it to another server. Isolated server only (QA-1). Test: python3 tests/datetime/gen_test.py (no
database).

  python3 sql/generators/datetime/gen.py <base database>     writes sql/<name>.sql and sql/rollback/<name>_rollback.sql
"""
import fcntl, hashlib, importlib.util, json, os, re, secrets, subprocess, sys, tempfile

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..', '..'))
HOST, PORT = '/var/lib/postgresql/zella-sec', '55433'


# libpq takes PGHOSTADDR (and a PGSERVICE entry's hostaddr) over -h: an inherited one would send the SQL elsewhere
UNSAFE_ENV = ('PGHOSTADDR', 'PGSERVICE', 'PGSERVICEFILE')


def child_env():
    return {k: v for k, v in os.environ.items() if k not in UNSAFE_ENV}


def psql(db, sql=None, file=None, check=True):
    cmd = ['psql', '-h', HOST, '-p', PORT, '-U', 'postgres', '-qtAX', '-v', 'ON_ERROR_STOP=1', '-d', db]
    cmd += ['-f', file] if file else ['-c', sql]
    r = subprocess.run(cmd, capture_output=True, text=True, env=child_env())
    if check and r.returncode != 0:
        raise SystemExit(f'psql failed on {db}: {r.stderr.strip()[:2000]}')
    return r.stdout if check else r


def fdef(db, sig):
    """(md5, text) of one function, read in one query, so the two always describe the same definition"""
    out = psql(db, f"select md5(d) || '|' || d from (select pg_get_functiondef(to_regprocedure('{sig}')) d) x")
    h, _, text = out.partition('|')
    if not re.fullmatch(r'[0-9a-f]{32}', h) or not text.strip():
        raise SystemExit(f'{sig} is missing in {db}')
    return h, text.rstrip('\n')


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
    """drops this run's copy; a failure is named on stderr and never hides the error that ended the run"""
    try:   # psql may not even start: the drop is still tried and the failure still named
        psql('postgres', f"select pg_terminate_backend(pid) from pg_stat_activity where datname = '{name}' and pid <> pg_backend_pid()", check=False)
    except Exception:
        pass
    try:
        r = psql('postgres', f'drop database if exists "{name}"', check=False)
        failed = r.returncode != 0
        why = (r.stderr or '').strip()[:500]
    except Exception as e:   # psql itself could not run
        failed, why = True, str(e)[:500]
    if failed:
        print(f'WARNING: the scratch database {name} could not be dropped ({why}); drop it by hand', file=sys.stderr)
    return not failed


def lock_checkout(blocking=True):
    """one generation run at a time per checkout; held until the process ends (returns the open lock file)"""
    key = hashlib.md5(REPO.encode()).hexdigest()[:16]
    f = open(os.path.join(tempfile.gettempdir(), f'zella-datetime-gen-{key}.lock'), 'w')
    try:
        fcntl.flock(f, fcntl.LOCK_EX | (0 if blocking else fcntl.LOCK_NB))
    except BlockingIOError:
        f.close()
        raise SystemExit(f'another datetime generation run is using {REPO}; wait for it to finish')
    return f


def sync_file(path):
    fd = os.open(path, os.O_RDONLY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def sync_dir(path):
    sync_file(path)   # a directory's entries (a rename) are made durable by syncing the directory itself


def write_intent(journal, base, pairs):
    """the durable intent, written before the base is touched: the base and every rename, in a file of its own name
    synced and then renamed onto the journal's name, so the journal is whole or not there (never half written)"""
    tmp = f'{journal}.{os.getpid()}.{secrets.token_hex(4)}.tmp'
    try:
        with open(tmp, 'w') as f:
            json.dump({'base': base, 'pairs': pairs}, f)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, journal)
        sync_dir(os.path.dirname(journal))
    except BaseException:
        if os.path.exists(tmp):
            os.remove(tmp)
        raise


def finish(journal, applied=False):
    """this run's migration into the recorded base (again: its guard makes that a no-op once it is applied), then
    every rename, then the journal goes. A migration file already in place was applied before it was renamed."""
    with open(journal) as f:
        intent = json.load(f)
    (mig_tmp, _), *_ = intent['pairs']
    if os.path.exists(mig_tmp) and not applied:
        try:
            psql(intent['base'], file=mig_tmp)
        except SystemExit as e:
            # the base refuses it (one transaction, so it never had it): nothing was published, so the pending files
            # and the intent go and the checked-in pair stays as it was
            for tmp, _ in intent['pairs']:
                if os.path.exists(tmp):
                    os.remove(tmp)
            os.remove(journal)
            print(f'{journal}: the base refused the pending migration ({str(e)[:200]}); the files were left as they were', file=sys.stderr)
            return False
    for tmp, path in intent['pairs']:
        if os.path.exists(tmp):
            os.replace(tmp, path)
        elif not os.path.exists(path):
            raise SystemExit(f'{journal}: neither {tmp} nor {path} exists; regenerate this file')
    for d in sorted({os.path.dirname(path) for _, path in intent['pairs']}):
        sync_dir(d)   # the renames are durable before the journal that would redo them goes
    os.remove(journal)
    return True


def recover():
    """reconciles what an earlier run left: a whole intent is finished against its base (finish); a stray pending
    file with no intent (the run stopped before its intent was in place, so the base was never touched) is removed"""
    done = []
    sql_dir, rb_dir = os.path.join(REPO, 'sql'), os.path.join(REPO, 'sql', 'rollback')
    journals = sorted(f for f in os.listdir(rb_dir) if f.endswith('.publishing')) if os.path.isdir(rb_dir) else []
    for f in journals:
        finish(os.path.join(rb_dir, f))
        done.append(f)
    for d in (sql_dir, rb_dir):
        for f in os.listdir(d) if os.path.isdir(d) else []:
            if re.search(r'\.\d+\.[0-9a-f]{8}\.tmp$', f):
                os.remove(os.path.join(d, f))
    if done:
        print(f'finished an interrupted publication: {", ".join(done)}', file=sys.stderr)
    return done


def write_pending(path, text):
    """writes text beside path under this run's own name; os.replace puts it in place later"""
    tmp = f'{path}.{os.getpid()}.{secrets.token_hex(4)}.tmp'
    with open(tmp, 'w') as f:
        f.write(text)
        f.flush()
        os.fsync(f.fileno())
    sync_file(tmp)
    sync_dir(os.path.dirname(tmp))   # durable before an intent naming it is
    return tmp


def edit(text, edits, sig):
    if callable(edits):
        return edits(text)
    for old, new in edits:
        n = text.count(old)
        if n != 1:
            raise SystemExit(f'{sig}: expected one match of {old[:80]!r}, found {n}')
        text = text.replace(old, new)
    return text


def lock_block(kind, spec):
    """read committed, then the zella_schema_change lock, right after begin (docs/admin/DEPLOY_ORDER.md, "One schema
    change at a time"; sql/rollback/validate.py --lock), then, for a file that locks a table the voice and call path
    uses (spec.LOCK_TIMEOUT_TABLES), at most 2 seconds of waiting for any lock (AI-12, REL-1)"""
    what = 'file' if kind == 'apply' else 'rollback'
    out = ['-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")',
           'do $$ begin',
           "  if current_setting('transaction_isolation') <> 'read committed' then",
           f"    raise exception 'ISOLATION_REQUIRED: run this {what} at read committed, not %', current_setting('transaction_isolation');",
           '  end if;',
           'end $$;',
           "select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));"]
    names = getattr(spec, 'LOCK_TIMEOUT_TABLES', [])
    if names:
        t = names[0] if len(names) == 1 else ', '.join(names[:-1]) + ' and ' + names[-1]
        verb, it = ('carries', 'it') if len(names) == 1 else ('carry', 'them')
        out += [f'-- {t} {verb} the voice and call path: wait at most 2 seconds for a lock on {it}, then stop, changing',
                '-- nothing (AI-12, REL-1); run it again at a quiet moment',
                "set local lock_timeout = '2s';"]
    return '\n'.join(out)


def body(d):
    return d if d.endswith(';') else d + ';'


def build(spec, base):
    name = spec.NAME
    # this run's own throwaway copy (two runs on the same server never measure each other's), dropped however it ends
    tmp = f'{SCRATCH}_{os.getpid()}_{secrets.token_hex(4)}'
    read = {s: fdef(base, s) for s, _ in spec.REPLACED}
    befores = {s: read[s][1] for s in read}
    before_md5 = {s: read[s][0] for s in read}   # the md5 of exactly the text the rollback restores
    afters = {s: edit(befores[s], e, s) for s, e in spec.REPLACED}
    # measure: apply to the throwaway copy without the guard
    try:
        recreate(base, tmp)
        psql(tmp, 'begin; ' + spec.ADDED + '\n' + '\n'.join(body(afters[s]) for s, _ in spec.REPLACED) + '\n' + spec.AFTER + '\ncommit;')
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
declare s text; v text; n_after int := 0; n_before int := 0; n_added int := 0;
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
    v := md5(pg_get_functiondef(to_regprocedure(s)));
    if v = replaced -> s ->> 0 then n_before := n_before + 1;
    elsif v = replaced -> s ->> 1 then n_after := n_after + 1;
    else raise exception 'VERSION_MISMATCH: % is not the version this file was written against', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(added) loop
    if to_regprocedure(s) is not null then
      if md5(pg_get_functiondef(to_regprocedure(s))) <> added ->> s then raise exception 'VERSION_MISMATCH: a different % already exists', s; end if;
      n_added := n_added + 1;
    end if;
  end loop;
  -- only a whole state: not applied (every function the earlier one, no helper of this file there), or applied
  -- (every function this file's, every helper there). A helper that exists before this file is never adopted, so
  -- its rollback can't drop something it didn't make
  if n_after > 0 and n_before > 0 then
    raise exception 'VERSION_MISMATCH: some functions are this file''s and some are the earlier versions';
  end if;
  if {len(spec.REPLACED)} > 0 and n_before = {len(spec.REPLACED)} and n_added > 0 then
    raise exception 'VERSION_MISMATCH: a helper of this file already exists while its functions are the earlier versions';
  end if;
  if {len(spec.REPLACED)} > 0 and n_after = {len(spec.REPLACED)} and n_added < {len(spec.ADDED_SIGS)} then
    raise exception 'VERSION_MISMATCH: this file is applied but a helper of it is missing';
  end if;
end $$;
"""
    parts = [spec.HEADER.strip('\n'), 'begin;', lock_block('apply', spec), '', guard, spec.ADDED.strip('\n'), '']
    for s, _ in spec.REPLACED:
        parts += [f'-- ---- replaced: public.{s.split("public.", 1)[-1]}', body(afters[s]), '']
    parts += [spec.AFTER.strip('\n'), '', 'commit;', '']
    mig_path = os.path.join(REPO, 'sql', name + '.sql')
    mig_tmp = write_pending(mig_path, '\n'.join(parts))

    rb_replaced = ',\n'.join(f'    "{s}": "{after_md5[s]}"' for s, _ in spec.REPLACED)
    rb_before = ', '.join(f"('{s}', '{before_md5[s]}')" for s, _ in spec.REPLACED)
    rguard = f"""do $$
declare s text; v text; n_after int := 0; n_before int := 0; n_added int := 0;
  replaced constant jsonb := '{{
{rb_replaced}
}}';
  added constant jsonb := '{{
{added_json}
}}';
begin
  for s in select jsonb_object_keys(replaced) loop
    if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing', s; end if;
    v := md5(pg_get_functiondef(to_regprocedure(s)));
    if v = replaced ->> s then n_after := n_after + 1;
    elsif v = (select r.before from (values {rb_before}) r(sig, before) where r.sig = s) then n_before := n_before + 1;
    else raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(added) loop
    if to_regprocedure(s) is not null then
      if md5(pg_get_functiondef(to_regprocedure(s))) <> added ->> s then raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s; end if;
      n_added := n_added + 1;
    end if;
  end loop;
  -- only a whole state is accepted: this migration applied (every function its own, every helper there), or already
  -- rolled back (every function the earlier one, no helper left); anything in between is refused before any change
  if n_after > 0 and n_before > 0 then
    raise exception 'ROLLBACK_DRIFT: some functions are this migration''s and some are the earlier versions';
  end if;
  if n_before = {len(spec.REPLACED)} and n_added > 0 and {len(spec.REPLACED)} > 0 then
    raise exception 'ROLLBACK_DRIFT: a helper of this migration is installed but its functions are the earlier versions';
  end if;
  if n_after = {len(spec.REPLACED)} and n_added < {len(spec.ADDED_SIGS)} and {len(spec.REPLACED)} > 0 then
    raise exception 'ROLLBACK_DRIFT: this migration is applied but a helper of it is missing';
  end if;
end $$;
""" if spec.REPLACED or spec.ADDED_SIGS else ''
    rparts = [spec.ROLLBACK_HEADER.strip('\n'), 'begin;', lock_block('rollback', spec), '', spec.ROLLBACK_FIRST.strip('\n'), rguard]
    for s, _ in spec.REPLACED:
        rparts += [f'-- ---- restored: public.{s.split("public.", 1)[-1]}', body(befores[s]), '']
    rparts += [spec.ROLLBACK.strip('\n'), '', 'commit;', '']
    rb_path = os.path.join(REPO, 'sql', 'rollback', name + '_rollback.sql')
    rb_tmp = write_pending(rb_path, '\n'.join(rparts))
    journal = rb_path + '.publishing'
    try:
        write_intent(journal, base, [(mig_tmp, mig_path), (rb_tmp, rb_path)])   # before the base is touched
    except BaseException:
        for t in (mig_tmp, rb_tmp):
            if os.path.exists(t):
                os.remove(t)
        raise
    # advance the base: this run's own migration, with its guard. If psql fails, the intent and the pending files
    # stay: the commit may have happened before a client error, so the next run reconciles them against the base
    # (recover: applied again, a no-op if it is there; dropped if the base refuses it)
    psql(base, file=mig_tmp)
    # a run stopped from here on leaves the intent: the next run finishes it (recover)
    finish(journal, applied=True)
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
    held = lock_checkout()   # one run at a time in this checkout, until this process ends
    recover()                # an earlier run that stopped between putting a migration and its rollback in place
    for f in sorted(os.listdir(here)):
        if re.match(r'^\d\d_.*\.py$', f):
            m = load(os.path.join(here, f))
            if not only or m.NAME in only:
                build(m, base)
            else:
                psql(base, file=os.path.join(REPO, 'sql', m.NAME + '.sql'))
