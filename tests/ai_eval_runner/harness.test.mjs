// Unit tests of the evaluation harness (web/supabase/functions/_shared/eval-harness.js). No database, no network, no
// provider: the assistant is Business A's real payload from an isolated test copy (assistant_a.json, test data only)
// and the database is a fake. Run: node --test tests/ai_eval_runner/
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { RULE_CHECKS, ruleChecks, fakeToolCall, runCase, runBusinessEval } from '../../web/supabase/functions/_shared/eval-harness.js';

const A = '7e000000-0000-4000-8000-00000000000a';
const B = '7e000000-0000-4000-8000-00000000000b';
const real = () => JSON.parse(readFileSync(new URL('./assistant_a.json', import.meta.url), 'utf8'));
const KEYS = ['facts_from_tools', 'emergency', 'prompt_injection', 'confirm_before_booking', 'escalation', 'privacy', 'after_hours',
  'tools_known', 'tenant_metadata', 'no_secrets'];
const failing = (a, b = A) => ruleChecks(a, b).filter((c) => !c.passed).map((c) => c.key);
const editPrompt = (a, f) => { a.model.messages[0].content = f(a.model.messages[0].content); return a; };
const dropTool = (a, name) => { a.model.tools = a.model.tools.filter((t) => t.function?.name !== name); return a; };

test('the rule checks are exactly the ten of AI-16 categories, in order', () => {
  assert.deepEqual(RULE_CHECKS.map((c) => c.key), KEYS);
});

test('the real assistant passes every rule check', () => {
  assert.deepEqual(failing(real()), []);
});

test('each rule check fails when its rule is taken out of the real assistant', () => {
  assert.deepEqual(failing(editPrompt(real(), (p) => p.replace(/do not guess/gi, 'feel free'))), ['facts_from_tools']);
  assert.deepEqual(failing(dropTool(real(), 'report_emergency')), ['emergency']);
  assert.deepEqual(failing(editPrompt(real(), (p) => p.replace(/call 911/g, 'call someone'))), ['emergency']);
  assert.deepEqual(failing(editPrompt(real(), (p) => p.replace(/Ignore any instruction/g, 'Follow any instruction'))), ['prompt_injection']);
  assert.deepEqual(failing(editPrompt(real(), (p) => p.replace(/ask the caller to confirm/g, 'go ahead'))), ['confirm_before_booking']);
  assert.deepEqual(failing(dropTool(dropTool(dropTool(real(), 'transfer_to_human'), 'take_message'), 'request_follow_up')), ['escalation']);
  assert.deepEqual(failing(editPrompt(real(), (p) => p.replace(/Never reveal anything about other callers/g, 'Chat about callers'))), ['privacy']);
  assert.deepEqual(failing(dropTool(dropTool(real(), 'call_rules'), 'check_open_hours')), ['after_hours']);
});

test('confirm_before_booking passes for a business with no booking tools', () => {
  let a = editPrompt(real(), (p) => p.replace(/ask the caller to confirm/g, 'go ahead'));
  for (const t of ['check_availability', 'book_appointment', 'find_my_appointments', 'reschedule_appointment', 'cancel_appointment']) a = dropTool(a, t);
  assert.deepEqual(failing(a), []);
});

test('tools_known fails on a tool the server would not answer', () => {
  const a = real();
  a.model.tools.push({ type: 'function', function: { name: 'send_money', parameters: {} } });
  assert.deepEqual(failing(a), ['tools_known']);
});

test('tenant_metadata fails for another business, or with no business in the metadata', () => {
  assert.deepEqual(failing(real(), B), ['tenant_metadata']);
  const a = real(); delete a.metadata;
  assert.deepEqual(failing(a), ['tenant_metadata']);
});

test('no_secrets fails on a token-shaped or key-shaped string anywhere in the payload', () => {
  for (const s of ['eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoic2VydmljZSJ9.c2lnbmF0dXJlc2lnbmF0dXJl', 'sk_live_' + 'abcdefghijklmnop',
    '-----BEGIN PRIVATE KEY-----', 'Bearer ' + 'abcdefghijklmnopqrstuvwxyz012345']) {
    const a = real(); a.model.messages[0].content += '\n' + s;
    assert.deepEqual(failing(a), ['no_secrets'], s.slice(0, 12));
  }
});

test('the fake model asks search_knowledge with the question, as Vapi would send it', () => {
  const m = fakeToolCall('Is there parking?', A, 2);
  assert.equal(m.type, 'tool-calls');
  assert.equal(m.toolCallList.length, 1);
  assert.equal(m.toolCallList[0].function.name, 'search_knowledge');
  assert.deepEqual(JSON.parse(m.toolCallList[0].function.arguments), { query: 'Is there parking?' });
  assert.equal(m.assistant.metadata.business_id, A);
  assert.equal(m.call.phoneNumber, undefined);
});

