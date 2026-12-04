#!/usr/bin/env python3
"""Checks sql/generators/datetime/gen.py without a database (no psql is run; the calls are recorded):
each run measures in its own scratch copy, never a shared name, and drops only that copy, also when the run fails; a
copy that could not be dropped is named; a predecessor's text and md5 come from one read; the migration applied to
the base is this run's own file, and the migration and rollback go in place together; one run at a time per
checkout; psql never inherits PGHOSTADDR or PGSERVICE.
  python3 tests/datetime/gen_test.py
"""
import contextlib, importlib.util, io, os, subprocess, tempfile, types, unittest

HERE = os.path.dirname(os.path.abspath(__file__))
GEN = os.path.join(HERE, '..', '..', 'sql', 'generators', 'datetime', 'gen.py')
BEFORE_MD5 = 'c' * 32


def load():
    spec = importlib.util.spec_from_file_location('gen_under_test', GEN)
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


def fake_spec(name='zella_fake'):
    return types.SimpleNamespace(NAME=name, REPLACED=[('public.f(uuid)', [('old', 'new')])], ADDED='', ADDED_SIGS=[],
                                 AFTER='', NEEDS=[], HEADER='-- h', ROLLBACK_HEADER='-- r', ROLLBACK_FIRST='', ROLLBACK='')


class Harness(unittest.TestCase):
    def setUp(self):
        self.repo = tempfile.TemporaryDirectory()
        os.makedirs(os.path.join(self.repo.name, 'sql', 'rollback'))

    def tearDown(self):
        self.repo.cleanup()

    def path(self, *p):
        return os.path.join(self.repo.name, 'sql', *p)

    def read(self, *p):
        with open(self.path(*p)) as f:
            return f.read()

    def write(self, text, *p):
        with open(self.path(*p), 'w') as f:
            f.write(text)

    def run_build(self, fail_on=None, drop_fails=False, cannot_start=False):
        g = load()
        g.REPO = self.repo.name
        calls, applied = [], []
        def psql(db, sql=None, file=None, check=True):
            calls.append((db, sql or file))
            if file:
                with open(file) as f:
                    applied.append((db, file, f.read()))
            if cannot_start and db == 'postgres' and not check:
                raise FileNotFoundError('psql: not found (test)')
            if fail_on and fail_on(db, sql or file or ''):
                raise SystemExit('psql failed (test)')
            if sql and sql.startswith('drop database') and drop_fails:
                return types.SimpleNamespace(returncode=1, stdout='', stderr='database is being accessed by other users')
            if not check:
                return types.SimpleNamespace(returncode=0, stdout='', stderr='')
            if sql and "md5(d) || '|' || d" in sql:
                return f'{BEFORE_MD5}|select old\n'
            if sql and 'md5(' in sql:
                return ('a' if db == 'zbase' else 'b') * 32 + '\n'
            return ''
        g.psql = psql
        return g, calls, applied


