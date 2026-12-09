// Drives the evaluation harness against an ISOLATED test database through psql, as the server key would (service
// role). Used only by tests/ai_eval_runner/run.sh; the guard in run.sh has already checked the socket and database.
//   node drive.mjs <socket dir> <port> <db> <business id>
import { spawnSync } from 'node:child_process';
import { runBusinessEval } from '../../web/supabase/functions/_shared/eval-harness.js';

const [host, port, db, business] = process.argv.slice(2);
// each server function's parameters and types, so the arguments travel as one JSON value (never pasted into SQL)
const SIGS = {
  zella_eval_harness_input: [['p_business_id', 'uuid']],
  zella_eval_tool: [['p_business_id', 'uuid'], ['p_tool', 'text'], ['p_args', 'jsonb']],
  zella_eval_harness_record: [['p_business_id', 'uuid'], ['p_config_hash', 'text'], ['p_cases', 'jsonb'], ['p_checks', 'jsonb']],
};
const rpc = async (fn, args) => {
  const params = SIGS[fn].map(([k, t]) => `${k} => ${t === 'jsonb' ? `(:'a'::jsonb -> '${k}')` : `(:'a'::jsonb ->> '${k}')::${t}`}`).join(', ');
  const sql = `begin; set local request.jwt.claims = '{"role":"service_role"}'; set local role service_role;
    select to_jsonb(public.${fn}(${params})); commit;`;
  const r = spawnSync('psql', ['-h', host, '-p', port, '-U', 'postgres', '-qtAX', '-v', 'ON_ERROR_STOP=1', '-d', db, '-v', 'a=' + JSON.stringify(args), '-f', '-'],
    { input: sql, encoding: 'utf8' });
  if (r.status !== 0) throw new Error(fn + ': ' + (r.stderr || '').split('\n').find((l) => l.includes('ERROR')));
  return JSON.parse(r.stdout.trim().split('\n').pop());
};
const out = await runBusinessEval({ rpc }, business);
console.log(JSON.stringify({ total: out.total, passed: out.passed, business_passes: out.business_passes }));