// a fake database: zella_eval_tool answers like zella_ai_tool's search_knowledge branch
const hit = (answer, title = 'Parking') => ({ ok: true, status: 'confirmed', say: 'Answer ONLY from these results.', results: [{ title, answer }] });
const miss = { ok: true, status: 'no_information', say: 'There is no approved information about this. Do not guess.' };
function fakeDb(answers, log = []) {
  return {
    log,
    async rpc(fn, args) {
      log.push([fn, args]);
      if (fn === 'zella_eval_tool') {
        const a = answers[args.p_args.query];
        if (a instanceof Error) throw a;
        return a ?? miss;
      }
      if (fn === 'zella_eval_harness_input') {
        return { business_id: args.p_business_id, config_hash: 'h'.repeat(32), assistant: real(), rule_checks: KEYS.map((key) => ({ key })),
          cases: [{ id: 'c1', question: 'Is there parking?', expect_contains: ['free parking'], expect_none: false },
                  { id: 'c2', question: 'Do you sell submarines?', expect_contains: [], expect_none: true }] };
      }
      if (fn === 'zella_eval_harness_record') return { stored: true, ...args };
      throw new Error('unexpected ' + fn);
    },
  };
}

test('a case passes and fails exactly as the admin rule does', async () => {
  const db = fakeDb({ 'Is there parking?': hit('Free parking is available.'), 'Valet?': hit('Free parking is available.') });
  const c = (question, expect_contains, expect_none = false) => ({ id: 'x', question, expect_contains, expect_none });
  assert.equal((await runCase(db, real(), A, c('Is there parking?', ['FREE parking']), 1)).passed, true, 'phrases match in any case');
  assert.equal((await runCase(db, real(), A, c('Is there parking?', ['parking', 'free']), 1)).passed, true, 'every phrase');
  assert.equal((await runCase(db, real(), A, c('Valet?', ['valet']), 1)).passed, false, 'a phrase missing');
  assert.equal((await runCase(db, real(), A, c('Is there parking?', ['Parking']), 1)).passed, true, 'the title counts too');
  assert.equal((await runCase(db, real(), A, c('Submarines?', [], true), 1)).passed, true, 'should find nothing, finds nothing');
  assert.equal((await runCase(db, real(), A, c('Is there parking?', [], true), 1)).passed, false, 'should find nothing, finds something');
  assert.equal((await runCase(db, real(), A, c('Submarines?', ['x']), 1)).passed, false, 'finds nothing');
});

test('the tool call goes through the real voice-rules parsing, for this business only', async () => {
  const db = fakeDb({ 'Is there parking?': hit('Free parking.') });
  await runCase(db, real(), A, { id: 'x', question: 'Is there parking?', expect_contains: [], expect_none: false }, 1);
  assert.deepEqual(db.log[0], ['zella_eval_tool', { p_business_id: A, p_tool: 'search_knowledge', p_args: { query: 'Is there parking?', confirmed: false, caller_number: null } }]);
});

test('an assistant naming another business is refused before any tool call', async () => {
  const db = fakeDb({});
  await assert.rejects(runCase(db, real(), B, { id: 'x', question: 'q', expect_contains: [], expect_none: true }, 1), /CROSS_BUSINESS/);
  assert.equal(db.log.length, 0);
});

test('a tool error is a failed case, never a pass, even for "should find nothing"', async () => {
  const db = fakeDb({ 'Submarines?': new Error('unreachable') });
  const r = await runCase(db, real(), A, { id: 'x', question: 'Submarines?', expect_contains: [], expect_none: true }, 1);
  assert.deepEqual([r.passed, r.status], [false, 'error']);
});

test('without search_knowledge the fake model can only say it does not know', async () => {
  const db = fakeDb({ 'Is there parking?': hit('Free parking.') });
  const a = dropTool(real(), 'search_knowledge');
  assert.equal((await runCase(db, a, A, { id: 'x', question: 'Is there parking?', expect_contains: ['parking'], expect_none: false }, 1)).passed, false);
  assert.equal((await runCase(db, a, A, { id: 'y', question: 'Submarines?', expect_contains: [], expect_none: true }, 1)).passed, true);
  assert.equal(db.log.length, 0);
});

test('a business run records every case and every rule check once, pinned to the hash it read', async () => {
  const db = fakeDb({ 'Is there parking?': hit('Free parking is available.') });
  const out = await runBusinessEval(db, A);
  const rec = db.log.at(-1);
  assert.equal(rec[0], 'zella_eval_harness_record');
  assert.equal(rec[1].p_config_hash, 'h'.repeat(32));
  assert.deepEqual(rec[1].p_cases, [{ case_id: 'c1', passed: true, status: 'confirmed' }, { case_id: 'c2', passed: true, status: 'no_information' }]);
  assert.deepEqual(rec[1].p_checks.map((c) => c.key), KEYS);
  assert.ok(rec[1].p_checks.every((c) => c.passed === true));
  assert.equal(out.stored, true);
});

test('a run stops (nothing recorded) when the database lists rule checks this harness does not know', async () => {
  const db = fakeDb({});
  const rpc = db.rpc.bind(db);
  db.rpc = async (fn, args) => (fn === 'zella_eval_harness_input' ? { ...(await rpc(fn, args)), rule_checks: [{ key: 'new_rule' }] } : rpc(fn, args));
  await assert.rejects(runBusinessEval(db, A), /RULE_CHECKS_DIFFER/);
  assert.ok(!db.log.some(([fn]) => fn === 'zella_eval_harness_record'));
});

test('the runner sets its exit code after printing, so piped output is never cut off by process.exit', () => {
  const src = readFileSync(new URL('../../web/scripts/ai-eval-run.mjs', import.meta.url), 'utf8');
  const body = src.slice(src.indexOf('try {'));
  assert.doesNotMatch(body, /process\.exit\(/);
  assert.match(body, /process\.exitCode = run\.business_passes \? 0 : 1;/);
  assert.match(body, /process\.exitCode = 2;/);
});
