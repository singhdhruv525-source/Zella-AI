// Zella Voice evaluation runner (AI-15): runs one business's test questions through the evaluation harness
// (supabase/functions/_shared/eval-harness.js: the real assistant payload and tool path, a fake model) and stores the
// run, which the admin AI testing tab then shows. No provider is called, nothing is sent and nothing is charged.
//   SUPABASE_URL=... ZELLA_SERVER_SECRET_KEY=... node scripts/ai-eval-run.mjs --business <uuid>
// It reads the server key from the environment and never prints it. Against production it reads the business's
// settings and stores one ai_eval_runs row: run it there only with the owner's approval (NN-4).
// Prints the run's counts and the failed questions and rule checks; exits 1 when the business doesn't pass.
import { runBusinessEval } from '../supabase/functions/_shared/eval-harness.js';

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const i = process.argv.indexOf('--business');
const business = i > 0 ? process.argv[i + 1] : '';
if (!UUID.test(business ?? '')) { console.error('usage: node scripts/ai-eval-run.mjs --business <uuid>'); process.exit(2); }
const url = process.env.SUPABASE_URL; const key = process.env.ZELLA_SERVER_SECRET_KEY;
if (!url || !key) { console.error('SUPABASE_URL and ZELLA_SERVER_SECRET_KEY must be set (the key is never printed)'); process.exit(2); }

const { createClient } = await import('@supabase/supabase-js');
const sb = createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false } });
const db = {
  async rpc(fn, args) {
    const r = await sb.rpc(fn, args);
    if (r.error) throw new Error(fn + ': ' + String(r.error.message ?? '').slice(0, 200));
    return r.data;
  },
};
try {
  const run = await runBusinessEval(db, business);
  console.log(`${run.passed} of ${run.total} test questions passed; rule checks ${run.checks_passed ? 'all passed' : 'failed'}; ` +
    `the business ${run.business_passes ? 'passes' : 'does not pass'} (at least ${run.min_cases} questions, all passing).`);
  for (const f of run.failed ?? []) console.log(`  failed: ${f.question} (expected ${f.expected})`);
  process.exitCode = run.business_passes ? 0 : 1;   // an exit code, not an immediate exit: piped output is flushed first
} catch (e) {
  console.error('The run stopped and nothing was stored: ' + String(e?.message ?? e).slice(0, 300));
  process.exitCode = 2;
}
