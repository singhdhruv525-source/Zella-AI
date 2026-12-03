#!/usr/bin/env python3
"""Checks sql/generators/datetime/gen.py without a database (no psql is run; the calls are recorded):
each run measures in its own scratch copy, never a shared name, and drops only that copy, also when the run fails.
  python3 tests/datetime/gen_test.py
"""
import importlib.util, os, sys, types, unittest

HERE = os.path.dirname(os.path.abspath(__file__))
GEN = os.path.join(HERE, '..', '..', 'sql', 'generators', 'datetime', 'gen.py')


def load():
    spec = importlib.util.spec_from_file_location('gen_under_test', GEN)
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


def fake_spec(name='zella_fake'):
    return types.SimpleNamespace(NAME=name, REPLACED=[('public.f(uuid)', [('old', 'new')])], ADDED='', ADDED_SIGS=[],
                                 AFTER='', NEEDS=[], HEADER='-- h', ROLLBACK_HEADER='-- r', ROLLBACK_FIRST='', ROLLBACK='')


class ScratchDatabase(unittest.TestCase):
    def run_build(self, fail_on=None):
        g = load()
        calls = []
        def psql(db, sql=None, file=None, check=True):
            calls.append((db, sql or file))
            if fail_on and fail_on(db, sql or ''):
                raise SystemExit('psql failed (test)')
            if sql and 'pg_get_functiondef(to_regprocedure' in sql and 'md5' not in sql:
                return 'select old\n'
            if sql and 'md5(' in sql:
                return ('a' if db == 'zbase' else 'b') * 32 + '\n'
            return ''
        g.psql = psql
        written = []
        g.open = lambda path, mode='r': types.SimpleNamespace(write=lambda text: written.append(path))
        return g, calls

    def scratch_names(self, calls):
        return sorted({c[1].split('"')[1] for c in calls if c[0] == 'postgres' and c[1] and c[1].startswith('create database')})

    def test_each_run_has_its_own_scratch_copy(self):
        names = []
        for _ in range(2):
            g, calls = self.run_build()
            g.build(fake_spec(), 'zbase')
            names += self.scratch_names(calls)
            self.assertTrue(any(c[1] == f'drop database if exists "{self.scratch_names(calls)[0]}"' for c in calls), 'the copy is dropped')
        self.assertEqual(len(names), 2)
        self.assertNotEqual(names[0], names[1], 'two runs must not share a scratch database')
        self.assertNotIn('zdt_gen_tmp', names)

    def test_a_failed_run_drops_only_its_own_copy(self):
        g, calls = self.run_build(fail_on=lambda db, sql: db != 'postgres' and db != 'zbase' and sql.startswith('begin;'))
        with self.assertRaises(SystemExit):
            g.build(fake_spec(), 'zbase')
        made = self.scratch_names(calls)
        self.assertEqual(len(made), 1)
        failed = max(i for i, c in enumerate(calls) if c[0] == made[0] and c[1].startswith('begin;'))
        self.assertIn(('postgres', f'drop database if exists "{made[0]}"'), calls[failed + 1:], 'the failed run cleans up its own copy')
        drops = [c[1] for c in calls if c[0] == 'postgres' and c[1].startswith('drop database')]
        self.assertTrue(all(made[0] in d for d in drops), 'no other database is dropped')



if __name__ == '__main__':
    unittest.main(verbosity=1)