class ScratchDatabase(Harness):
    def scratch_names(self, calls):
        return sorted({c[1].split('"')[1] for c in calls if c[0] == 'postgres' and c[1] and c[1].startswith('create database')})

    def test_each_run_has_its_own_scratch_copy(self):
        names = []
        for _ in range(2):
            g, calls, _ = self.run_build()
            with contextlib.redirect_stdout(io.StringIO()):
                g.build(fake_spec(), 'zbase')
            names += self.scratch_names(calls)
            self.assertTrue(any(c[1] == f'drop database if exists "{self.scratch_names(calls)[0]}"' for c in calls), 'the copy is dropped')
        self.assertEqual(len(names), 2)
        self.assertNotEqual(names[0], names[1], 'two runs must not share a scratch database')
        self.assertNotIn('zdt_gen_tmp', names)

    def test_a_failed_run_drops_only_its_own_copy(self):
        g, calls, _ = self.run_build(fail_on=lambda db, sql: db != 'postgres' and db != 'zbase' and sql.startswith('begin;'))
        with self.assertRaises(SystemExit):
            g.build(fake_spec(), 'zbase')
        made = self.scratch_names(calls)
        self.assertEqual(len(made), 1)
        failed = max(i for i, c in enumerate(calls) if c[0] == made[0] and c[1].startswith('begin;'))
        self.assertIn(('postgres', f'drop database if exists "{made[0]}"'), calls[failed + 1:], 'the failed run cleans up its own copy')
        drops = [c[1] for c in calls if c[0] == 'postgres' and c[1].startswith('drop database')]
        self.assertTrue(all(made[0] in d for d in drops), 'no other database is dropped')

    def test_a_copy_that_could_not_be_dropped_is_named_and_the_first_error_kept(self):
        g, calls, _ = self.run_build(fail_on=lambda db, sql: db != 'postgres' and db != 'zbase' and sql.startswith('begin;'), drop_fails=True)
        err = io.StringIO()
        with contextlib.redirect_stderr(err), self.assertRaises(SystemExit) as raised:
            g.build(fake_spec(), 'zbase')
        made = self.scratch_names(calls)[0]
        self.assertEqual(str(raised.exception), 'psql failed (test)', 'the measuring error is the one raised')
        self.assertIn(made, err.getvalue())
        self.assertIn('could not be dropped', err.getvalue())

    def test_psql_that_cannot_start_while_cleaning_up_keeps_the_first_error_and_still_tries_the_drop(self):
        g, calls, _ = self.run_build(fail_on=lambda db, sql: db not in ('postgres', 'zbase') and sql.startswith('begin;'), cannot_start=True)
        err = io.StringIO()
        with contextlib.redirect_stderr(err), self.assertRaises(SystemExit) as raised:
            g.build(fake_spec(), 'zbase')
        made = self.scratch_names(calls)[0]
        self.assertEqual(str(raised.exception), 'psql failed (test)')
        self.assertIn(('postgres', f'drop database if exists "{made}"'), calls, 'the drop is tried after the termination failed')
        self.assertIn(made, err.getvalue())
        self.assertIn('could not be dropped', err.getvalue())

    def test_a_dropped_copy_says_nothing(self):
        g, _, _ = self.run_build()
        err = io.StringIO()
        with contextlib.redirect_stderr(err), contextlib.redirect_stdout(io.StringIO()):
            g.build(fake_spec(), 'zbase')
        self.assertEqual(err.getvalue(), '')


class OneRun(Harness):
    def test_the_rollback_restores_the_text_whose_md5_its_guard_accepts(self):
        g, calls, _ = self.run_build()
        with contextlib.redirect_stdout(io.StringIO()):
            g.build(fake_spec(), 'zbase')
        mig, rb = self.read('zella_fake.sql'), self.read('rollback', 'zella_fake_rollback.sql')
        self.assertIn(f'"{BEFORE_MD5}"', mig, 'the forward guard accepts the md5 read with the text')
        self.assertIn(f"('public.f(uuid)', '{BEFORE_MD5}')", rb, 'the rollback guard accepts the same md5')
        self.assertIn('select old;', rb, 'and the rollback restores that text')
        self.assertFalse([c for c in calls if c[0] == 'zbase' and c[1] and c[1].startswith('select md5(pg_get_functiondef')],
                         'no second, separate read of the base md5')

    def test_the_base_gets_this_runs_own_migration_and_both_files_go_in_place_together(self):
        g, calls, applied = self.run_build()
        with contextlib.redirect_stdout(io.StringIO()):
            g.build(fake_spec(), 'zbase')
        base = [a for a in applied if a[0] == 'zbase']
        self.assertEqual(len(base), 1)
        self.assertNotEqual(base[0][1], self.path('zella_fake.sql'), 'never the shared path another run can overwrite')
        self.assertEqual(base[0][2], self.read('zella_fake.sql'), 'what was applied is what is in place')
        self.assertEqual(sorted(os.listdir(self.path())), ['rollback', 'zella_fake.sql'], 'no file of this run is left over')
        self.assertEqual(os.listdir(self.path('rollback')), ['zella_fake_rollback.sql'])

    def test_a_migration_the_base_refuses_leaves_the_files_as_they_were(self):
        self.write('-- before\n', 'zella_fake.sql')
        self.write('-- rollback before\n', 'rollback', 'zella_fake_rollback.sql')
        g, _, _ = self.run_build(fail_on=lambda db, f: db == 'zbase' and f.endswith('.tmp'))
        with self.assertRaises(SystemExit):
            g.build(fake_spec(), 'zbase')
        self.assertEqual(self.read('zella_fake.sql'), '-- before\n')
        self.assertEqual(self.read('rollback', 'zella_fake_rollback.sql'), '-- rollback before\n')
        # psql failing can't tell a refusal from a client error after the commit: the intent stays for the next run
        # (test_a_pending_migration_the_base_refuses_on_recovery_is_dropped_and_the_pair_kept follows it through)
        self.assertTrue(os.path.exists(self.path('rollback', 'zella_fake_rollback.sql.publishing')))

    def test_a_run_stopped_between_the_two_renames_is_finished_by_the_next(self):
        self.write('-- old migration\n', 'zella_fake.sql')
        self.write('-- old rollback\n', 'rollback', 'zella_fake_rollback.sql')
        g, _, _ = self.run_build()
        real, n = os.replace, []
        def stop_second(a, b):
            if b.endswith('.sql'):   # the renames of the pair (the intent's own rename is not one of them)
                n.append(b)
            if len(n) == 2 and b.endswith('.sql'):
                raise KeyboardInterrupt('stopped between the renames (test)')
            real(a, b)
        os.replace = stop_second
        try:
            with contextlib.redirect_stdout(io.StringIO()), self.assertRaises(KeyboardInterrupt):
                g.build(fake_spec(), 'zbase')
        finally:
            os.replace = real
        self.assertIn('select new;', self.read('zella_fake.sql'))
        self.assertEqual(self.read('rollback', 'zella_fake_rollback.sql'), '-- old rollback\n')
        self.assertTrue(os.path.exists(self.path('rollback', 'zella_fake_rollback.sql.publishing')), 'the journal stays')
        self.assertTrue([f for f in os.listdir(self.path('rollback')) if f.endswith('.tmp')], 'and so does the pending rollback')
        again, _, _ = self.run_build()
        with contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(again.recover(), ['zella_fake_rollback.sql.publishing'])
        self.assertIn('select old;', self.read('rollback', 'zella_fake_rollback.sql'), 'the new rollback is in place')
        self.assertEqual(os.listdir(self.path('rollback')), ['zella_fake_rollback.sql'])
        self.assertEqual(sorted(os.listdir(self.path())), ['rollback', 'zella_fake.sql'])

    def test_a_run_that_stops_right_after_the_base_committed_is_finished_by_the_next(self):
        self.write('-- old migration\n', 'zella_fake.sql')
        self.write('-- old rollback\n', 'rollback', 'zella_fake_rollback.sql')
        g, calls, applied = self.run_build()
        inner = g.psql
        def crash_after_commit(db, sql=None, file=None, check=True):
            out = inner(db, sql, file, check)
            if db == 'zbase' and file:
                raise KeyboardInterrupt('stopped right after the base committed (test)')
            return out
        g.psql = crash_after_commit
        with contextlib.redirect_stdout(io.StringIO()), self.assertRaises(KeyboardInterrupt):
            g.build(fake_spec(), 'zbase')
        self.assertEqual(self.read('zella_fake.sql'), '-- old migration\n', 'nothing published yet')
        self.assertTrue(os.path.exists(self.path('rollback', 'zella_fake_rollback.sql.publishing')), 'the intent was written before the base was touched')
        again, calls2, applied2 = self.run_build()
        with contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(again.recover(), ['zella_fake_rollback.sql.publishing'])
        self.assertEqual([a[0] for a in applied2], ['zbase'], 'the pending migration is applied to the recorded base again (a no-op there once applied)')
        self.assertIn('select new;', self.read('zella_fake.sql'))
        self.assertIn('select old;', self.read('rollback', 'zella_fake_rollback.sql'))
        self.assertEqual(sorted(os.listdir(self.path())), ['rollback', 'zella_fake.sql'])
        self.assertEqual(os.listdir(self.path('rollback')), ['zella_fake_rollback.sql'])

    def test_a_run_that_stops_while_writing_the_intent_leaves_no_journal_and_the_base_untouched(self):
        self.write('-- old migration\n', 'zella_fake.sql')
        self.write('-- old rollback\n', 'rollback', 'zella_fake_rollback.sql')
        g, calls, applied = self.run_build()
        real_dump = g.json.dump
        def half(obj, f, **kw):
            f.write('{"base": "zba')
            raise KeyboardInterrupt('stopped while writing the intent (test)')
        g.json.dump = half
        try:
            with contextlib.redirect_stdout(io.StringIO()), self.assertRaises(KeyboardInterrupt):
                g.build(fake_spec(), 'zbase')
        finally:
            g.json.dump = real_dump
        self.assertFalse([a for a in applied if a[0] == 'zbase'], 'the base is not touched before the intent is in place')
        self.assertFalse(os.path.exists(self.path('rollback', 'zella_fake_rollback.sql.publishing')), 'no half-written journal')
        again, _, applied2 = self.run_build()
        with contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(again.recover(), [])
        self.assertEqual(applied2, [])
        self.assertEqual(self.read('zella_fake.sql'), '-- old migration\n')
        self.assertEqual(self.read('rollback', 'zella_fake_rollback.sql'), '-- old rollback\n')
        self.assertEqual(sorted(os.listdir(self.path())), ['rollback', 'zella_fake.sql'], 'stray pending files are cleared')
        self.assertEqual(os.listdir(self.path('rollback')), ['zella_fake_rollback.sql'])

    def test_a_client_error_after_the_base_committed_keeps_the_intent_for_the_next_run(self):
        self.write('-- old migration\n', 'zella_fake.sql')
        self.write('-- old rollback\n', 'rollback', 'zella_fake_rollback.sql')
        g, _, _ = self.run_build()
        inner = g.psql
        def lost_after_commit(db, sql=None, file=None, check=True):
            out = inner(db, sql, file, check)
            if db == 'zbase' and file:
                raise SystemExit('psql failed on zbase: server closed the connection unexpectedly (test)')
            return out
        g.psql = lost_after_commit
        with contextlib.redirect_stdout(io.StringIO()), self.assertRaises(SystemExit):
            g.build(fake_spec(), 'zbase')
        self.assertTrue(os.path.exists(self.path('rollback', 'zella_fake_rollback.sql.publishing')), 'the intent is kept')
        self.assertEqual(len([f for f in os.listdir(self.path()) if f.endswith('.tmp')]), 1, 'and the pending migration')
        again, _, applied = self.run_build()
        with contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(again.recover(), ['zella_fake_rollback.sql.publishing'])
        self.assertEqual([a[0] for a in applied], ['zbase'])
        self.assertIn('select new;', self.read('zella_fake.sql'))
        self.assertIn('select old;', self.read('rollback', 'zella_fake_rollback.sql'))

    def test_a_pending_migration_the_base_refuses_on_recovery_is_dropped_and_the_pair_kept(self):
        self.write('-- old migration\n', 'zella_fake.sql')
        self.write('-- old rollback\n', 'rollback', 'zella_fake_rollback.sql')
        g, _, _ = self.run_build(fail_on=lambda db, f: db == 'zbase' and f.endswith('.tmp'))
        with contextlib.redirect_stdout(io.StringIO()), self.assertRaises(SystemExit):
            g.build(fake_spec(), 'zbase')
        again, _, _ = self.run_build(fail_on=lambda db, f: db == 'zbase' and f.endswith('.tmp'))
        err = io.StringIO()
        with contextlib.redirect_stderr(err):
            again.recover()
        self.assertIn('refused', err.getvalue())
        self.assertEqual(self.read('zella_fake.sql'), '-- old migration\n')
        self.assertEqual(os.listdir(self.path('rollback')), ['zella_fake_rollback.sql'])
        self.assertEqual(sorted(os.listdir(self.path())), ['rollback', 'zella_fake.sql'])

    def test_files_and_directories_are_synced_before_the_journal_counts_and_before_it_goes(self):
        g, _, _ = self.run_build()
        log = []
        g.sync_file = lambda path: log.append(('sync_file', os.path.basename(path)))
        g.sync_dir = lambda path: log.append(('sync_dir', os.path.relpath(path, self.repo.name)))
        real_replace, real_remove = os.replace, os.remove
        def rec_replace(a, b):
            log.append(('replace', os.path.basename(b)))
            real_replace(a, b)
        def rec_remove(p):
            log.append(('remove', os.path.basename(p)))
            real_remove(p)
        os.replace, os.remove = rec_replace, rec_remove
        try:
            with contextlib.redirect_stdout(io.StringIO()):
                g.build(fake_spec(), 'zbase')
        finally:
            os.replace, os.remove = real_replace, real_remove
        journal = log.index(('replace', 'zella_fake_rollback.sql.publishing'))
        synced = [i for i, e in enumerate(log) if e[0] == 'sync_file' and e[1].endswith('.tmp') and not e[1].startswith('zella_fake_rollback.sql.publishing')]
        self.assertEqual(len(synced), 2, 'both pending files are synced')
        self.assertTrue(all(i < journal for i in synced), 'before the journal is in place')
        self.assertTrue(any(e == ('sync_dir', 'sql') for e in log[:journal]) and any(e == ('sync_dir', os.path.join('sql', 'rollback')) for e in log[:journal]))
        renames = [log.index(('replace', 'zella_fake.sql')), log.index(('replace', 'zella_fake_rollback.sql'))]
        gone = log.index(('remove', 'zella_fake_rollback.sql.publishing'))
        between = log[max(renames) + 1:gone]
        self.assertIn(('sync_dir', 'sql'), between, 'the renames are synced before the journal goes')
        self.assertIn(('sync_dir', os.path.join('sql', 'rollback')), between)

    def test_the_forward_guard_accepts_only_a_whole_state(self):
        g, _, _ = self.run_build()
        with contextlib.redirect_stdout(io.StringIO()):
            g.build(fake_spec(), 'zbase')
        mig = self.read('zella_fake.sql')
        self.assertIn('a helper of this file already exists while its functions are the earlier versions', mig)
        self.assertIn("some functions are this file''s and some are the earlier versions", mig)

    def test_one_run_at_a_time_per_checkout(self):
        g = load()
        g.REPO = self.repo.name
        held = g.lock_checkout()
        try:
            other = load()
            other.REPO = self.repo.name
            with self.assertRaises(SystemExit) as raised:
                other.lock_checkout(blocking=False)
            self.assertIn('another datetime generation run', str(raised.exception))
            elsewhere = load()
            elsewhere.REPO = self.repo.name + '-other-checkout'
            elsewhere.lock_checkout(blocking=False).close()   # another checkout is not held up
        finally:
            held.close()
        again = load()
        again.REPO = self.repo.name
        again.lock_checkout(blocking=False).close()           # free once the first run ends


class Environment(unittest.TestCase):
    def test_psql_never_inherits_a_host_address_or_service(self):
        g = load()
        seen = {}
        real = subprocess.run
        def fake_run(cmd, **kw):
            seen.update(cmd=cmd, env=kw.get('env'))
            return types.SimpleNamespace(returncode=0, stdout='', stderr='')
        keys = ('PGHOSTADDR', 'PGSERVICE', 'PGSERVICEFILE', 'PGCONNECT_TIMEOUT')
        saved = {k: os.environ.get(k) for k in keys}
        os.environ.update(PGHOSTADDR='192.0.2.10', PGSERVICE='elsewhere', PGSERVICEFILE='/nonexistent/pg_service.conf', PGCONNECT_TIMEOUT='5')
        subprocess.run = fake_run
        try:
            g.psql('zbase', 'select 1')
        finally:
            subprocess.run = real
            for k, v in saved.items():
                if v is None:
                    os.environ.pop(k, None)
                else:
                    os.environ[k] = v
        self.assertIsNotNone(seen['env'], 'psql gets an explicit environment')
        for k in ('PGHOSTADDR', 'PGSERVICE', 'PGSERVICEFILE'):
            self.assertNotIn(k, seen['env'])
        self.assertEqual(seen['env'].get('PGCONNECT_TIMEOUT'), '5', 'everything else is kept')
        self.assertEqual(seen['cmd'][seen['cmd'].index('-h') + 1], g.HOST, 'the isolated server comes from -h')


if __name__ == '__main__':
    unittest.main(verbosity=1)
