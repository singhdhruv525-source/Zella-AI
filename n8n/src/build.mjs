// Builds the importable n8n workflow files from the Code-node sources.
// Run: node n8n/src/build.mjs
import { writeFileSync, mkdirSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { loadCode, META_GRAPH } from './load.mjs';

const out = join(dirname(fileURLToPath(import.meta.url)), '..', 'workflows');
mkdirSync(out, { recursive: true });

const SUPABASE = 'https://pffqxlumqhjdbzvvoszm.supabase.co';
const SUPABASE_CRED = { httpCustomAuth: { id: '', name: 'Zella Supabase service role' } };
const GATEWAY_CRED = { httpHeaderAuth: { id: '', name: 'Zella gateway secret' } };

const id = (name) => {
  const h = createHash('sha1').update(name).digest('hex');
  return `${h.slice(0, 8)}-${h.slice(8, 12)}-4${h.slice(13, 16)}-8${h.slice(17, 20)}-${h.slice(20, 32)}`;
};
// Every outside call gets a time limit, so a slow provider cannot hold a run open (60 s for the AI, 30 s for the rest).
const withTimeout = (type, parameters) => {
  if (type !== 'n8n-nodes-base.httpRequest' || !parameters || typeof parameters !== 'object') return parameters;
  const options = parameters.options && typeof parameters.options === 'object' ? parameters.options : {};
  if (options.timeout) return parameters;
  return { ...parameters, options: { ...options, timeout: String(parameters.url || '').includes('api.anthropic.com') ? 60000 : 30000 } };
};
const node = (name, type, typeVersion, position, parameters, extra = {}) => ({
  parameters: withTimeout(type, parameters), id: id(name), name, type, typeVersion, position, ...extra,
});
const rpcNode = (name, position, fn, bodyExpr, opts = {}) =>
  node(name, 'n8n-nodes-base.httpRequest', 4.2, position, {
    method: 'POST',
    url: opts.urlExpr ?? `${SUPABASE}/rest/v1/rpc/${fn}`,
    authentication: 'genericCredentialType',
    genericAuthType: 'httpCustomAuth',
    sendBody: true,
    specifyBody: 'json',
    jsonBody: bodyExpr,
    options: opts.full ? { response: { response: { fullResponse: true, neverError: true, responseFormat: 'json' } } } : {},
  }, { credentials: SUPABASE_CRED, ...(opts.timeout ? {} : {}) });
const code = (name, position, file, vars = {}) =>
  node(name, 'n8n-nodes-base.code', 2, position, { mode: 'runOnceForEachItem', jsCode: loadCode(file, vars) });
const codeAll = (name, position, file, vars = {}) =>
  node(name, 'n8n-nodes-base.code', 2, position, { mode: 'runOnceForAllItems', jsCode: loadCode(file, vars) });
const ifBool = (name, position, expr) =>
  node(name, 'n8n-nodes-base.if', 2, position, {
    conditions: {
      options: { caseSensitive: true, leftValue: '', typeValidation: 'strict' },
      conditions: [{ id: id(name + ':c'), leftValue: expr, rightValue: '', operator: { type: 'boolean', operation: 'true', singleValue: true } }],
      combinator: 'and',
    },
    options: {},
  });
const link = (to, index = 0) => ({ node: to, type: 'main', index });
// One claimed item at a time, all the way to its finish (audit R4-1; NN-8, REQ-AUT-06). n8n runs each step for every item it
// holds before the next step, so with 20 texts the database's last check on opt-outs ran for all 20 before the first was
// sent. Through this loop it runs right before each one. Every way an item can end must lead back here, or the rest wait for
// the next run. resetFrom: with two claims in one workflow, each claim starts the loop afresh (n8n's Reset option).
const LOOP = 'One at a time';
const oneAtATime = (position, resetFrom = null) => node(LOOP, 'n8n-nodes-base.splitInBatches', 3, position,
  { batchSize: 1, options: resetFrom ? { reset: `={{ ${JSON.stringify(resetFrom)}.includes($prevNode.name) }}` } : {} });
const loopTo = (first) => ({ [LOOP]: { main: [[], [link(first)]] } });
// AUT-9 / AUT-10: every workflow reports unhandled failures to Zella Voice - Failure Alert (which raises a platform alert) and
// keeps no data from successful runs, since nearly every workflow handles customer details. Failure Alert itself has
// no error workflow (see below).
// the id is derived from the workflow's first name and stays fixed, so links to it never change
const FAILURE_WORKFLOW_ID = id('Zella - Failure Alert');
// workflows whose runs carry secrets or call content: no execution data is saved, failed or manual runs included
const NO_SAVED_RUNS = { errorWorkflow: FAILURE_WORKFLOW_ID, saveDataSuccessExecution: 'none', saveDataErrorExecution: 'none', saveManualExecutions: false, saveExecutionProgress: false };
// One item's lost connection never stops the others (CodeAnt on PR 951): in a workflow that claims work, a request box that gets
// no answer goes on to the box that reads it, which never takes that for "done". Two kinds still stop, and n8n/test.mjs holds the
// reasons: the claim itself (nothing to go on with), and AI Text Replies, which takes one text per run.
const ONE_ITEM_RUNS = ['Zella Voice - AI Text Replies'];
const goOn = (name, nodes) => (ONE_ITEM_RUNS.includes(name) || !nodes.some((n) => n.name.startsWith('Claim ')) ? nodes
  : nodes.map((n) => (n.type === 'n8n-nodes-base.httpRequest' && !n.onError && !n.name.startsWith('Claim ') ? { ...n, onError: 'continueRegularOutput' } : n)));
const wf = (name, nodes, connections, extraSettings = {}) => ({
  name, nodes: goOn(name, nodes), connections, active: false,
  settings: { executionOrder: 'v1', executionTimeout: 300, errorWorkflow: FAILURE_WORKFLOW_ID, saveDataSuccessExecution: 'none', ...extraSettings }, pinData: {},
  meta: { templateCredsSetupCompleted: false },
});

// Every webhook Vapi calls is checked by the database before anything else runs (sql/zella_vapi_auth.sql): the exact
// bytes, Vapi's HMAC signature and timestamp (or its Bearer token), and that the request was not seen before. The
// gateway header (X-Zella-Secret) stays as an outer check. A refused request gets 401 where Vapi waits for an answer.
const secureVapi = (w, webhookName, respond) => {
  const hook = w.nodes.find((n) => n.name === webhookName);
  hook.parameters.options = { ...hook.parameters.options, rawBody: true };
  const next = w.connections[webhookName].main[0];
  const [x, y] = hook.position;
  w.nodes.push(
    codeAll('Read request', [x + 120, y - 240], 'vapi-auth-read.js'),
    rpcNode('Check signature', [x + 360, y - 240], 'zella_vapi_authenticate', '={{ JSON.stringify($json.record) }}', { full: true }),
    ifBool('Signed', [x + 600, y - 240], "={{ $json.statusCode === 200 && $json.body === 'ok' }}"),
    codeAll('Request', [x + 840, y - 320], 'vapi-auth-pass.js', { WEBHOOK: webhookName }),
  );
  if (respond) w.nodes.push(node('Refuse', 'n8n-nodes-base.respondToWebhook', 1.1, [x + 840, y - 120], {
    respondWith: 'json', responseBody: '={{ JSON.stringify({ error: "Unauthorized" }) }}', options: { responseCode: 401 },
  }));
  w.connections[webhookName] = { main: [[link('Read request')]] };
  w.connections['Read request'] = { main: [[link('Check signature')]] };
  w.connections['Check signature'] = { main: [[link('Signed')]] };
  w.connections['Signed'] = { main: [[link('Request')], respond ? [link('Refuse')] : []] };
  w.connections['Request'] = { main: [next] };
  return w;
};

// Every workflow except the gateway is started by the database dispatcher (sql/zella_dispatcher.sql), which
// calls it only when something is waiting. This keeps n8n Cloud's monthly run allowance for real work.
const runTrigger = (workflowName) => node('Run now', 'n8n-nodes-base.webhook', 2, [0, 200], {
  httpMethod: 'POST', path: 'zella/run/' + workflowName, authentication: 'headerAuth', responseMode: 'onReceived', options: {},
}, { webhookId: id('webhook:zella-run-' + workflowName), credentials: GATEWAY_CRED });

// ------------------------------------------------------------------ Event Gateway
const gateway = wf('Zella Voice - Event Gateway', [
  node('Receive event', 'n8n-nodes-base.webhook', 2, [0, 200], {
    httpMethod: 'POST', path: 'zella/events', authentication: 'headerAuth', responseMode: 'responseNode', options: {},
  }, { webhookId: id('webhook:zella-events'), credentials: GATEWAY_CRED }),
  code('Check event', [240, 200], 'gateway-validate.js'),
  ifBool('Is valid', [480, 200], '={{ $json.valid }}'),
  rpcNode('Store event', [720, 100], 'zella_ingest_event', '={{ JSON.stringify($json.rpc) }}', { full: true }),
  code('Build reply', [960, 100], 'gateway-map.js'),
  code('Build bad request reply', [720, 320], 'gateway-bad-request.js'),
  node('Reply', 'n8n-nodes-base.respondToWebhook', 1.1, [1200, 200], {
    respondWith: 'json', responseBody: '={{ $json.body }}', options: { responseCode: '={{ $json.status }}' },
  }),
], {
  'Receive event': { main: [[link('Check event')]] },
  'Check event': { main: [[link('Is valid')]] },
  'Is valid': { main: [[link('Store event')], [link('Build bad request reply')]] },
  'Store event': { main: [[link('Build reply')]] },
  'Build reply': { main: [[link('Reply')]] },
  'Build bad request reply': { main: [[link('Reply')]] },
});

// ------------------------------------------------------------------ Event Router
const router = wf('Zella Voice - Event Router', [
  runTrigger('event-router'),
  rpcNode('Claim events', [240, 200], 'zella_claim_events', '={{ JSON.stringify({ p_limit: 20 }) }}'),
  code('Route', [480, 200], 'router-route.js'),
  rpcNode('Start execution', [720, 200], 'zella_start_execution',
    "={{ JSON.stringify({ p_workflow_key: 'event_router', p_business_id: $json.event.business_id, p_event_id: $json.event.id, p_workflow_version: '1', p_correlation_id: $json.event.correlation_id }) }}",
    { full: true }),
  // the database refuses to start a run of an event this worker no longer holds (EVENT_NOT_CLAIMED, for example after
  // an admin sent it back): then nothing runs and the event is left alone for the worker that holds it now
  ifBool('Started', [840, 200], "={{ Number($json.statusCode) >= 200 && Number($json.statusCode) < 300 }}"),
  ifBool('Has handler', [960, 200], "={{ $('Route').item.json.plan !== null }}"),
  rpcNode('Run handler', [1200, 100], '',
    "={{ JSON.stringify($('Route').item.json.plan.body) }}",
    { full: true, urlExpr: `={{ '${SUPABASE}/rest/v1/rpc/' + $('Route').item.json.plan.rpc }}` }),
  code('Result', [1440, 200], 'router-result.js'),
  rpcNode('Finish execution', [1680, 200], 'zella_finish_execution',
    "={{ JSON.stringify({ p_execution_id: $json.execution_id, p_ok: $json.ok, p_step: $json.steps[$json.steps.length - 1].step, p_steps: $json.steps, p_error_category: $json.category, p_error: $json.error, p_needs_manual: $json.needs_manual }) }}",
    { full: true }),
  rpcNode('Complete event', [1920, 200], 'zella_complete_event',
    "={{ JSON.stringify({ p_event_id: $('Result').item.json.event_id, p_ok: $('Result').item.json.ok, p_error_category: $('Result').item.json.category, p_error: $('Result').item.json.error }) }}"),
], {
  'Run now': { main: [[link('Claim events')]] },
  'Claim events': { main: [[link('Route')]] },
  'Route': { main: [[link('Start execution')]] },
  'Start execution': { main: [[link('Started')]] },
  'Started': { main: [[link('Has handler')], []] },
  'Has handler': { main: [[link('Run handler')], [link('Result')]] },
  'Run handler': { main: [[link('Result')]] },
  'Result': { main: [[link('Finish execution')]] },
  'Finish execution': { main: [[link('Complete event')]] },
});


// ------------------------------------------------------------------ Timed jobs
// The 11 timed database jobs (overdue leads, daily summary, weekly review ...) no longer run in n8n. They run
// inside Supabase with pg_cron (sql/zella_dispatcher.sql), which costs no n8n runs. See n8n/README.md.

// ------------------------------------------------------------------ SMS Sender (reminders)
// Claim reminders -> prepare (consent + template) -> log -> send (only when live) -> report back.
// Dry-run is the default: until the database setting sms_live is true, nothing is sent.
// The Telnyx box ships with NO credential on purpose: n8n would otherwise attach any Header Auth
// credential it finds (including the gateway secret). Add the Telnyx key by hand when going live.
const finishNode = (name, pos) => rpcNode(name, pos, '', "={{ JSON.stringify($json.finish.body) }}",
  { full: true, urlExpr: `={{ '${SUPABASE}/rest/v1/rpc/' + $json.finish.rpc }}` });
// A queue that has moved to the work envelope (F-06, TEN-13): the finish adds the claim's business and token, which the
// Plan step took from the claim (one place for every finish path), but only to the completions that take them; any
// other finish (zella_business_email_paced) gets its own body unchanged. The database refuses a completion without them.
const envelopeFinishNode = (name, pos, completions) => rpcNode(name, pos, '',
  `={{ JSON.stringify(Object.assign({}, $json.finish.body, ${JSON.stringify(completions)}.includes($json.finish.rpc) ? $('Plan').item.json.envelope : {})) }}`,
  { full: true, urlExpr: `={{ '${SUPABASE}/rest/v1/rpc/' + $json.finish.rpc }}` });

// The business's own mailbox (sql/zella_business_email.sql): the email workflows send an email whose transport is
// gmail or outlook through that provider. The database hands out the mailbox's refresh token for that one queued email
// (zella_business_email_mailbox_credentials); the token boxes exchange it for an access token with Zella Voice's own
// app registration, kept in n8n credentials (Custom Auth: client_id and client_secret in the body), named here; the
// send box itself ships with NO credential (the access token goes in its header). Because a token passes through
// these runs, the email workflows keep no execution data (NO_SAVED_RUNS).
// A token request that fails means nothing was sent: it goes on as token_failed and is tried again as before.
// The branch after every token box (MS1): keep the provider's new sign in, if it sent one, and say so when that fails. It
// sits above the token box, and n8n runs the upper branch first, so the token is kept before the send or sync goes on; no
// failure in it stops the run. p: a word for its step names, unique in the workflow.
const TOKEN_KEEP = {
  mail: { p: 'mail', vars: { PLAN: 'Plan mailbox', ID_NODE: 'After log', ID_FIELD: 'message_id', KIND: 'mail' }, what: 'A business mailbox' },
  sync: { p: 'sync', vars: { PLAN: 'Plan sync', ID_NODE: 'Plan sync', ID_FIELD: 'queue_id', KIND: 'calendar_queue' }, what: 'A business calendar' },
  pull: { p: 'pull', vars: { PLAN: 'Plan pull', ID_NODE: 'Plan pull', ID_FIELD: 'connection_id', KIND: 'calendar' }, what: 'A business calendar' },
  fetch: { p: 'fetch', file: 'review-token-new.js', vars: { PLAN: 'Plan fetch token', KIND: 'google_profile' }, what: 'A business Google profile' },
  post: { p: 'post', file: 'review-token-new.js', vars: { PLAN: 'Plan post token', KIND: 'google_profile' }, what: 'A business Google profile' },
};
const tokenKeepNodes = ({ p, vars, what, file = 'token-new.js' }, [x, y]) => [
  code('New ' + p + ' token', [x, y], file, vars),
  ifBool('Keep ' + p + ' token', [x + 200, y], '={{ !!$json.save }}'),
  { ...rpcNode('Save ' + p + ' token', [x + 400, y], '', '={{ JSON.stringify($json.save.body) }}', { full: true, urlExpr: `={{ '${SUPABASE}/rest/v1/rpc/' + $json.save.rpc }}` }),
    retryOnFail: true, maxTries: 3, waitBetweenTries: 2000, onError: 'continueRegularOutput' },
  code('Check ' + p + ' token', [x + 600, y], 'token-saved.js', { KIND: vars.KIND, WHAT: what }),
  ifBool(p + ' token not kept', [x + 800, y], '={{ !!$json.alert }}'),
  { ...rpcNode('Raise ' + p + ' token alert', [x + 1000, y], 'zella_platform_alert', '={{ JSON.stringify($json.alert) }}'),
    retryOnFail: true, maxTries: 3, waitBetweenTries: 5000, onError: 'continueRegularOutput' },
];
const tokenKeepConnections = ({ p }) => ({
  ['New ' + p + ' token']: { main: [[link('Keep ' + p + ' token')]] },
  ['Keep ' + p + ' token']: { main: [[link('Save ' + p + ' token')], []] },
  ['Save ' + p + ' token']: { main: [[link('Check ' + p + ' token')]] },
  ['Check ' + p + ' token']: { main: [[link(p + ' token not kept')]] },
  [p + ' token not kept']: { main: [[link('Raise ' + p + ' token alert')], []] },
});
const mailToken = (name, pos, provider) => ({ ...node(name, 'n8n-nodes-base.httpRequest', 4.2, pos, {
  method: 'POST', url: provider === 'outlook' ? 'https://login.microsoftonline.com/common/oauth2/v2.0/token' : 'https://oauth2.googleapis.com/token',
  authentication: 'genericCredentialType', genericAuthType: 'httpCustomAuth',
  sendHeaders: true, headerParameters: { parameters: [{ name: 'Content-Type', value: 'application/x-www-form-urlencoded' }] },
  sendBody: true, contentType: 'form-urlencoded',
  bodyParameters: { parameters: [
    { name: 'grant_type', value: 'refresh_token' },
    { name: 'refresh_token', value: "={{ $('Plan mailbox').item.json.token_form.refresh_token }}" },
    ...(provider === 'outlook' ? [{ name: 'scope', value: 'offline_access Mail.Send' }] : []),
  ] },
  options: { response: { response: { fullResponse: true, neverError: true, responseFormat: 'json' } } },
}, { credentials: { httpCustomAuth: { id: '', name: provider === 'outlook' ? 'Zella Microsoft mail client' : 'Zella Google mail client' } } }), onError: 'continueErrorOutput' });
const mailboxNodes = (skip) => [
  ifBool('Is mailbox', [2280, -100], "={{ $json.transport === 'gmail' || $json.transport === 'outlook' }}"),
  // through Resend: the email and its key are frozen first (sql/zella_email_same_key.sql), so a retry is the same email
  rpcNode('Start send', [2300, 60], 'zella_email_send_begin', '={{ JSON.stringify({ p_message_id: $json.message_id, p_request: $json.resend }) }}', { full: true }),
  code('Read start', [2320, 200], 'email-start.js', skip),
  ifBool('May send', [2340, 340], '={{ !$json.finish }}'),
  rpcNode('Get mailbox key', [2400, -400], 'zella_business_email_mailbox_credentials', '={{ JSON.stringify({ p_message_id: $json.message_id }) }}', { full: true }),
  code('Plan mailbox', [2520, -400], 'mailbox-plan.js'),
  ifBool('Mailbox key ok', [2640, -400], '={{ !$json.mailbox_fail }}'),
  ifBool('Mailbox is Outlook', [2760, -400], "={{ $json.provider === 'outlook' }}"),
  mailToken('Get Google mail token', [2880, -340], 'gmail'),
  mailToken('Get Microsoft mail token', [2880, -460], 'outlook'),
  ...tokenKeepNodes(TOKEN_KEEP.mail, [2880, -700]),
  code('Build mailbox send', [3000, -400], 'mailbox-build.js'),
  ifBool('Can send', [3120, -400], '={{ !$json.mailbox_fail }}'),
  // a mailbox has no retry key and we may not read its sent mail: no answer or a server error is held (ARC-4)
  { ...node('Send via mailbox', 'n8n-nodes-base.httpRequest', 4.2, [3240, -400], {
    method: 'POST', url: '={{ $json.request.url }}', authentication: 'none',
    sendHeaders: true, headerParameters: { parameters: [{ name: 'Authorization', value: '=Bearer {{ $json.access_token }}' }] },
    sendBody: true, specifyBody: 'json', jsonBody: '={{ JSON.stringify($json.request.body) }}',
    options: { response: { response: { fullResponse: true, neverError: true, responseFormat: 'json' } } },
  }), onError: 'continueErrorOutput' },
];
const mailboxConnections = (send) => ({
  'Send for real': { main: [[link('Is mailbox')], [link(send.finishName)]] },
  'Is mailbox': { main: [[link('Get mailbox key')], [link('Start send')]] },
  'Start send': { main: [[link('Read start')]] },
  'Read start': { main: [[link('May send')]] },
  'May send': { main: [[link(send.k)], [link(send.finishName)]] },
  'Get mailbox key': { main: [[link('Plan mailbox')]] },
  'Plan mailbox': { main: [[link('Mailbox key ok')]] },
  'Mailbox key ok': { main: [[link('Mailbox is Outlook')], [link('After send')]] },
  'Mailbox is Outlook': { main: [[link('Get Microsoft mail token')], [link('Get Google mail token')]] },
  'Get Google mail token': { main: [[link('New mail token'), link('Build mailbox send')], [link('Build mailbox send')]] },
  'Get Microsoft mail token': { main: [[link('New mail token'), link('Build mailbox send')], [link('Build mailbox send')]] },
  ...tokenKeepConnections(TOKEN_KEEP.mail),
  'Build mailbox send': { main: [[link('Can send')]] },
  'Can send': { main: [[link('Send via mailbox')], [link('After send')]] },
  'Send via mailbox': { main: [[link('After send')], [link('After send')]] },
});

// The same safe pipeline serves reminders and follow-up texts. Only the claim step and the small
// Code files differ (which id, which template, how the result is reported back).
// An email through Resend: always with the Idempotency-Key the database gave it (the same on every try of one email; Resend
// keeps it 24 hours) and a failed request goes on to the step that reads the answer (ARC-4, audit R1).
const resendNode = (pos, keyExpr = '={{ $json.key }}') => ({ ...node('Send via Resend', 'n8n-nodes-base.httpRequest', 4.2, pos, {
  method: 'POST', url: 'https://api.resend.com/emails', authentication: 'none',
  sendHeaders: true, headerParameters: { parameters: [{ name: 'Idempotency-Key', value: keyExpr }] },
  sendBody: true, specifyBody: 'json', jsonBody: '={{ JSON.stringify($json.resend) }}',
  options: { timeout: 30000, response: { response: { fullResponse: true, neverError: true, responseFormat: 'json' } } },
}), onError: 'continueErrorOutput' });
function smsFlow(name, { claim, claimName, finishName, files, runName, email = false, envelope = null, holdOnNoAnswer = false }) {
  const C = claimName;
  // holdOnNoAnswer (reminder and follow-up texts, ARC-4): a Telnyx request that fails goes to After send, which holds the item
  // email: no clear answer from Resend is the same email again under the same key, or held (zella_email_unsure)
  const hold = email || holdOnNoAnswer;
  // Text and email use the same pipeline; only the database functions and the final send box differ.
  const k = email
    ? { is: 'Is an email', prep: 'Prepare email', send: 'Send via Resend', prepFn: 'zella_prepare_email', logFn: 'zella_log_outbound_email', updFn: 'zella_update_outbound_email', field: 'resend' }
    : { is: 'Is a text', prep: 'Prepare text', send: 'Send via Telnyx', prepFn: 'zella_prepare_sms', logFn: 'zella_log_outbound_sms', updFn: 'zella_update_outbound_sms', field: 'telnyx' };
  const sendNode = email
    ? resendNode([2400, -100])
    : { ...node(k.send, 'n8n-nodes-base.httpRequest', 4.2, [2400, -100], {
        method: 'POST', url: 'https://api.telnyx.com/v2/messages', authentication: 'none',
        sendBody: true, specifyBody: 'json', jsonBody: '={{ JSON.stringify($json.telnyx) }}',
        options: { response: { response: { fullResponse: true, neverError: true, responseFormat: 'json' } } },
      }),
        // a request that fails (a timeout: no answer at all) goes to After send too, which holds the item (ARC-4)
        ...(hold ? { onError: 'continueErrorOutput' } : {}) };
  return wf(name, [
    runTrigger(runName),
    claim(C, [240, 200]),
    oneAtATime([360, 200]),
    code('Plan', [480, 200], files.plan),
    ifBool(k.is, [720, 200], '={{ !$json.finish }}'),
    rpcNode(k.prep, [960, 100], k.prepFn, '={{ JSON.stringify($json.prepare) }}', { full: true }),
    code('Decide', [1200, 100], files.decide),
    ifBool('Needs sending', [1440, 100], '={{ !$json.finish }}'),
    rpcNode('Log message', [1680, 0], k.logFn, '={{ JSON.stringify($json.log) }}', { full: true }),
    code('After log', [1920, 0], files.afterLog),
    ifBool('Send for real', [2160, 0], '={{ !$json.finish }}'),
    sendNode,
    code('After send', [2640, -100], files.afterSend),
    // text only: no answer from Telnyx holds the item as 'unknown' through the envelope finish (zella_hold_reminder, zella_hold_followup_task),
    // with no message update (ARC-4); the database raises the alert
    ...(!hold ? [] : [ifBool('Provider answered', [2760, -100], '={{ !$json.hold }}')]),
    rpcNode('Update message', [2880, -100], k.updFn, '={{ JSON.stringify($json.update) }}', { full: true }),
    code('Restore result', [3120, -100], 'sms-restore.js'),
    envelope ? envelopeFinishNode(finishName, [3360, 200], envelope) : finishNode(finishName, [3360, 200]),
    ...(envelope ? [
      codeAll('Check finish', [3600, 200], 'work-finish-check.js', { WORKFLOW: name }),
      ifBool('Finish refused', [3840, 200], '={{ !!$json.alert }}'),
      // the same platform alert Failure Alert raises; a delivery failure never stops the run (the other branches)
      { ...rpcNode('Raise refusal alert', [4080, 100], 'zella_platform_alert', '={{ JSON.stringify($json.alert) }}'),
        retryOnFail: true, maxTries: 3, waitBetweenTries: 5000, onError: 'continueRegularOutput' },
    ] : []),
    ...(email ? mailboxNodes(envelope ? { SKIP_RPC: 'zella_skip_reminder', SKIP_ID: 'p_reminder_id' } : { SKIP_RPC: 'zella_skip_followup_task', SKIP_ID: 'p_task_id' }) : []),
  ], {
    'Run now': { main: [[link(C)]] },
    [C]: { main: [[link(LOOP)]] },
    ...loopTo('Plan'),
    'Plan': { main: [[link(k.is)]] },
    [k.is]: { main: [[link(k.prep)], [link(finishName)]] },
    [k.prep]: { main: [[link('Decide')]] },
    'Decide': { main: [[link('Needs sending')]] },
    'Needs sending': { main: [[link('Log message')], [link(finishName)]] },
    'Log message': { main: [[link('After log')]] },
    'After log': { main: [[link('Send for real')]] },
    'Send for real': { main: [[link(k.send)], [link(finishName)]] },
    [k.send]: { main: hold ? [[link('After send')], [link('After send')]] : [[link('After send')]] },
    ...(!hold ? { 'After send': { main: [[link('Update message')]] } } : {
      'After send': { main: [[link('Provider answered')]] },
      'Provider answered': { main: [[link('Update message')], [link(finishName)]] },
    }),
    'Update message': { main: [[link('Restore result')]] },
    'Restore result': { main: [[link(finishName)]] },
    [finishName]: { main: [[...(envelope ? [link('Check finish')] : []), link(LOOP)]] },   // the finish is read first, then the next item
    ...(envelope ? { 'Check finish': { main: [[link('Finish refused')]] }, 'Finish refused': { main: [[link('Raise refusal alert')], []] } } : {}),
    ...(email ? mailboxConnections({ k: k.send, finishName }) : {}),
  }, email || envelope ? NO_SAVED_RUNS : {});
}

// The completions that take the reminder work envelope (sql/zella_envelope_reminders.sql).
const REMINDER_COMPLETIONS = ['zella_complete_reminder', 'zella_skip_reminder'];
const smsSender = smsFlow('Zella Voice - SMS Sender', {
  // the text sender also holds a reminder whose provider gave no answer (zella_hold_reminder, sql/zella_reminder_unknown.sql)
  runName: 'sms-sender', holdOnNoAnswer: true, claimName: 'Claim reminders', finishName: 'Finish reminder', envelope: [...REMINDER_COMPLETIONS, 'zella_hold_reminder'],
  claim: (n, pos) => rpcNode(n, pos, 'zella_claim_reminders_enveloped', '={{ JSON.stringify({ p_limit: 20 }) }}'),
  files: { plan: 'sms-plan.js', decide: 'sms-decide.js', afterLog: 'sms-after-log.js', afterSend: 'sms-after-send.js' },
});

// Email sender: appointment confirmations and reminders whose channel is email. Same pipeline and the
// same dry-run default (platform setting email_live). The Resend box ships with NO credential, for the
// same reason as the Telnyx box. It claims only email reminders, so it never touches text reminders.
const emailSender = smsFlow('Zella Voice - Email Sender', {
  runName: 'email-sender', email: true, claimName: 'Claim email reminders', finishName: 'Finish reminder', envelope: [...REMINDER_COMPLETIONS, 'zella_email_unsure'],
  claim: (n, pos) => rpcNode(n, pos, 'zella_claim_reminders_enveloped', "={{ JSON.stringify({ p_limit: 20, p_channel: 'email' }) }}"),
  files: { plan: 'email-plan.js', decide: 'email-decide.js', afterLog: 'email-after-log.js', afterSend: 'email-after-send.js' },
});

// Owner emails: daily summaries, weekly reviews and warning or urgent alerts, emailed to the people who
// should get them (the database decides who, honouring each person's email preferences). Same dry-run
// switch and Resend box as the email sender, same rule that the Resend box ships with no credential.
const ownerEmails = wf('Zella Voice - Owner Emails', [
  runTrigger('owner-emails'),
  rpcNode('Claim owner emails', [240, 200], 'zella_claim_owner_emails', '={{ JSON.stringify({ p_limit: 20 }) }}'),
  code('Plan', [480, 200], 'owner-plan.js'),
  ifBool('Needs sending', [720, 200], '={{ !$json.finish }}'),
  rpcNode('Log message', [960, 100], 'zella_log_outbound_email', '={{ JSON.stringify($json.log) }}', { full: true }),
  code('After log', [1200, 100], 'owner-after-log.js'),
  ifBool('Send for real', [1440, 100], '={{ !$json.finish }}'),
  // retired (its claim hands out nothing), kept safe: the logged message's own id is the key, and it is never sent again
  resendNode([1680, 0], "={{ 'owner-email:' + $json.message_id }}"),
  code('After send', [1920, 0], 'owner-after-send.js'),
  ifBool('Provider answered', [2040, 0], '={{ !$json.hold }}'),
  rpcNode('Update message', [2160, 0], 'zella_update_outbound_email', '={{ JSON.stringify($json.update) }}', { full: true }),
  code('Restore result', [2400, 0], 'sms-restore.js'),
  finishNode('Finish notification', [2640, 200]),
], {
  'Run now': { main: [[link('Claim owner emails')]] },
  'Claim owner emails': { main: [[link('Plan')]] },
  'Plan': { main: [[link('Needs sending')]] },
  'Needs sending': { main: [[link('Log message')], [link('Finish notification')]] },
  'Log message': { main: [[link('After log')]] },
  'After log': { main: [[link('Send for real')]] },
  'Send for real': { main: [[link('Send via Resend')], [link('Finish notification')]] },
  'Send via Resend': { main: [[link('After send')], [link('After send')]] },
  'After send': { main: [[link('Provider answered')]] },
  'Provider answered': { main: [[link('Update message')], [link('Finish notification')]] },
  'Update message': { main: [[link('Restore result')]] },
  'Restore result': { main: [[link('Finish notification')]] },
});

export const FOLLOWUP_EMAIL_KINDS = ['no_show_follow_up', 'post_appointment_follow_up', 'quote_follow_up', 'lead_reactivation', 'callback_sms', 'welcome_new_customer', 'feedback_request', 'cancellation_confirmation', 'record_status_update', 'service_due', 'no_response_follow_up', 'reschedule_confirmation', 'booking_follow_up', 'service_completed', 'lead_follow_up', 'lead_final_follow_up', 'cross_sell'];
// Texts also send the quick replies to HELP and waitlist offers (the database queues them).
export const FOLLOWUP_KINDS = [...FOLLOWUP_EMAIL_KINDS, 'reply_confirmed', 'reply_reschedule', 'reply_help', 'reply_after_hours', 'waitlist_offer'];
// Follow-up emails: the same kinds as the follow-up texts, for tasks whose channel is email (a task moves to
// email when the customer cannot be texted but can be emailed). Same dry-run switch and Resend box as the
// other email workflows. Reactivation is marketing and is skipped with a visible reason until unsubscribe exists.
const followupEmails = smsFlow('Zella Voice - Follow-up Emails', {
  runName: 'followup-emails', email: true, claimName: 'Claim follow-up emails', finishName: 'Finish follow-up',
  claim: (n, pos) => rpcNode(n, pos, 'zella_claim_followup_emails', `={{ JSON.stringify({ p_limit: 20, p_kinds: ${JSON.stringify(FOLLOWUP_EMAIL_KINDS)} }) }}`),
  files: { plan: 'email-task-plan.js', decide: 'email-task-decide.js', afterLog: 'email-task-after-log.js', afterSend: 'email-task-after-send.js' },
});

// Follow-up texts: no-show, post-visit, quote and reactivation. Text tasks only, so call tasks are
// never picked up here. (Waitlist offers need reply handling and are not included yet.)
const followupSender = smsFlow('Zella Voice - Follow-up Texts', {
  // a text whose provider gave no answer is held (zella_hold_followup_task, sql/zella_text_unknown.sql)
  runName: 'followup-texts', holdOnNoAnswer: true, claimName: 'Claim follow-ups', finishName: 'Finish follow-up', envelope: ['zella_complete_followup_task', 'zella_skip_followup_task', 'zella_hold_followup_task'],
  claim: (n, pos) => rpcNode(n, pos, 'zella_claim_followup_texts_enveloped', `={{ JSON.stringify({ p_limit: 20, p_kinds: ${JSON.stringify(FOLLOWUP_KINDS)} }) }}`),
  files: { plan: 'sms-task-plan.js', decide: 'sms-task-decide.js', afterLog: 'sms-task-after-log.js', afterSend: 'sms-task-after-send.js' },
});

// Outbound calls: callbacks Zella Voice may place itself (missed call, new lead) and follow-up tasks set to "call".
// Dry-run by default: until calls_live is true and Vapi is set up, nothing is dialled and the item is put back
// for later. The Vapi box ships with NO credential, for the same reason as Telnyx and Resend. The result of a
// call (answered, no answer, voicemail) arrives afterwards from Vapi's end-of-call report.
// A call with no answer from Vapi may be ringing (ARC-4): each one is written down first (Register attempt), looked up by our
// own id when nothing is known (Claim call checks), and never dialled again by itself (sql/zella_send_unknown.sql). The
// lookup box ships with no credential too. Vapi's list carries other calls' words, so no run is kept.
const outboundCalls = wf('Zella Voice - Outbound Calls', [
  runTrigger('outbound-calls'),
  rpcNode('Claim callback calls', [240, 100], 'zella_claim_callback_calls', '={{ JSON.stringify({ p_limit: 10 }) }}'),
  rpcNode('Claim follow-up calls', [240, 300], 'zella_claim_followup_calls', '={{ JSON.stringify({ p_limit: 10 }) }}'),
  oneAtATime([360, 200], ['Claim callback calls', 'Claim follow-up calls']),
  code('Plan', [480, 200], 'call-plan.js'),
  ifBool('Place call', [720, 200], '={{ !!$json.call }}'),
  rpcNode('Register attempt', [960, 0], 'zella_call_attempt_begin', '={{ JSON.stringify({ p_source: $json.source, p_id: $json.id, p_assistant_id: $json.call.assistantId, p_phone_number_id: $json.call.phoneNumberId }) }}', { full: true }),
  code('Add attempt', [1200, 0], 'call-attempt.js'),
  ifBool('Attempt written', [1440, 0], '={{ !!$json.attempt_id }}'),
  { ...node('Start Vapi call', 'n8n-nodes-base.httpRequest', 4.2, [1680, 0], {
    method: 'POST', url: 'https://api.vapi.ai/call', authentication: 'none',
    sendBody: true, specifyBody: 'json', jsonBody: '={{ JSON.stringify($json.call) }}',
    options: { timeout: 60000, response: { response: { fullResponse: true, neverError: true, responseFormat: 'json' } } },
  }), onError: 'continueErrorOutput' },
  code('After call', [1920, 0], 'call-after.js'),
  rpcNode('Record attempt', [2160, 0], 'zella_call_attempt_result', '={{ JSON.stringify($json.record) }}', { full: true }),
  rpcNode('Record call', [960, 300], '', '={{ JSON.stringify($json.record.body) }}',
    { full: true, urlExpr: `={{ '${SUPABASE}/rest/v1/rpc/' + $json.record.rpc }}` }),
  rpcNode('Claim call checks', [240, 600], 'zella_call_attempts_to_check', '={{ JSON.stringify({ p_limit: 10 }) }}'),
  code('Plan check', [480, 600], 'call-check-plan.js'),
  ifBool('Can look up', [720, 600], '={{ !$json.skip }}'),
  { ...node('Look up call', 'n8n-nodes-base.httpRequest', 4.2, [960, 600], {
    method: 'GET', url: '={{ $json.url }}', authentication: 'none',
    options: { timeout: 30000, response: { response: { fullResponse: true, neverError: true, responseFormat: 'json' } } },
  }), onError: 'continueErrorOutput' },
  code('Read check', [1200, 600], 'call-check-read.js'),
  rpcNode('Record check', [1440, 600], 'zella_call_attempt_checked', '={{ JSON.stringify($json.record) }}', { full: true }),
], {
  'Run now': { main: [[link('Claim callback calls'), link('Claim follow-up calls'), link('Claim call checks')]] },
  'Claim callback calls': { main: [[link(LOOP)]] },
  'Claim follow-up calls': { main: [[link(LOOP)]] },
  ...loopTo('Plan'),
  'Plan': { main: [[link('Place call')]] },
  'Place call': { main: [[link('Register attempt')], [link('Record call')]] },
  'Register attempt': { main: [[link('Add attempt')]] },
  'Add attempt': { main: [[link('Attempt written')]] },
  'Attempt written': { main: [[link('Start Vapi call')], [link(LOOP)]] },
  'Start Vapi call': { main: [[link('After call')], [link('After call')]] },
  'After call': { main: [[link('Record attempt')]] },
  'Record attempt': { main: [[link(LOOP)]] },
  'Record call': { main: [[link(LOOP)]] },
  'Claim call checks': { main: [[link('Plan check')]] },
  'Plan check': { main: [[link('Can look up')]] },
  'Can look up': { main: [[link('Look up call')], []] },
  'Look up call': { main: [[link('Read check')], [link('Read check')]] },
  'Read check': { main: [[link('Record check')]] },
}, NO_SAVED_RUNS);

// Call results: Vapi posts an end-of-call report when a call Zella Voice placed ends. Event-driven (runs only then).
// Point the Vapi assistant's server URL at <n8n>/webhook/zella/vapi with the header X-Zella-Secret, and set its
// server messages to end-of-call-report and status-update only, so no other message wakes the workflow.
// status-update creates the call record as the call starts (zella_record_call_status), so a lost report can't erase it.
const callResults = secureVapi(wf('Zella Voice - Call Results', [
  node('Vapi report', 'n8n-nodes-base.webhook', 2, [0, 200], {
    httpMethod: 'POST', path: 'zella/vapi', authentication: 'headerAuth', responseMode: 'onReceived', options: {},
  }, { webhookId: id('webhook:zella-vapi'), credentials: GATEWAY_CRED }),
  code('Plan', [240, 200], 'call-result-plan.js'),
  ifBool('Is a call result', [480, 200], '={{ !!$json.record }}'),
  rpcNode('Record call result', [720, 100], 'zella_record_call_result', '={{ JSON.stringify($json.record) }}', { full: true }),
  ifBool('Is an inbound call', [720, 320], '={{ !!$json.inbound }}'),
  rpcNode('Record inbound call', [960, 320], 'zella_record_inbound_call', '={{ JSON.stringify($json.inbound) }}', { full: true }),
  ifBool('Is a status update', [960, 520], '={{ !!$json.status }}'),
  rpcNode('Record call status', [1200, 520], 'zella_record_call_status', '={{ JSON.stringify($json.status) }}', { full: true }),
  // the call's cost (CST-1), after the record: zella_record_call_cost answers unknown_call before the call row exists
  ifBool('Has a cost', [1200, 200], "={{ !!$('Plan').item.json.cost }}"),
  rpcNode('Record call cost', [1440, 200], 'zella_record_call_cost', "={{ JSON.stringify($('Plan').item.json.cost) }}", { full: true }),
], {
  'Vapi report': { main: [[link('Plan')]] },
  'Plan': { main: [[link('Is a call result')]] },
  'Is a call result': { main: [[link('Record call result')], [link('Is an inbound call')]] },
  'Is an inbound call': { main: [[link('Record inbound call')], [link('Is a status update')]] },
  'Is a status update': { main: [[link('Record call status')], []] },
  'Record call result': { main: [[link('Has a cost')]] },
  'Record inbound call': { main: [[link('Has a cost')]] },
  'Has a cost': { main: [[link('Record call cost')], []] },
}), 'Vapi report', false);

// Knowledge: (1) publish knowledge an owner added or changed, (2) draft answers for questions the assistant could not
// answer (the owner must still approve them). Started by the dispatcher only when something is waiting. The AI box
// ships with NO credential and is skipped unless knowledge_ai_live is true; add the Anthropic key by hand.
const knowledge = wf('Zella Voice - Knowledge', [
  runTrigger('knowledge-sync'),
  rpcNode('Claim knowledge updates', [240, 100], 'zella_claim_knowledge_updates', '={{ JSON.stringify({ p_limit: 20 }) }}'),
  code('Check item', [480, 100], 'knowledge-check.js'),
  ifBool('Has update', [720, 100], '={{ !!$json.record }}'),
  rpcNode('Mark item', [960, 0], 'zella_complete_knowledge_update', '={{ JSON.stringify($json.record) }}', { full: true }),
  rpcNode('Claim questions', [240, 400], 'zella_claim_gap_drafts', '={{ JSON.stringify({ p_limit: 5 }) }}'),
  code('Draft plan', [480, 400], 'knowledge-draft-plan.js'),
  ifBool('Has request', [720, 400], '={{ !!$json.request }}'),
  node('Ask AI', 'n8n-nodes-base.httpRequest', 4.2, [960, 300], {
    method: 'POST', url: 'https://api.anthropic.com/v1/messages', authentication: 'none',
    sendHeaders: true, headerParameters: { parameters: [{ name: 'anthropic-version', value: '2023-06-01' }] },
    sendBody: true, specifyBody: 'json', jsonBody: '={{ JSON.stringify($json.request) }}',
    options: { response: { response: { fullResponse: true, neverError: true, responseFormat: 'json' } } },
  }),
  code('Read draft', [1200, 300], 'knowledge-draft-after.js'),
  ifBool('Has draft', [1440, 300], '={{ !!$json.record }}'),
  rpcNode('Save draft', [1680, 200], 'zella_set_gap_suggestion', '={{ JSON.stringify($json.record) }}', { full: true }),
], {
  'Run now': { main: [[link('Claim knowledge updates'), link('Claim questions')]] },
  'Claim knowledge updates': { main: [[link('Check item')]] },
  'Check item': { main: [[link('Has update')]] },
  'Has update': { main: [[link('Mark item')], []] },
  'Claim questions': { main: [[link('Draft plan')]] },
  'Draft plan': { main: [[link('Has request')]] },
  'Has request': { main: [[link('Ask AI')], []] },
  'Ask AI': { main: [[link('Read draft')]] },
  'Read draft': { main: [[link('Has draft')]] },
  'Has draft': { main: [[link('Save draft')], []] },
});

// Assistant tools: Vapi calls this DURING a call (a server tool) when the assistant cannot answer a question. It logs the
// question for the owner to review (the Knowledge workflow then drafts an answer). It answers Vapi straight away.
// One item per tool call, so several tool calls in one request each get their own answer, matched by toolCallId.
// In Vapi: add a server tool "report_unanswered_question" (parameter: question, text) pointing at
// <n8n>/webhook/zella/vapi-tools with the X-Zella-Secret header. The call must carry the business id (call metadata
// or the assistant variable business_id) only as a hint; a registered number or existing call must establish the business.
const assistantTools = secureVapi(wf('Zella Voice - Assistant Tools', [
  node('Vapi tool call', 'n8n-nodes-base.webhook', 2, [0, 200], {
    httpMethod: 'POST', path: 'zella/vapi-tools', authentication: 'headerAuth', responseMode: 'responseNode', options: {},
  }, { webhookId: id('webhook:zella-vapi-tools'), credentials: GATEWAY_CRED }),
  codeAll('Plan', [240, 200], 'vapi-tool-plan.js'),
  ifBool('Has question', [480, 200], '={{ !!$json.record }}'),
  rpcNode('Find business', [720, 100], 'zella_business_for_number', '={{ JSON.stringify({ ...$json.lookup, p_fallback: null }) }}', { full: true }),
  code('Use business', [960, 100], 'business-apply.js'),
  rpcNode('Log question', [1200, 100], '', '={{ JSON.stringify($json.record) }}', { full: true, urlExpr: `={{ '${SUPABASE}/rest/v1/rpc/' + $json.rpc }}` }),
  ifBool('Valid arguments', [1080, 100], '={{ !$json.invalid }}'),
  code('Build reply', [1440, 100], 'vapi-tool-reply.js'),
  codeAll('Collect replies', [1680, 100], 'brain-tool-collect.js'),
  node('Reply', 'n8n-nodes-base.respondToWebhook', 1.1, [1920, 200], {
    respondWith: 'json', responseBody: '={{ JSON.stringify({ results: Array.isArray($json.results) ? $json.results : [] }) }}', options: { responseCode: 200 },
  }),
], {
  'Vapi tool call': { main: [[link('Plan')]] },
  'Plan': { main: [[link('Has question')]] },
  'Has question': { main: [[link('Find business')], [link('Reply')]] },
  'Find business': { main: [[link('Use business')]] },
  'Use business': { main: [[link('Valid arguments')]] },
  'Valid arguments': { main: [[link('Log question')], [link('Build reply')]] },
  'Log question': { main: [[link('Build reply')]] },
  'Build reply': { main: [[link('Collect replies')]] },
  'Collect replies': { main: [[link('Reply')]] },
}), 'Vapi tool call', true);

// Appointment booking by the phone assistant: Vapi calls this during a call with two tools, check_availability and
// book_appointment (and, for existing bookings, find_my_appointments / reschedule_appointment / cancel_appointment).
// They go through the same gateway as the Receptionist Brain (zella_ai_tool: the caller must confirm before a booking is
// changed, retries return the first answer, every call is logged), limited to these five tools, one answer per tool call.
const BOOKING_TOOLS = 'check_availability,book_appointment,find_my_appointments,reschedule_appointment,cancel_appointment';
const aiBooking = secureVapi(wf('Zella Voice - Appointment Booking', [
  node('Vapi booking tool', 'n8n-nodes-base.webhook', 2, [0, 200], {
    httpMethod: 'POST', path: 'zella/vapi-booking', authentication: 'headerAuth', responseMode: 'responseNode', options: {},
  }, { webhookId: id('webhook:zella-vapi-booking'), credentials: GATEWAY_CRED }),
  codeAll('Plan', [240, 200], 'brain-tool-plan.js', { ONLY_TOOLS: BOOKING_TOOLS }),
  ifBool('Is a booking tool', [480, 200], '={{ !!$json.record }}'),
  rpcNode('Find business', [720, 100], 'zella_business_for_number', '={{ JSON.stringify({ ...$json.lookup, p_fallback: null }) }}', { full: true }),
  code('Use business', [960, 100], 'business-apply.js'),
  rpcNode('Run booking', [1200, 100], 'zella_ai_tool', '={{ JSON.stringify($json.record) }}', { full: true }),
  code('Build reply', [1440, 100], 'brain-tool-reply.js'),
  codeAll('Collect replies', [1680, 100], 'brain-tool-collect.js'),
  node('Reply', 'n8n-nodes-base.respondToWebhook', 1.1, [1920, 200], {
    respondWith: 'json', responseBody: '={{ JSON.stringify({ results: Array.isArray($json.results) ? $json.results : [] }) }}', options: { responseCode: 200 },
  }),
], {
  'Vapi booking tool': { main: [[link('Plan')]] },
  'Plan': { main: [[link('Is a booking tool')]] },
  'Is a booking tool': { main: [[link('Find business')], [link('Reply')]] },
  'Find business': { main: [[link('Use business')]] },
  'Use business': { main: [[link('Run booking')]] },
  'Run booking': { main: [[link('Build reply')]] },
  'Build reply': { main: [[link('Collect replies')]] },
  'Collect replies': { main: [[link('Reply')]] },
}, NO_SAVED_RUNS), 'Vapi booking tool', true);   // runs carry the spoken confirmation code: never saved

// Voice rules: the phone assistant asks "call_rules" during a call (open or closed, take a message, emergency, reach a person).
// Every decision is made by the database (zella_ai_voice); this workflow only passes the question on and the answer back.
// One item per tool call, each answered under its own toolCallId. The voice-rules Supabase function does the same without n8n.
const voiceRules = secureVapi(wf('Zella Voice - Voice Rules', [
  node('Vapi voice tool', 'n8n-nodes-base.webhook', 2, [0, 200], {
    httpMethod: 'POST', path: 'zella/vapi-voice', authentication: 'headerAuth', responseMode: 'responseNode', options: {},
  }, { webhookId: id('webhook:zella-vapi-voice'), credentials: GATEWAY_CRED }),
  codeAll('Plan', [240, 200], 'voice-tool-plan.js'),
  ifBool('Is a voice tool', [480, 200], '={{ !!$json.record }}'),
  rpcNode('Find business', [720, 100], 'zella_business_for_number', '={{ JSON.stringify({ ...$json.lookup, p_fallback: null }) }}', { full: true }),
  code('Use business', [960, 100], 'business-apply.js'),
  rpcNode('Run voice rule', [1200, 100], '', '={{ JSON.stringify($json.record) }}', { full: true, urlExpr: `={{ '${SUPABASE}/rest/v1/rpc/' + $json.rpc }}` }),
  code('Build reply', [1440, 100], 'voice-tool-reply.js'),
  codeAll('Collect replies', [1680, 100], 'brain-tool-collect.js'),
  node('Reply', 'n8n-nodes-base.respondToWebhook', 1.1, [1920, 200], {
    respondWith: 'json', responseBody: '={{ JSON.stringify({ results: Array.isArray($json.results) ? $json.results : [] }) }}', options: { responseCode: 200 },
  }),
], {
  'Vapi voice tool': { main: [[link('Plan')]] },
  'Plan': { main: [[link('Is a voice tool')]] },
  'Is a voice tool': { main: [[link('Find business')], [link('Reply')]] },
  'Find business': { main: [[link('Use business')]] },
  'Use business': { main: [[link('Run voice rule')]] },
  'Run voice rule': { main: [[link('Build reply')]] },
  'Build reply': { main: [[link('Collect replies')]] },
  'Collect replies': { main: [[link('Reply')]] },
}), 'Vapi voice tool', true);

// Inbound email: Resend posts here when a customer replies to an email. The event only names the email, so it is fetched
// from Resend (key added by hand at go-live) and handed to the database, which checks the secret key in the address,
// finds the business and customer, sorts the reply and tells the team. Always answers 200 so Resend does not keep retrying.
const inboundEmail = wf('Zella Voice - Inbound Email', [
  node('Resend inbound', 'n8n-nodes-base.webhook', 2, [0, 200], {
    httpMethod: 'POST', path: 'zella/inbound-email', authentication: 'none', responseMode: 'responseNode', options: { rawBody: true },
  }, { webhookId: id('webhook:zella-inbound-email') }),
  code('Plan', [240, 200], 'inbound-email-plan.js'),
  ifBool('Is an email', [480, 200], '={{ !!$json.fetch }}'),
  node('Fetch email', 'n8n-nodes-base.httpRequest', 4.2, [720, 100], {
    method: 'GET', url: '={{ $json.fetch.url }}', authentication: 'none',
    options: { timeout: 15000, response: { response: { fullResponse: true, neverError: true, responseFormat: 'json' } } },
  }),
  code('Map email', [960, 100], 'inbound-email-map.js'),
  ifBool('Has email', [1200, 100], '={{ !!$json.record }}'),
  rpcNode('Save email', [1440, 0], 'zella_receive_inbound_email_signed', '={{ JSON.stringify($json.record) }}', { full: true }),
  node('Reply', 'n8n-nodes-base.respondToWebhook', 1.1, [1680, 200], {
    respondWith: 'json', responseBody: '={{ JSON.stringify({ ok: true }) }}', options: { responseCode: 200 },
  }),
], {
  'Resend inbound': { main: [[link('Plan')]] },
  'Plan': { main: [[link('Is an email')]] },
  'Is an email': { main: [[link('Fetch email')], [link('Reply')]] },
  'Fetch email': { main: [[link('Map email')]] },
  'Map email': { main: [[link('Has email')]] },
  'Has email': { main: [[link('Save email')], [link('Reply')]] },
  'Save email': { main: [[link('Reply')]] },
});

// Email events: Resend posts here when an email is delivered, bounces or is marked as spam. Event-driven (runs only then).
// Resend cannot send a custom header, so the webhook address carries a secret key (?key=...) and the DATABASE checks it
// against a Vault secret; a wrong key changes nothing. Bad addresses and spam complaints are never emailed again.
const emailEvents = wf('Zella Voice - Email Events', [
  node('Resend event', 'n8n-nodes-base.webhook', 2, [0, 200], {
    httpMethod: 'POST', path: 'zella/resend', authentication: 'none', responseMode: 'responseNode', options: { rawBody: true },
  }, { webhookId: id('webhook:zella-resend') }),
  code('Plan', [240, 200], 'email-event-plan.js'),
  ifBool('Has event', [480, 200], '={{ !!$json.record }}'),
  rpcNode('Record event', [720, 100], 'zella_record_email_event_signed', '={{ JSON.stringify($json.record) }}', { full: true }),
  code('Build reply', [960, 200], 'email-event-reply.js'),
  node('Reply', 'n8n-nodes-base.respondToWebhook', 1.1, [1200, 200], {
    respondWith: 'json', responseBody: '={{ JSON.stringify($json.body) }}', options: { responseCode: '={{ $json.status }}' },
  }),
], {
  'Resend event': { main: [[link('Plan')]] },
  'Plan': { main: [[link('Has event')]] },
  'Has event': { main: [[link('Record event')], [link('Build reply')]] },
  'Record event': { main: [[link('Build reply')]] },
  'Build reply': { main: [[link('Reply')]] },
});

// Require configured signing secrets and a valid URL key before any Resend work.
const secureResend = (workflow, hook, endpoint) => {
  workflow.settings = { ...workflow.settings, saveDataSuccessExecution: 'none', saveDataErrorExecution: 'none', saveManualExecutions: false, saveExecutionProgress: false };
  const next = workflow.connections[hook].main[0];
  workflow.nodes.push(
    code('Read Resend auth', [120, -300], 'resend-auth-read.js', { ENDPOINT: endpoint }),
    rpcNode('Check Resend auth', [360, -300], 'zella_n8n_resend_auth', '={{ JSON.stringify($json.record) }}', { full: true }),
    ifBool('Resend authenticated', [600, -300], "={{ $json.statusCode === 200 && $json.body === 'ok' }}"),
    node('Authenticated request', 'n8n-nodes-base.code', 2, [840, -300], { mode: 'runOnceForEachItem', jsCode: `return { json: $('${hook}').item.json, binary: $('${hook}').item.binary };` }),
    node('Refuse Resend', 'n8n-nodes-base.respondToWebhook', 1.1, [840, -100], { respondWith: 'json', responseBody: '{"error":"Unauthorized"}', options: { responseCode: 401 } }),
  );
  workflow.connections[hook] = { main: [[link('Read Resend auth')]] };
  workflow.connections['Read Resend auth'] = { main: [[link('Check Resend auth')]] };
  workflow.connections['Check Resend auth'] = { main: [[link('Resend authenticated')]] };
  workflow.connections['Resend authenticated'] = { main: [[link('Authenticated request')], [link('Refuse Resend')]] };
  workflow.connections['Authenticated request'] = { main: [next] };
};
secureResend(inboundEmail, 'Resend inbound', 'inbound');
secureResend(emailEvents, 'Resend event', 'events');

// Calendar Sync never keeps its runs in n8n's execution history: the claim RPCs hand it each calendar's refresh token
// (the token exchange happens in this workflow), and a saved execution would store that token in n8n's database.
// Failures are still recorded in Zella Voice (Finish sync / Mark error write them to calendar_sync_queue and calendar_connections).
// Calendar Sync: copies bookings to the business's Google Calendar or Outlook calendar and reads its busy times back into Zella Voice.
// Started by the dispatcher only when a booking change or a refresh is waiting (and calendar_sync_live is true).
// Select the provider Custom Auth credential on both token boxes; client credentials stay in n8n credentials.
const googleToken = (name, pos, tokenExpr) => node(name, 'n8n-nodes-base.httpRequest', 4.2, pos, {
  method: 'POST', url: 'https://oauth2.googleapis.com/token', authentication: 'genericCredentialType', genericAuthType: 'httpCustomAuth',
  sendHeaders: true, headerParameters: { parameters: [{ name: 'Content-Type', value: 'application/x-www-form-urlencoded' }] },
  sendBody: true, contentType: 'form-urlencoded',
  bodyParameters: { parameters: [
    { name: 'grant_type', value: 'refresh_token' },
    { name: 'refresh_token', value: tokenExpr },
  ] },
  options: { response: { response: { fullResponse: true, neverError: true, responseFormat: 'json' } } },
}, { credentials: { httpCustomAuth: { id: '', name: 'Zella Google calendar client' } }, onError: 'continueErrorOutput' });
// Outlook / Microsoft 365 through Microsoft Graph: the same flow with Microsoft's token box (client id and secret of the
// Zella Voice app registration in Microsoft Entra ID, stored in a Custom Auth credential like Google's).
const microsoftToken = (name, pos, tokenExpr) => node(name, 'n8n-nodes-base.httpRequest', 4.2, pos, {
  method: 'POST', url: 'https://login.microsoftonline.com/common/oauth2/v2.0/token', authentication: 'genericCredentialType', genericAuthType: 'httpCustomAuth',
  sendHeaders: true, headerParameters: { parameters: [{ name: 'Content-Type', value: 'application/x-www-form-urlencoded' }] },
  sendBody: true, contentType: 'form-urlencoded',
  bodyParameters: { parameters: [
    { name: 'grant_type', value: 'refresh_token' },
    { name: 'refresh_token', value: tokenExpr },
    { name: 'scope', value: 'offline_access Calendars.ReadWrite' },
  ] },
  options: { response: { response: { fullResponse: true, neverError: true, responseFormat: 'json' } } },
}, { credentials: { httpCustomAuth: { id: '', name: 'Zella Microsoft calendar client' } }, onError: 'continueErrorOutput' });
const googleAuthHeader = { sendHeaders: true, headerParameters: { parameters: [{ name: 'Authorization', value: '=Bearer {{ $json.body.access_token }}' }] } };
// after a step in between (the D-120 check), the access token is read from the token step itself
const tokenOkAuthHeader = { sendHeaders: true, headerParameters: { parameters: [{ name: 'Authorization', value: "=Bearer {{ $('Token ok').item.json.body.access_token }}" }] } };
// a change or delete of a verified event applies only to the version verified (D-120; CodeAnt on #605)
const verifiedAuthHeader = { sendHeaders: true, headerParameters: { parameters: [{ name: 'Authorization', value: "=Bearer {{ $('Token ok').item.json.body.access_token }}" },
  { name: 'If-Match', value: "={{ $('Verify event').item.json.etag }}" }] } };
const calendarSync = wf('Zella Voice - Calendar Sync', [
  runTrigger('calendar-sync'),
  rpcNode('Claim sync items', [240, 100], 'zella_claim_calendar_sync', '={{ JSON.stringify({ p_limit: 10 }) }}'),
  code('Plan sync', [480, 100], 'calendar-sync-plan.js'),
  ifBool('Needs Google', [720, 100], '={{ $json.needs_google }}'),
  ifBool('Is Outlook', [840, 0], "={{ $('Plan sync').item.json.provider === 'outlook' }}"),
  googleToken('Get Google token', [960, 0], "={{ $('Plan sync').item.json.token_form.refresh_token }}"),
  microsoftToken('Get Microsoft token', [960, -120], "={{ $('Plan sync').item.json.token_form.refresh_token }}"),
  ...tokenKeepNodes(TOKEN_KEEP.sync, [1200, -640]),
  ifBool('Token ok', [1200, 0], '={{ !!$json.body && !!$json.body.access_token }}'),
  // D-120: a stored event is read back from the connected calendar and verified before it is changed or deleted
  ifBool('Needs verify', [1320, -60], "={{ !!$('Plan sync').item.json.verify_url }}"),
  node('Get stored event', 'n8n-nodes-base.httpRequest', 4.2, [1380, -200], {
    method: 'GET', url: "={{ $('Plan sync').item.json.verify_url }}", authentication: 'none', ...tokenOkAuthHeader,
    options: { response: { response: { fullResponse: true, neverError: true, responseFormat: 'json' } } },
  }, { onError: 'continueRegularOutput' }),
  code('Verify event', [1420, -320], 'calendar-sync-verify.js'),
  ifBool('Verified', [1430, -440], "={{ $json.verify === 'ok' }}"),
  ifBool('Is delete', [1440, -60], "={{ $('Plan sync').item.json.google.method === 'DELETE' }}"),
  ifBool('Needs lookup', [1500, -200], "={{ !!$('Plan sync').item.json.lookup_url }}"),
  node('Find existing event', 'n8n-nodes-base.httpRequest', 4.2, [1560, -300], {
    method: 'GET', url: "={{ $('Plan sync').item.json.lookup_url }}", authentication: 'none',
    ...googleAuthHeader,
    options: { response: { response: { fullResponse: true, neverError: true, responseFormat: 'json' } } },
  }, { onError: 'continueRegularOutput' }),
  code('Resolve event', [1680, -300], 'calendar-sync-resolve.js'),
  ifBool('Lookup succeeded', [1740, -400], '={{ !!$json.google }}'),
  // a found event is patched at the version the lookup read (If-Match); a create has no precondition (CodeAnt on #605)
  ifBool('Reconciled is update', [1770, -360], "={{ $json.google.method === 'PATCH' }}"),
  node('Reconciled update', 'n8n-nodes-base.httpRequest', 4.2, [1800, -420], {
    method: 'PATCH', url: '={{ $json.google.url }}', authentication: 'none',
    sendHeaders: true, headerParameters: { parameters: [{ name: 'Authorization', value: "=Bearer {{ $('Token ok').item.json.body.access_token }}" },
      { name: 'If-Match', value: '={{ $json.google.etag }}' }] },
    sendBody: true, specifyBody: 'json', jsonBody: '={{ JSON.stringify($json.google.body) }}',
    options: { response: { response: { fullResponse: true, neverError: true, responseFormat: 'json' } } },
  }),
  node('Reconciled call', 'n8n-nodes-base.httpRequest', 4.2, [1800, -300], {
    method: '={{ $json.google.method }}', url: '={{ $json.google.url }}', authentication: 'none',
    sendHeaders: true, headerParameters: { parameters: [{ name: 'Authorization', value: "=Bearer {{ $('Token ok').item.json.body.access_token }}" }] },
    sendBody: true, specifyBody: 'json', jsonBody: '={{ JSON.stringify($json.google.body) }}',
    options: { response: { response: { fullResponse: true, neverError: true, responseFormat: 'json' } } },
  }),
  node('Google call', 'n8n-nodes-base.httpRequest', 4.2, [1680, -140], {
    method: "={{ $('Plan sync').item.json.google.method }}", url: "={{ $('Plan sync').item.json.google.url }}", authentication: 'none',
    ...verifiedAuthHeader,
    sendBody: true, specifyBody: 'json',
    jsonBody: "={{ JSON.stringify($('Plan sync').item.json.google.body) }}",
    options: { response: { response: { fullResponse: true, neverError: true, responseFormat: 'json' } } },
  }),
  node('Google delete', 'n8n-nodes-base.httpRequest', 4.2, [1680, 20], {
    method: 'DELETE', url: "={{ $('Plan sync').item.json.google.url }}", authentication: 'none', ...verifiedAuthHeader,
    options: { response: { response: { fullResponse: true, neverError: true, responseFormat: 'json' } } },
  }),
  code('Read result', [1680, 100], 'calendar-sync-after.js'),
  ifBool('Has result', [1920, 100], '={{ !!$json.record }}'),
  rpcNode('Finish sync', [2160, 0], 'zella_finish_calendar_sync', '={{ JSON.stringify($json.record) }}', { full: true }),
  rpcNode('Claim refreshes', [240, 500], 'zella_claim_calendar_pulls', '={{ JSON.stringify({ p_limit: 10 }) }}'),
  code('Plan pull', [480, 500], 'calendar-pull-plan.js'),
  ifBool('Pull is Outlook', [600, 500], "={{ $json.provider === 'outlook' }}"),
  googleToken('Get pull token', [720, 500], "={{ $('Plan pull').item.json.token_form ? $('Plan pull').item.json.token_form.refresh_token : '' }}"),
  microsoftToken('Get Microsoft pull token', [720, 380], "={{ $('Plan pull').item.json.token_form ? $('Plan pull').item.json.token_form.refresh_token : '' }}"),
  ...tokenKeepNodes(TOKEN_KEEP.pull, [960, 240]),
  ifBool('Pull token ok', [960, 500], '={{ !!$json.body && !!$json.body.access_token }}'),
  node('Pull page', 'n8n-nodes-base.code', 2, [1080, 400], { mode: 'runOnceForEachItem', jsCode: `if ($json.next_url) return { json: { ...$json, url: $json.next_url } };
return { json: { url: $('Plan pull').item.json.url, access_token: $json.body.access_token, pages: [], seen: [] } };` }),
  node('List events', 'n8n-nodes-base.httpRequest', 4.2, [1200, 400], {
    method: 'GET', url: "={{ $json.url }}", authentication: 'none',
    sendHeaders: true, headerParameters: { parameters: [{ name: 'Authorization', value: '=Bearer {{ $json.access_token }}' },
      { name: 'Prefer', value: "={{ $('Plan pull').item.json.prefer || 'return=representation' }}" }] },
    options: { response: { response: { fullResponse: true, neverError: true, responseFormat: 'json' } } },
  }),
  code('Map busy', [1440, 500], 'calendar-pull-map.js'),
  ifBool('More pages', [1560, 500], '={{ !!$json.next_url }}'),
  ifBool('Has events', [1680, 500], '={{ !!$json.events }}'),
  rpcNode('Replace busy times', [1920, 400], 'zella_replace_calendar_busy', '={{ JSON.stringify($json.events) }}', { full: true }),
  ifBool('Has error', [1920, 620], '={{ !!$json.error }}'),
  rpcNode('Mark error', [2160, 620], 'zella_calendar_mark_error', '={{ JSON.stringify($json.error) }}', { full: true }),
], {
  'Run now': { main: [[link('Claim sync items'), link('Claim refreshes')]] },
  'Claim sync items': { main: [[link('Plan sync')]] },
  'Plan sync': { main: [[link('Needs Google')]] },
  'Needs Google': { main: [[link('Is Outlook')], [link('Read result')]] },
  'Is Outlook': { main: [[link('Get Microsoft token')], [link('Get Google token')]] },
  'Get Google token': { main: [[link('New sync token'), link('Token ok')], [link('Token ok')]] },
  'Get Microsoft token': { main: [[link('New sync token'), link('Token ok')], [link('Token ok')]] },
  ...tokenKeepConnections(TOKEN_KEEP.sync),
  'Token ok': { main: [[link('Needs verify')], [link('Read result')]] },
  'Needs verify': { main: [[link('Get stored event')], [link('Is delete')]] },
  'Get stored event': { main: [[link('Verify event')]] },
  'Verify event': { main: [[link('Verified')]] },
  'Verified': { main: [[link('Is delete')], [link('Read result')]] },
  'Is delete': { main: [[link('Google delete')], [link('Needs lookup')]] },
  'Needs lookup': { main: [[link('Find existing event')], [link('Google call')]] },
  'Find existing event': { main: [[link('Resolve event')]] },
  'Resolve event': { main: [[link('Lookup succeeded')]] },
  'Lookup succeeded': { main: [[link('Reconciled is update')], [link('Read result')]] },
  'Reconciled is update': { main: [[link('Reconciled update')], [link('Reconciled call')]] },
  'Reconciled update': { main: [[link('Read result')]] },
  'Reconciled call': { main: [[link('Read result')]] },
  'Google delete': { main: [[link('Read result')]] },
  'Google call': { main: [[link('Read result')]] },
  'Read result': { main: [[link('Has result')]] },
  'Has result': { main: [[link('Finish sync')], []] },
  'Claim refreshes': { main: [[link('Plan pull')]] },
  'Plan pull': { main: [[link('Pull is Outlook')]] },
  'Pull is Outlook': { main: [[link('Get Microsoft pull token')], [link('Get pull token')]] },
  'Get pull token': { main: [[link('New pull token'), link('Pull token ok')], [link('Pull token ok')]] },
  'Get Microsoft pull token': { main: [[link('New pull token'), link('Pull token ok')], [link('Pull token ok')]] },
  ...tokenKeepConnections(TOKEN_KEEP.pull),
  'Pull token ok': { main: [[link('Pull page')], [link('Map busy')]] },
  'Pull page': { main: [[link('List events')]] },
  'List events': { main: [[link('Map busy')]] },
  'Map busy': { main: [[link('More pages')]] },
  'More pages': { main: [[link('Pull page')], [link('Has events')]] },
  'Has events': { main: [[link('Replace busy times')], [link('Has error')]] },
  'Has error': { main: [[link('Mark error')], []] },
}, NO_SAVED_RUNS);


// ------------------------------------------------------------------ Connection Tests
// Every few hours (when provider_checks_live is true) the dispatcher wakes this workflow. It makes one cheap read-only call to
// each provider (Telnyx, Vapi, Resend, Anthropic) and records only whether it worked. The four boxes ship with NO credential, for
// the same reason as the sender boxes: add each provider's key by hand when going live.
// headers: plain, non secret headers the call needs beside the key (Anthropic's API version).
const checkBox = (name, position, url, headers) => node(name, 'n8n-nodes-base.httpRequest', 4.2, position, {
  method: 'GET', url, authentication: 'none',
  ...(headers ? { sendHeaders: true, headerParameters: { parameters: headers } } : {}),
  options: { timeout: 10000, response: { response: { fullResponse: true, neverError: true, responseFormat: 'json' } } },
});
const connectionTests = wf('Zella Voice - Connection Tests', [
  runTrigger('connection-tests'),
  rpcNode('Claim checks', [240, 200], 'zella_claim_provider_checks', '={{ JSON.stringify({ p_limit: 5 }) }}'),
  code('Plan', [480, 200], 'provider-check-plan.js'),
  ifBool('Is Telnyx', [720, 200], "={{ $json.provider === 'telnyx' }}"),
  checkBox('Check Telnyx', [960, 60], 'https://api.telnyx.com/v2/balance'),
  ifBool('Is Vapi', [960, 300], "={{ $json.provider === 'vapi' }}"),
  checkBox('Check Vapi', [1200, 200], 'https://api.vapi.ai/assistant?limit=1'),
  ifBool('Is Resend', [1200, 420], "={{ $json.provider === 'resend' }}"),
  checkBox('Check Resend', [1440, 340], 'https://api.resend.com/domains'),
  ifBool('Is Anthropic', [1440, 540], "={{ $json.provider === 'anthropic' }}"),
  // the n8n credential "Anthropic" (x-api-key) is added by hand when going live, like the others
  checkBox('Check Anthropic', [1680, 460], 'https://api.anthropic.com/v1/models?limit=1', [{ name: 'anthropic-version', value: '2023-06-01' }]),
  code('Read result', [1920, 200], 'provider-check-after.js'),
  ifBool('Has result', [2160, 200], '={{ !!$json.record }}'),
  rpcNode('Record check', [2400, 200], 'zella_record_provider_check', '={{ JSON.stringify($json.record) }}', { full: true }),
], {
  'Run now': { main: [[link('Claim checks')]] },
  'Claim checks': { main: [[link('Plan')]] },
  'Plan': { main: [[link('Is Telnyx')]] },
  'Is Telnyx': { main: [[link('Check Telnyx')], [link('Is Vapi')]] },
  'Is Vapi': { main: [[link('Check Vapi')], [link('Is Resend')]] },
  'Is Resend': { main: [[link('Check Resend')], [link('Is Anthropic')]] },
  'Is Anthropic': { main: [[link('Check Anthropic')], []] },
  'Check Telnyx': { main: [[link('Read result')]] },
  'Check Vapi': { main: [[link('Read result')]] },
  'Check Resend': { main: [[link('Read result')]] },
  'Check Anthropic': { main: [[link('Read result')]] },
  'Read result': { main: [[link('Has result')]] },
  'Has result': { main: [[link('Record check')], []] },
});


// ------------------------------------------------------------------ Meta (Facebook, Instagram, WhatsApp)
// Supabase decides everything (signature check, leads, messages, comments, retries, connection health: sql/zella_meta.sql).
// n8n only (1) answers Meta's webhook, (2) fetches a lead's details from Meta, (3) sends replies, (4) checks the connection.
// The page token is read from the database for each call and is never stored in a workflow. Set these workflows to
// "do not save successful executions" so the token does not stay in the execution history.
const graphGet = (name, position, urlExpr, authExpr) => node(name, 'n8n-nodes-base.httpRequest', 4.2, position, {
  method: 'GET', url: urlExpr, authentication: 'none', sendHeaders: true,
  headerParameters: { parameters: [{ name: 'Authorization', value: authExpr }] },
  options: { timeout: 15000, response: { response: { fullResponse: true, neverError: true, responseFormat: 'json' } } },
});
const tokenRpc = (position) => rpcNode('Get token', position, 'zella_meta_token', '={{ JSON.stringify({ p_page_id: $json.page_id }) }}', { full: true });

const metaWebhook = wf('Zella Voice - Meta Webhook', [
  node('Meta set-up check', 'n8n-nodes-base.webhook', 2, [0, 80], {
    httpMethod: 'GET', path: 'zella/meta', authentication: 'none', responseMode: 'responseNode', options: {},
  }, { webhookId: id('webhook:zella-meta-get') }),
  code('Check', [240, 80], 'meta-verify-plan.js'),
  rpcNode('Verify word', [480, 80], 'zella_meta_verify_token', '={{ JSON.stringify($json.record) }}', { full: true }),
  code('Answer check', [720, 80], 'meta-verify-after.js'),
  ifBool('Word is right', [960, 80], '={{ $json.ok }}'),
  node('Send challenge', 'n8n-nodes-base.respondToWebhook', 1.1, [1200, 0], { respondWith: 'text', responseBody: '={{ $json.challenge }}', options: { responseCode: 200 } }),
  node('Refuse check', 'n8n-nodes-base.respondToWebhook', 1.1, [1200, 160], { respondWith: 'text', responseBody: 'forbidden', options: { responseCode: 403 } }),
  node('Meta events', 'n8n-nodes-base.webhook', 2, [0, 400], {
    httpMethod: 'POST', path: 'zella/meta', authentication: 'none', responseMode: 'responseNode', options: { rawBody: true },
  }, { webhookId: id('webhook:zella-meta-post') }),
  node('Prepare', 'n8n-nodes-base.code', 2, [240, 400], { mode: 'runOnceForAllItems', jsCode: loadCode('meta-receive-plan.js') }),
  rpcNode('Save events', [480, 400], 'zella_meta_receive', '={{ JSON.stringify($json.record) }}', { full: true }),
  code('Answer', [720, 400], 'meta-receive-after.js'),
  node('Reply', 'n8n-nodes-base.respondToWebhook', 1.1, [960, 400], { respondWith: 'json', responseBody: '={{ JSON.stringify($json.body) }}', options: { responseCode: '={{ $json.code }}' } }),
], {
  'Meta set-up check': { main: [[link('Check')]] },
  'Check': { main: [[link('Verify word')]] },
  'Verify word': { main: [[link('Answer check')]] },
  'Answer check': { main: [[link('Word is right')]] },
  'Word is right': { main: [[link('Send challenge')], [link('Refuse check')]] },
  'Meta events': { main: [[link('Prepare')]] },
  'Prepare': { main: [[link('Save events')]] },
  'Save events': { main: [[link('Answer')]] },
  'Answer': { main: [[link('Reply')]] },
});

const metaLeads = wf('Zella Voice - Meta Leads', [
  runTrigger('meta-leads'),
  rpcNode('Claim leads', [240, 200], 'zella_meta_claim_leads', '={{ JSON.stringify({ p_limit: 10 }) }}'),
  code('Plan', [480, 200], 'meta-lead-plan.js'),
  ifBool('Is a lead', [720, 200], '={{ !$json.skip }}'),
  tokenRpc([960, 100]),
  code('Build request', [1200, 100], 'meta-lead-request.js'),
  ifBool('Can fetch', [1440, 100], '={{ !$json.fail }}'),
  graphGet('Fetch lead', [1680, 0], '={{ $json.url }}', '={{ $json.auth }}'),
  code('Read result', [1920, 200], 'meta-lead-after.js'),
  ifBool('Can save', [2160, 200], '={{ !!$json.save }}'),
  rpcNode('Save lead', [2400, 100], 'zella_meta_capture_lead', '={{ JSON.stringify($json.save) }}', { full: true }),
  rpcNode('Record failure', [2400, 320], 'zella_meta_fail_event', '={{ JSON.stringify($json.fail) }}', { full: true }),
], {
  'Run now': { main: [[link('Claim leads')]] },
  'Claim leads': { main: [[link('Plan')]] },
  'Plan': { main: [[link('Is a lead')]] },
  'Is a lead': { main: [[link('Get token')], []] },
  'Get token': { main: [[link('Build request')]] },
  'Build request': { main: [[link('Can fetch')]] },
  'Can fetch': { main: [[link('Fetch lead')], [link('Read result')]] },
  'Fetch lead': { main: [[link('Read result')]] },
  'Read result': { main: [[link('Can save')]] },
  'Can save': { main: [[link('Save lead')], [link('Record failure')]] },
}, { saveDataSuccessExecution: 'none', saveDataErrorExecution: 'none' });

const metaSender = wf('Zella Voice - Meta Sender', [
  runTrigger('meta-sender'),
  rpcNode('Claim replies', [240, 200], 'zella_meta_claim_outbox', '={{ JSON.stringify({ p_limit: 10 }) }}'),
  oneAtATime([360, 200]),
  code('Plan', [480, 200], 'meta-send-plan.js'),
  ifBool('Is a reply', [720, 200], '={{ !$json.skip }}'),
  node('Get token', 'n8n-nodes-base.httpRequest', 4.2, [960, 100], {
    // the token for this claimed reply only while it is still being sent, its customer was not erased (D-232,
    // sql/zella_erase_customer_everything.sql) and did not opt out (sql/zella_opt_out_at_send.sql, which cancels it)
    method: 'POST', url: `${SUPABASE}/rest/v1/rpc/zella_meta_send_token`, authentication: 'genericCredentialType', genericAuthType: 'httpCustomAuth',
    sendBody: true, specifyBody: 'json', jsonBody: '={{ JSON.stringify({ p_id: $json.id }) }}',
    options: { response: { response: { fullResponse: true, neverError: true, responseFormat: 'json' } } },
  }, { credentials: SUPABASE_CRED }),
  code('Build request', [1200, 100], 'meta-send-request.js'),
  ifBool('Can send', [1440, 100], '={{ !$json.fail }}'),
  // no answer or a server error: the reply is held, never sent again by itself (ARC-4, zella_meta_send_unknown)
  { ...node('Send reply', 'n8n-nodes-base.httpRequest', 4.2, [1680, 0], {
    method: 'POST', url: '={{ $json.url }}', authentication: 'none', sendHeaders: true,
    headerParameters: { parameters: [{ name: 'Authorization', value: '={{ $json.auth }}' }] },
    sendBody: true, specifyBody: 'json', jsonBody: '={{ JSON.stringify($json.body) }}',
    options: { timeout: 15000, response: { response: { fullResponse: true, neverError: true, responseFormat: 'json' } } },
  }), onError: 'continueErrorOutput' },
  code('Read result', [1920, 200], 'meta-send-after.js'),
  ifBool('Provider answered', [2040, 200], '={{ !$json.hold }}'),
  rpcNode('Hold reply', [2160, 400], 'zella_meta_send_unknown', '={{ JSON.stringify($json.hold) }}', { full: true }),
  rpcNode('Record send', [2160, 200], 'zella_meta_record_send', '={{ JSON.stringify($json.record) }}', { full: true }),
], {
  'Run now': { main: [[link('Claim replies')]] },
  'Claim replies': { main: [[link(LOOP)]] },
  ...loopTo('Plan'),
  'Plan': { main: [[link('Is a reply')]] },
  'Is a reply': { main: [[link('Get token')], [link(LOOP)]] },
  'Get token': { main: [[link('Build request')]] },
  'Build request': { main: [[link('Can send')]] },
  'Can send': { main: [[link('Send reply')], [link('Read result')]] },
  'Send reply': { main: [[link('Read result')], [link('Read result')]] },
  'Read result': { main: [[link('Provider answered')]] },
  'Provider answered': { main: [[link('Record send')], [link('Hold reply')]] },
  'Record send': { main: [[link(LOOP)]] },
  'Hold reply': { main: [[link(LOOP)]] },
}, { saveDataSuccessExecution: 'none', saveDataErrorExecution: 'none' });

const metaHealth = wf('Zella Voice - Meta Health', [
  runTrigger('meta-health'),
  rpcNode('Claim checks', [240, 200], 'zella_meta_claim_checks', '={{ JSON.stringify({ p_limit: 10 }) }}'),
  code('Plan', [480, 200], 'meta-health-plan.js'),
  ifBool('Is a check', [720, 200], '={{ !$json.skip }}'),
  tokenRpc([960, 100]),
  code('Build request', [1200, 100], 'meta-health-request.js'),
  ifBool('Can check', [1440, 100], '={{ !$json.fail }}'),
  graphGet('Check connection', [1680, 0], '={{ $json.url }}', '={{ $json.auth }}'),
  code('Read result', [1920, 200], 'meta-health-after.js'),
  rpcNode('Record check', [2160, 200], 'zella_meta_record_check', '={{ JSON.stringify($json.record) }}', { full: true }),
  ifBool('Has WhatsApp', [2400, 200], "={{ $('Read result').item.json.templates }}"),
  graphGet('Get templates', [2640, 100], "={{ '" + META_GRAPH.url + "' + $('Build request').item.json.waba_id + '/message_templates?fields=name,language,status,category,components&limit=100' }}", "={{ $('Build request').item.json.auth }}"),
  code('Map templates', [2880, 100], 'meta-templates-map.js'),
  ifBool('Has templates', [3120, 100], '={{ !!$json.record }}'),
  rpcNode('Record templates', [3360, 100], 'zella_meta_record_templates', '={{ JSON.stringify($json.record) }}', { full: true }),
], {
  'Run now': { main: [[link('Claim checks')]] },
  'Claim checks': { main: [[link('Plan')]] },
  'Plan': { main: [[link('Is a check')]] },
  'Is a check': { main: [[link('Get token')], []] },
  'Get token': { main: [[link('Build request')]] },
  'Build request': { main: [[link('Can check')]] },
  'Can check': { main: [[link('Check connection')], [link('Read result')]] },
  'Check connection': { main: [[link('Read result')]] },
  'Read result': { main: [[link('Record check')]] },
  'Record check': { main: [[link('Has WhatsApp')]] },
  'Has WhatsApp': { main: [[link('Get templates')], []] },
  'Get templates': { main: [[link('Map templates')]] },
  'Map templates': { main: [[link('Has templates')]] },
  'Has templates': { main: [[link('Record templates')], []] },
}, { saveDataSuccessExecution: 'none', saveDataErrorExecution: 'none' });

// Receptionist Brain: the webhook for every tool the phone assistant uses during a call (14 tools behind zella_ai_tool).
// One item per tool call, so several tool calls in one request each get their own answer, matched by toolCallId.
// Until phase 3 moves live-call tools to a Supabase function, this is the endpoint brain_tools_url points at.
const brainTools = secureVapi(wf('Zella Voice - Receptionist Brain Tools', [
  node('Vapi brain tool', 'n8n-nodes-base.webhook', 2, [0, 200], {
    httpMethod: 'POST', path: 'zella/vapi-brain', authentication: 'headerAuth', responseMode: 'responseNode', options: {},
  }, { webhookId: '9439095a-ccca-43a3-bc4b-5a5c07862415', credentials: GATEWAY_CRED }),
  codeAll('Plan', [240, 200], 'brain-tool-plan.js'),
  ifBool('Is a brain tool', [480, 200], '={{ !!$json.record }}'),
  rpcNode('Find business', [720, 100], 'zella_business_for_number', '={{ JSON.stringify({ ...$json.lookup, p_fallback: null }) }}', { full: true }),
  code('Use business', [960, 100], 'business-apply.js'),
  rpcNode('Run tool', [1200, 100], 'zella_ai_tool', '={{ JSON.stringify($json.record) }}', { full: true }),
  code('Build reply', [1440, 100], 'brain-tool-reply.js'),
  codeAll('Collect replies', [1680, 100], 'brain-tool-collect.js'),
  node('Reply', 'n8n-nodes-base.respondToWebhook', 1.1, [1920, 200], {
    respondWith: 'json', responseBody: '={{ JSON.stringify({ results: Array.isArray($json.results) ? $json.results : [] }) }}', options: { responseCode: 200 },
  }),
], {
  'Vapi brain tool': { main: [[link('Plan')]] },
  'Plan': { main: [[link('Is a brain tool')]] },
  'Is a brain tool': { main: [[link('Find business')], [link('Reply')]] },
  'Find business': { main: [[link('Use business')]] },
  'Use business': { main: [[link('Run tool')]] },
  'Run tool': { main: [[link('Build reply')]] },
  'Build reply': { main: [[link('Collect replies')]] },
  'Collect replies': { main: [[link('Reply')]] },
}, NO_SAVED_RUNS), 'Vapi brain tool', true);   // runs carry the spoken confirmation code: never saved
writeFileSync(join(out, 'zella-brain-tools.json'), JSON.stringify(brainTools, null, 2) + '\n');

// Call Reconciliation: for calls whose end-of-call report never arrived, ask the provider for its record of the call and
// let the database complete it (zella_reconcile_call). Started by the dispatcher only when such calls exist; off until
// call_reconcile_live is true. The "Fetch Vapi call" box ships with NO credential: add the Vapi private key by hand.
const callReconcile = wf('Zella Voice - Call Reconciliation', [
  runTrigger('call-reconcile'),
  rpcNode('Claim calls', [240, 200], 'zella_calls_to_reconcile', '={{ JSON.stringify({ p_limit: 10 }) }}'),
  code('Plan', [480, 200], 'reconcile-plan.js'),
  ifBool('Can fetch', [720, 200], '={{ !$json.skip }}'),
  node('Fetch Vapi call', 'n8n-nodes-base.httpRequest', 4.2, [960, 100], {
    method: 'GET', url: '={{ $json.url }}', authentication: 'none',
    options: { response: { response: { fullResponse: true, neverError: true, responseFormat: 'json' } } },
  }),
  code('Read call', [1200, 100], 'reconcile-read.js'),
  rpcNode('Record call', [1440, 100], 'zella_reconcile_call', '={{ JSON.stringify($json.record) }}', { full: true }),
], {
  'Run now': { main: [[link('Claim calls')]] },
  'Claim calls': { main: [[link('Plan')]] },
  'Plan': { main: [[link('Can fetch')]] },
  'Can fetch': { main: [[link('Fetch Vapi call')], []] },
  'Fetch Vapi call': { main: [[link('Read call')]] },
  'Read call': { main: [[link('Record call')]] },
});
writeFileSync(join(out, 'zella-call-reconciliation.json'), JSON.stringify(callReconcile, null, 2) + '\n');

writeFileSync(join(out, 'zella-event-gateway.json'), JSON.stringify(gateway, null, 2) + '\n');
writeFileSync(join(out, 'zella-event-router.json'), JSON.stringify(router, null, 2) + '\n');

// Website crawler: reads only the pages the owner approved (and the sitemap of an approved site), then hands what it
// found to the database, which keeps it as DRAFT knowledge for the owner to review. Started by the dispatcher only
// when a page or sitemap is due. Off until the platform setting website_crawl_live is true.
const websiteCrawler = wf('Zella Voice - Website Crawler', [
  runTrigger('website-crawl'),
  rpcNode('Claim work', [240, 200], 'zella_website_claim', '={{ JSON.stringify({ p_limit: 6 }) }}'),
  code('Plan', [480, 200], 'website-plan.js'),
  ifBool('Safe to read', [720, 200], '={{ !$json.skip }}'),
  // the page is read by the website-fetch edge function: it resolves the name and refuses private and metadata
  // addresses before it connects (security audit 18 Nov 2026, M9); n8n never fetches the owner's address itself
  node('Fetch page', 'n8n-nodes-base.httpRequest', 4.2, [960, 100], {
    method: 'POST', url: `${SUPABASE}/functions/v1/website-fetch`, authentication: 'genericCredentialType', genericAuthType: 'httpCustomAuth',
    sendBody: true, specifyBody: 'json', jsonBody: '={{ JSON.stringify({ url: $json.url, host: $json.host }) }}',
    options: { timeout: 20000, response: { response: { neverError: true, responseFormat: 'json' } } },
  }, { credentials: SUPABASE_CRED, onError: 'continueRegularOutput' }),
  code('Parse', [1200, 100], 'website-parse.js'),
  ifBool('Is sitemap', [1440, 100], "={{ $json.mode === 'discover' }}"),
  rpcNode('Record sitemap', [1680, 0], 'zella_website_record_discovery', '={{ JSON.stringify($json.rpc) }}', { full: true }),
  rpcNode('Record page', [1680, 220], 'zella_website_record_page', '={{ JSON.stringify($json.rpc) }}', { full: true }),
], {
  'Run now': { main: [[link('Claim work')]] },
  'Claim work': { main: [[link('Plan')]] },
  'Plan': { main: [[link('Safe to read')]] },
  'Safe to read': { main: [[link('Fetch page')], []] },
  'Fetch page': { main: [[link('Parse')]] },
  'Parse': { main: [[link('Is sitemap')]] },
  'Is sitemap': { main: [[link('Record sitemap')], [link('Record page')]] },
});


// Failure alert: n8n runs this whenever another Zella Voice workflow fails (every workflow names it as its error workflow).
// It raises one platform alert in the database (deduped per workflow and step). No customer data is copied.
const failureAlert = wf('Zella Voice - Failure Alert', [
  node('A workflow failed', 'n8n-nodes-base.errorTrigger', 1, [0, 200], {}),
  code('Describe failure', [240, 200], 'failure-alert.js'),
  { ...rpcNode('Raise alert', [480, 200], 'zella_platform_alert', '={{ JSON.stringify($json.alert) }}'),
    retryOnFail: true, maxTries: 3, waitBetweenTries: 5000, onError: 'continueErrorOutput' },
  node('Alert delivery failed', 'n8n-nodes-base.stopAndError', 1, [720, 300], {
    errorType: 'errorMessage', errorMessage: 'workflow_alert_delivery_failed: platform alert delivery exhausted retries',
  }),
], {
  'A workflow failed': { main: [[link('Describe failure')]] },
  'Describe failure': { main: [[link('Raise alert')]] },
  'Raise alert': { main: [[], [link('Alert delivery failed')]] },
});

failureAlert.id = FAILURE_WORKFLOW_ID;
failureAlert.settings = { ...failureAlert.settings, ...NO_SAVED_RUNS };
delete failureAlert.settings.errorWorkflow;

// Admin alerts: one plain-text digest email to the active Zella Voice admins with the platform alerts that are waiting
// (offers ending soon, limits reached, unusual claims, offers that could not go live, failed jobs, provider problems).
// The database hands out alerts only when email_live is on and a sender address is set. The Resend box ships with
// NO credential, like the other email workflows: add the Resend key by hand at go-live. A failed send is put back
// for the next run, up to 3 tries.
const adminAlerts = wf('Zella Voice - Admin Alerts', [
  runTrigger('admin-alerts'),
  rpcNode('Claim alerts', [240, 200], 'zella_claim_admin_alert_email', '={{ JSON.stringify({ p_limit: 25 }) }}'),
  code('Plan', [480, 200], 'admin-alerts-plan.js'),
  ifBool('Anything to send', [720, 200], '={{ !$json.skip }}'),
  ifBool('Send for real', [960, 100], '={{ !$json.finish }}'),
  // the digest and its key are frozen first (sql/zella_email_same_key.sql); one handed back is taken as it was
  rpcNode('Start send', [1040, -100], 'zella_admin_alert_email_begin', '={{ JSON.stringify({ p_ids: $json.ids, p_request: $json.resend, p_id: $json.send_id || null }) }}', { full: true }),
  code('Read start', [1100, -200], 'admin-alerts-start.js'),
  ifBool('May send', [1160, -100], '={{ !$json.finish }}'),
  resendNode([1200, 0]),
  code('After send', [1440, 0], 'admin-alerts-after-send.js'),
  finishNode('Report back', [1680, 200]),
], {
  'Run now': { main: [[link('Claim alerts')]] },
  'Claim alerts': { main: [[link('Plan')]] },
  'Plan': { main: [[link('Anything to send')]] },
  'Anything to send': { main: [[link('Send for real')], []] },
  'Send for real': { main: [[link('Start send')], [link('Report back')]] },
  'Start send': { main: [[link('Read start')]] },
  'Read start': { main: [[link('May send')]] },
  'May send': { main: [[link('Send via Resend')], [link('Report back')]] },
  'Send via Resend': { main: [[link('After send')], [link('After send')]] },
  'After send': { main: [[link('Report back')]] },
});

// Staff texts: urgent notifications texted to team members who switched this on for themselves. The database decides who
// and enforces a limit of 5 per business per hour; nothing is claimed until sms_live is true. Same Telnyx box rule: no credential.
const staffTexts = wf('Zella Voice - Staff Texts', [
  runTrigger('staff-sms'),
  rpcNode('Claim staff texts', [240, 200], 'zella_claim_staff_sms', '={{ JSON.stringify({ p_limit: 10 }) }}'),
  code('Plan', [480, 200], 'staff-sms-plan.js'),
  ifBool('Is a text', [720, 200], '={{ !$json.skip }}'),
  // no answer goes to After send too, which marks the text unknown, never failed (ARC-4)
  { ...node('Send via Telnyx', 'n8n-nodes-base.httpRequest', 4.2, [960, 100], {
    method: 'POST', url: 'https://api.telnyx.com/v2/messages', authentication: 'none',
    sendBody: true, specifyBody: 'json', jsonBody: '={{ JSON.stringify($json.telnyx) }}',
    options: { response: { response: { fullResponse: true, neverError: true, responseFormat: 'json' } } },
  }), onError: 'continueErrorOutput' },
  code('After send', [1200, 100], 'staff-sms-after.js'),
  ifBool('Provider answered', [1320, 100], '={{ !$json.hold }}'),
  rpcNode('Hold text', [1440, 300], 'zella_hold_staff_text', '={{ JSON.stringify($json.hold) }}', { full: true }),
  ifBool('Rate limited', [1440, 100], '={{ !!$json.retry }}'),
  rpcNode('Send later', [1680, 0], 'zella_staff_text_rate_limited', '={{ JSON.stringify($json.retry) }}', { full: true }),
  rpcNode('Update message', [1680, 160], 'zella_update_outbound_sms', '={{ JSON.stringify($json.update) }}', { full: true }),
], {
  'Run now': { main: [[link('Claim staff texts')]] },
  'Claim staff texts': { main: [[link('Plan')]] },
  'Plan': { main: [[link('Is a text')]] },
  'Is a text': { main: [[link('Send via Telnyx')], []] },
  'Send via Telnyx': { main: [[link('After send')], [link('After send')]] },
  'After send': { main: [[link('Provider answered')]] },
  'Provider answered': { main: [[link('Rate limited')], [link('Hold text')]] },
  'Rate limited': { main: [[link('Send later')], [link('Update message')]] },
});

// Message Sender: the texts and emails a person types in Messages, and the AI's own texts (sql/zella_typed_sends.sql). They wait as rows of
// their conversation; the database hands out what is due, checks each one last right before its provider, and writes what came of it. Texts
// go through Telnyx, emails through the same Resend and mailbox boxes as the other email workflows. Every send box ships with no credential.
const messageSender = (() => {
  const FINISH = 'Finish message';
  const boxes = mailboxNodes({}).map((n) => (n.name === 'Read start' ? code('Read start', n.position, 'typed-start.js') : n));
  return wf('Zella Voice - Message Sender', [
    runTrigger('message-sender'),
    rpcNode('Claim messages', [240, 200], 'zella_typed_claim', '={{ JSON.stringify({ p_limit: 10 }) }}'),
    oneAtATime([360, 200]),
    code('Plan', [480, 200], 'typed-plan.js'),
    ifBool('Is a message', [720, 200], '={{ !!$json.claim }}'),
    rpcNode('Last check', [960, 100], 'zella_typed_begin', '={{ JSON.stringify($json.claim) }}', { full: true }),
    code('After log', [1200, 100], 'typed-read.js'),   // the name the shared mailbox steps read
    ifBool('Send for real', [1440, 100], '={{ !$json.finish }}'),
    ifBool('Is a text', [1680, 0], "={{ $json.channel === 'sms' }}"),
    { ...node('Send via Telnyx', 'n8n-nodes-base.httpRequest', 4.2, [1920, 300], {
      method: 'POST', url: 'https://api.telnyx.com/v2/messages', authentication: 'none',
      sendBody: true, specifyBody: 'json', jsonBody: '={{ JSON.stringify($json.telnyx) }}',
      options: { response: { response: { fullResponse: true, neverError: true, responseFormat: 'json' } } },
    }), onError: 'continueErrorOutput' },
    code('After text', [2160, 300], 'typed-text-after.js'),
    ...boxes,
    resendNode([2640, 340]),
    code('After send', [3480, 0], 'typed-email-after.js'),
    // its claim makes a repeat harmless, and a result that isn't written would leave the message unknown
    { ...rpcNode(FINISH, [3720, 200], 'zella_typed_finish', '={{ JSON.stringify($json.finish) }}', { full: true }), retryOnFail: true, maxTries: 3, waitBetweenTries: 2000 },
  ], {
    'Run now': { main: [[link('Claim messages')]] },
    'Claim messages': { main: [[link(LOOP)]] },
    ...loopTo('Plan'),
    'Plan': { main: [[link('Is a message')]] },
    'Is a message': { main: [[link('Last check')], [link(LOOP)]] },
    'Last check': { main: [[link('After log')]] },
    'After log': { main: [[link('Send for real')]] },
    ...mailboxConnections({ k: 'Send via Resend', finishName: FINISH }),
    'Send for real': { main: [[link('Is a text')], [link(FINISH)]] },
    'Is a text': { main: [[link('Send via Telnyx')], [link('Is mailbox')]] },
    'Send via Telnyx': { main: [[link('After text')], [link('After text')]] },
    'After text': { main: [[link(FINISH)]] },
    'Send via Resend': { main: [[link('After send')], [link('After send')]] },
    'After send': { main: [[link(FINISH)]] },
    [FINISH]: { main: [[link(LOOP)]] },
  }, NO_SAVED_RUNS);
})();

// Spam Response: follow-up for spam incidents the database already detected, scored, saved and (for calls) screened.
// Routes each one by severity, checks repeat offenders, asks the AI only about ambiguous texts/emails the business
// allowed it for, and hands the result back to zella_spam_finish_work, which re-checks everything and applies only
// the approved policy (notifications, a temporary restriction for a sender the team confirmed twice, a platform alert).
// Nothing here can block a caller or answer a call: that never waits for n8n. Off until spam_workflow_live is true;
// the AI box ships with NO credential and is only reached when spam_ai_live is true and a business opted in.
const spamResponse = wf('Zella Voice - Spam Response', [
  runTrigger('spam-response'),
  rpcNode('Claim work', [240, 200], 'zella_spam_claim_work', '={{ JSON.stringify({ p_limit: 20 }) }}'),
  code('Evaluate severity', [480, 200], 'spam-severity.js'),
  ifBool('Has work', [720, 200], "={{ $json.kind === 'incident' || $json.kind === 'report' }}"),
  ifBool('Is a report', [960, 200], "={{ $json.kind === 'report' }}"),
  code('Build report', [1200, 0], 'spam-report.js'),
  rpcNode('Save report', [1440, 0], 'zella_spam_save_report', '={{ JSON.stringify($json.body) }}', { full: true }),
  ifBool('Needs follow-up', [1200, 300], "={{ $json.route === 'alert' || $json.route === 'investigate' }}"),
  rpcNode('Log event', [1440, 500], 'zella_spam_finish_work', '={{ JSON.stringify($json.finish) }}', { full: true }),
  code('Check repeat offender', [1440, 200], 'spam-investigate.js'),
  ifBool('Needs AI', [1680, 200], '={{ !!$json.ai_request }}'),
  node('Ask AI', 'n8n-nodes-base.httpRequest', 4.2, [1920, 100], {
    method: 'POST', url: 'https://api.anthropic.com/v1/messages', authentication: 'none',
    sendHeaders: true, headerParameters: { parameters: [{ name: 'anthropic-version', value: '2023-06-01' }] },
    sendBody: true, specifyBody: 'json', jsonBody: '={{ JSON.stringify($json.ai_request) }}',
    options: { response: { response: { fullResponse: true, neverError: true, responseFormat: 'json' } } },
  }),
  code('Read AI', [2160, 100], 'spam-ai-read.js'),
  rpcNode('Apply approved policy', [2400, 300], 'zella_spam_finish_work', '={{ JSON.stringify($json.finish) }}', { full: true }),
], {
  'Run now': { main: [[link('Claim work')]] },
  'Claim work': { main: [[link('Evaluate severity')]] },
  'Evaluate severity': { main: [[link('Has work')]] },
  'Has work': { main: [[link('Is a report')], []] },
  'Is a report': { main: [[link('Build report')], [link('Needs follow-up')]] },
  'Build report': { main: [[link('Save report')]] },
  'Needs follow-up': { main: [[link('Check repeat offender')], [link('Log event')]] },
  'Check repeat offender': { main: [[link('Needs AI')]] },
  'Needs AI': { main: [[link('Ask AI')], [link('Apply approved policy')]] },
  'Ask AI': { main: [[link('Read AI')]] },
  'Read AI': { main: [[link('Apply approved policy')]] },
});
writeFileSync(join(out, 'zella-spam-response.json'), JSON.stringify(spamResponse, null, 2) + '\n');

// Review replies: (1) read each connected Google Business Profile location's reviews every hour, the safety net (the owner
// decided new reviews are picked up when they arrive, through Google's review notifications: decided, not built), from
// the newest back only until reviews already read, at most 4 pages of 50 a fetch (a regular fetch that stops early
// carries on at once), (2) AI rewrites of
// the standard reply draft (only when review_ai_live is on), (3) post the replies an owner approved. Started by the
// dispatcher only when something is waiting (nothing is claimed until reviews_live / review_ai_live are on).
// Google (D-87, D-90; sql/zella_google_profile_sign_in.sql): each business's OWN Google sign-in, never a shared Zella
// Voice login. For the one fetch or post it holds, the worker asks the database for that business's refresh token
// (zella_google_profile_credentials), exchanges it for an access token with Zella Voice's own Google client (Custom Auth
// credential "Zella Voice Google profile client": client_id and client_secret in the body), and sends that token in the
// Google box's header; the Google boxes ship with NO credential. A refused sign-in (invalid_grant at the token
// exchange, or a 401 from the Business Profile API with that fresh token, including the review read again just before posting) is reported
// (zella_google_profile_refused, with the sign-in the token is from), which stops further claims and asks the owner to reconnect; a claimed reply is
// given back with its attempt returned (zella_review_post_release), and a reply Google answered with a 401 is recorded as the attempt it was. Because a token passes through these runs, the workflow keeps no execution data.
// The AI box ships with no credential either (Anthropic key).
const googleBox = (name, pos, method, urlExpr, extra = {}) => node(name, 'n8n-nodes-base.httpRequest', 4.2, pos, {
  method, url: urlExpr, authentication: 'none',
  sendHeaders: true, headerParameters: { parameters: [{ name: 'Authorization', value: '=Bearer {{ $json.access_token }}' }] }, ...extra,
  options: { response: { response: { fullResponse: true, neverError: true, responseFormat: 'json' } } },
});
const profileToken = (name, pos, planToken) => node(name, 'n8n-nodes-base.httpRequest', 4.2, pos, {
  method: 'POST', url: 'https://oauth2.googleapis.com/token', authentication: 'genericCredentialType', genericAuthType: 'httpCustomAuth',
  sendHeaders: true, headerParameters: { parameters: [{ name: 'Content-Type', value: 'application/x-www-form-urlencoded' }] },
  sendBody: true, contentType: 'form-urlencoded',
  bodyParameters: { parameters: [
    { name: 'grant_type', value: 'refresh_token' },
    { name: 'refresh_token', value: `={{ $('${planToken}').item.json.token_form.refresh_token }}` },
  ] },
  options: { timeout: 15000, response: { response: { fullResponse: true, neverError: true, responseFormat: 'json' } } },
}, { credentials: { httpCustomAuth: { id: '', name: 'Zella Voice Google profile client' } }, onError: 'continueErrorOutput' });
// the key, the token and the checks between them, for one branch (fetch or post)
const profileSignIn = (label, plan, y) => [
  { ...rpcNode(`Get ${label} key`, [840, y], 'zella_google_profile_credentials', '={{ JSON.stringify({ p_business_id: $json.business_id, p_claim: $json.claim }) }}', { full: true }),
    onError: 'continueRegularOutput' },
  code(`Plan ${label} token`, [960, y], 'review-token-plan.js', { PLAN: plan }),
  ifBool(`${label[0].toUpperCase() + label.slice(1)} key ok`, [1080, y], '={{ !$json.key_fail }}'),
  profileToken(`Get ${label} token`, [1200, y], `Plan ${label} token`),
  code(`Read ${label} token`, [1320, y], 'review-token-read.js', { PLAN: plan }),
  ifBool(`${label[0].toUpperCase() + label.slice(1)} token ok`, [1440, y], '={{ !$json.token_fail }}'),
  ifBool(`${label[0].toUpperCase() + label.slice(1)} sign-in refused`, [1560, y + 120], "={{ $json.token_fail === 'sign_in' }}"),
  // with the token that was refused: one renewed meanwhile makes the refusal say nothing (sql/zella_google_profile_token_kept.sql)
  rpcNode(`Report ${label} refused`, [1680, y + 120], 'zella_google_profile_token_refused', `={{ JSON.stringify({ p_business_id: $json.business_id, p_sign_in: $('Plan ${label} token').item.json.sign_in, p_sent: $('Plan ${label} token').item.json.token_form.refresh_token }) }}`, { full: true }),
];
// a renewed sign-in is kept before the fetch or the post goes on, in a branch above it. Short limits, so the worst fetch still
// fits its run: the old token goes on working and the next run brings another new one, so one lost save costs nothing
const profileKeep = (label, y) => tokenKeepNodes(TOKEN_KEEP[label], [1200, y]).map((n) => (n.name === `Save ${label} token` ? { ...withLimit(n, 10000), maxTries: 2, waitBetweenTries: 1000 }
  : n.name === `Raise ${label} token alert` ? { ...withLimit(n, 10000), retryOnFail: false } : n));
// a 401 from the Business Profile API: the owner's access was withdrawn after the token was minted (CodeAnt on #270)
const profileUnauthorized = (label, ifName, y) => [
  ifBool(ifName, [1800, y], '={{ $json.statusCode === 401 }}'),
  rpcNode(`Report ${label} unauthorized`, [1920, y + 120], 'zella_google_profile_refused',
    `={{ JSON.stringify({ p_business_id: $('Plan ${label}').item.json.business_id, p_reason: 'unauthorized', p_sign_in: $('Plan ${label} token').item.json.sign_in }) }}`, { full: true }),
];
// the fetch branch's calls, each with its own limit (seconds), and the locations a claim takes: the worst FETCH BRANCH
// (every call at its limit, 4 pages each) is FETCH_LIMIT * (key + token + 4 * page + save) = 2 * (10 + 15 + 60 + 10) =
// 190 s of the run's 300 s, or 252 s when Google renews both sign-ins and neither the save nor its alert is answered (31 s
// each); it runs first, so what it read is saved (backend review of #270). This covers the fetch branch only. The draft and post branches run after it and can meet the 300 s cap; the post path is safe there: a reply
// cut off before the final check is an unsent claim, claimed again after 15 minutes; one past the final check is never
// claimed again and is failed after 15 minutes for the owner to check on Google, so no reply is ever posted twice (ARC-4)
const FETCH_LIMIT = 2;
const withLimit = (n, ms) => ({ ...n, parameters: { ...n.parameters, options: { ...n.parameters.options, timeout: ms } } });
const reviewReplies = wf('Zella Voice - Review Replies', [
  runTrigger('review-replies'),
  rpcNode('Claim locations', [240, 0], 'zella_review_claim_fetch', `={{ JSON.stringify({ p_limit: ${FETCH_LIMIT} }) }}`),
  code('Plan fetch', [480, 0], 'review-fetch-plan.js'),
  ifBool('Can fetch', [720, 0], '={{ !$json.skip }}'),
  ...profileSignIn('fetch', 'Plan fetch', -100).map((n) => (n.name === 'Get fetch key' ? withLimit(n, 10000) : n)),
  ...profileKeep('fetch', -340),
  // page by page (CodeAnt on #270): the first page from the plan, with the access token just read; each next one from
  // "Read reviews", up to 4 a fetch (review-fetch-read.js), as Calendar Sync's "Pull page" does
  node('Reviews page', 'n8n-nodes-base.code', 2, [1560, -160], { mode: 'runOnceForEachItem', jsCode: `if ($json.next_url) return { json: { ...$json, url: $json.next_url } };
return { json: { claim: $('Plan fetch').item.json.claim, url: $('Plan fetch').item.json.url, access_token: $json.access_token, pages: 0, items: [],
  seen: $('Plan fetch').item.json.start_token ? [$('Plan fetch').item.json.start_token] : [] } };` }),
  // a page that times out or fails goes on as a failed fetch (review-fetch-read.js), never a run cut short with nothing saved
  { ...withLimit(googleBox('Get Google reviews', [1680, -100], 'GET', '={{ $json.url }}'), 15000), onError: 'continueRegularOutput' },
  ...profileUnauthorized('fetch', 'Reviews unauthorized', -100),
  code('Read reviews', [1920, -100], 'review-fetch-read.js'),
  ifBool('More reviews', [2040, -160], '={{ !!$json.next_url }}'),
  // only for the claim this fetch was made under, for the location it was made for (CodeAnt nitpick on #267); only reviews
  // that name that location (tenant review of #270)
  withLimit(rpcNode('Save reviews', [2160, -100], 'zella_review_ingest_for', '={{ JSON.stringify($json.record) }}', { full: true }), 10000),
  rpcNode('Claim drafts', [240, 300], 'zella_review_claim_ai', '={{ JSON.stringify({ p_limit: 5 }) }}'),
  code('Draft plan', [480, 300], 'review-draft-plan.js'),
  ifBool('Has request', [720, 300], '={{ !!$json.request }}'),
  node('Ask AI', 'n8n-nodes-base.httpRequest', 4.2, [960, 200], {
    method: 'POST', url: 'https://api.anthropic.com/v1/messages', authentication: 'none',
    sendHeaders: true, headerParameters: { parameters: [{ name: 'anthropic-version', value: '2023-06-01' }] },
    sendBody: true, specifyBody: 'json', jsonBody: '={{ JSON.stringify($json.request) }}',
    options: { response: { response: { fullResponse: true, neverError: true, responseFormat: 'json' } } },
  }),
  code('Read draft', [1200, 200], 'review-draft-read.js'),
  rpcNode('Save draft', [1440, 200], 'zella_review_save_ai_draft', '={{ JSON.stringify($json.record) }}', { full: true }),
  rpcNode('Claim replies', [240, 600], 'zella_review_claim_posts', '={{ JSON.stringify({ p_limit: 10 }) }}'),
  code('Plan post', [480, 600], 'review-post-plan.js'),
  ifBool('Can post', [720, 600], '={{ !$json.skip }}'),
  ...profileSignIn('post', 'Plan post', 600),
  ...profileKeep('post', 330),
  // the claim goes back with its attempt returned: nothing was sent to Google (also when the refusal was stale)
  rpcNode('Release reply', [1920, 720], 'zella_review_post_release', "={{ JSON.stringify({ p_review_id: $('Plan post').item.json.review_id, p_claim: $('Plan post').item.json.claim }) }}", { full: true }),
  // Google's token endpoint would not give an access token (not a refused sign-in): nothing was sent, so the attempt is
  // recorded as failed for this claim (retried, failed after 5 with the owners told), never left in "posting" to be
  // claimed again every 15 minutes; the result call needs the final check and would refuse it (CodeAnt on #270)
  rpcNode('Record not sent', [1800, 840], 'zella_review_post_not_sent', "={{ JSON.stringify({ p_review_id: $('Plan post').item.json.review_id, p_claim: $('Plan post').item.json.claim, p_stage: 'token', p_status_code: Number.isInteger($('Get post token').item.json.statusCode) ? $('Get post token').item.json.statusCode : null }) }}", { full: true }),
  // the database would not give the key (a missing Vault secret, an error each time): the attempt counts too, so a key
  // that never comes ends after 5 with the owners told, never given back to be claimed again every minute (backend
  // review of #270)
  rpcNode('Record no key', [1200, 840], 'zella_review_post_not_sent', "={{ JSON.stringify({ p_review_id: $('Plan post').item.json.review_id, p_claim: $('Plan post').item.json.claim, p_stage: 'key', p_status_code: Number.isInteger($('Get post key').item.json.statusCode) ? $('Get post key').item.json.statusCode : null }) }}", { full: true }),
  // the dispatch boundary (ARC-4, D-90): the database's last word just before Google, for this claim and the sign-in the
  // access token is from (a token minted before a reconnect and relink never posts). Only its go posts; a refused check
  // has already put the reply back to approved, and a failed one leaves an unsent claim that times out
  // the review read again just before the final check, with the same token (owner P3 on #270): one that already has a
  // reply is not posted; one that can't be read is not posted this time (a reply made in the seconds before our post
  // can still be posted over: Google has no conditional post)
  { ...withLimit(googleBox('Get review on Google', [1500, 420], 'GET', "={{ $('Plan post').item.json.review_url }}",
      { headerParameters: { parameters: [{ name: 'Authorization', value: "=Bearer {{ $('Read post token').item.json.access_token }}" }] } }), 15000),
    onError: 'continueRegularOutput' },
  code('Check review', [1520, 440], 'review-check-read.js'),
  ifBool('Review clear', [1540, 460], "={{ $json.state === 'clear' }}"),
  ifBool('Review replied', [1560, 800], "={{ $json.state === 'replied' }}"),
  rpcNode('Record found reply', [1680, 760], 'zella_review_post_found_reply', "={{ JSON.stringify({ p_review_id: $('Plan post').item.json.review_id, p_claim: $('Plan post').item.json.claim, p_name: $json.name, p_existing_reply: $json.existing_reply }) }}", { full: true }),
  // a 401 when the review is read again, with the access token just minted: a refused sign-in, as for every other
  // Business Profile 401 (reported "unauthorized", the owner asked to connect again), and the claim given back with its
  // attempt returned: nothing was sent (CodeAnt on #270)
  ifBool('Review unauthorized', [1600, 900], '={{ $json.status === 401 }}'),
  rpcNode('Report review unauthorized', [1680, 960], 'zella_google_profile_refused', "={{ JSON.stringify({ p_business_id: $('Plan post').item.json.business_id, p_reason: 'unauthorized', p_sign_in: $('Plan post token').item.json.sign_in }) }}", { full: true }),
  rpcNode('Record review not read', [1680, 880], 'zella_review_post_not_sent', "={{ JSON.stringify({ p_review_id: $('Plan post').item.json.review_id, p_claim: $('Plan post').item.json.claim, p_stage: 'review', p_status_code: $json.status }) }}", { full: true }),
  rpcNode('Final check', [1560, 480], 'zella_review_post_begin', "={{ JSON.stringify({ p_review_id: $('Plan post').item.json.review_id, p_claim: $('Plan post').item.json.claim, p_sign_in: $('Plan post token').item.json.sign_in }) }}", { full: true }),
  ifBool('Final check ok', [1620, 540], '={{ $json.statusCode === 200 && $json.body?.go === true }}'),
  // no answer is recorded as no answer (a timeout never stops the run with the other replies in it): the next try reads
  // the review on Google first, so a reply that did go out is found there and recorded as posted, never posted twice
  { ...googleBox('Post reply on Google', [1680, 600], 'PUT', "={{ $('Plan post').item.json.url }}",
    { sendBody: true, specifyBody: 'json', jsonBody: "={{ JSON.stringify($('Plan post').item.json.body) }}",
      headerParameters: { parameters: [{ name: 'Authorization', value: "=Bearer {{ $('Read post token').item.json.access_token }}" }] } }), onError: 'continueErrorOutput' },
  ...profileUnauthorized('post', 'Reply unauthorized', 600),
  code('Read result', [1920, 600], 'review-post-read.js'),
  rpcNode('Save result', [2160, 600], 'zella_review_post_result_for', '={{ JSON.stringify($json.record) }}', { full: true }),
], {
  'Run now': { main: [[link('Claim locations'), link('Claim drafts'), link('Claim replies')]] },
  'Claim locations': { main: [[link('Plan fetch')]] },
  'Plan fetch': { main: [[link('Can fetch')]] },
  'Can fetch': { main: [[link('Get fetch key')], []] },
  'Get fetch key': { main: [[link('Plan fetch token')]] },
  'Plan fetch token': { main: [[link('Fetch key ok')]] },
  'Fetch key ok': { main: [[link('Get fetch token')], [link('Read reviews')]] },
  'Get fetch token': { main: [[link('New fetch token'), link('Read fetch token')], [link('Read fetch token')]] },
  ...tokenKeepConnections(TOKEN_KEEP.fetch),
  'Read fetch token': { main: [[link('Fetch token ok')]] },
  'Fetch token ok': { main: [[link('Reviews page')], [link('Fetch sign-in refused')]] },
  'Reviews page': { main: [[link('Get Google reviews')]] },
  'Fetch sign-in refused': { main: [[link('Report fetch refused')], [link('Read reviews')]] },
  'Get Google reviews': { main: [[link('Reviews unauthorized')]] },
  'Reviews unauthorized': { main: [[link('Report fetch unauthorized')], [link('Read reviews')]] },
  'Read reviews': { main: [[link('More reviews')]] },
  'More reviews': { main: [[link('Reviews page')], [link('Save reviews')]] },
  'Claim drafts': { main: [[link('Draft plan')]] },
  'Draft plan': { main: [[link('Has request')]] },
  'Has request': { main: [[link('Ask AI')], []] },
  'Ask AI': { main: [[link('Read draft')]] },
  'Read draft': { main: [[link('Save draft')]] },
  'Claim replies': { main: [[link('Plan post')]] },
  'Plan post': { main: [[link('Can post')]] },
  'Can post': { main: [[link('Get post key')], []] },
  'Get post key': { main: [[link('Plan post token')]] },
  'Plan post token': { main: [[link('Post key ok')]] },
  'Post key ok': { main: [[link('Get post token')], [link('Record no key')]] },
  'Get post token': { main: [[link('New post token'), link('Read post token')], [link('Read post token')]] },
  ...tokenKeepConnections(TOKEN_KEEP.post),
  'Read post token': { main: [[link('Post token ok')]] },
  'Post token ok': { main: [[link('Get review on Google')], [link('Post sign-in refused')]] },
  'Get review on Google': { main: [[link('Check review')]] },
  'Check review': { main: [[link('Review clear')]] },
  'Review clear': { main: [[link('Final check')], [link('Review replied')]] },
  'Review replied': { main: [[link('Record found reply')], [link('Review unauthorized')]] },
  'Review unauthorized': { main: [[link('Report review unauthorized')], [link('Record review not read')]] },
  'Report review unauthorized': { main: [[link('Release reply')]] },
  'Final check': { main: [[link('Final check ok')]] },
  'Final check ok': { main: [[link('Post reply on Google')], []] },
  'Post sign-in refused': { main: [[link('Report post refused')], [link('Record not sent')]] },
  'Report post refused': { main: [[link('Release reply')]] },
  'Post reply on Google': { main: [[link('Reply unauthorized')], [link('Read result')]] },
  'Reply unauthorized': { main: [[link('Report post unauthorized'), link('Read result')], [link('Read result')]] },
  'Read result': { main: [[link('Save result')]] },
}, NO_SAVED_RUNS);
writeFileSync(join(out, 'zella-review-replies.json'), JSON.stringify(reviewReplies, null, 2) + '\n');

// ------------------------------------------------------------------ AI Text Replies (two way AI texting, D-313, D-314)
// Woken by the database the moment a customer's text is queued (zella_kick_ai_text_replies, sql/zella_ai_texting.sql),
// with a once a minute safety net; its own queue, apart from reminders. It claims up to 10 texts, asks the AI once,
// calls at most one booking tool through the database (bound to the text's business and number), asks once more with
// the result, and reports. The database decides everything and sends the text through the same path as a typed reply;
// while ai_texting_live or sms_live is off the claim records a dry run and nothing is texted. The two AI boxes ship
// with no credential (add the Anthropic key by hand, header x-api-key), as the review replies.
const askAI = (name, pos) => node(name, 'n8n-nodes-base.httpRequest', 4.2, pos, {
  method: 'POST', url: 'https://api.anthropic.com/v1/messages', authentication: 'none',
  sendHeaders: true, headerParameters: { parameters: [{ name: 'anthropic-version', value: '2023-06-01' }] },
  sendBody: true, specifyBody: 'json', jsonBody: '={{ JSON.stringify($json.request) }}',
  options: { response: { response: { fullResponse: true, neverError: true, responseFormat: 'json' } } },
});
const aiTextReplies = wf('Zella Voice - AI Text Replies', [
  runTrigger('ai-text-replies'),
  // one text per run: its 4 minute lease covers the AI (60 s), a tool (30 s) and the AI again (60 s); the database
  // starts one run per waiting text (zella_dispatch_ai_text_replies, CodeAnt on #851)
  rpcNode('Claim texts', [240, 200], 'zella_ai_text_claim', '={{ JSON.stringify({ p_limit: 1 }) }}'),
  codeAll('Split texts', [480, 200], 'ai-text-split.js'),
  code('Plan reply', [720, 200], 'ai-text-plan.js'),
  ifBool('Has request', [960, 200], '={{ !!$json.request }}'),
  askAI('Ask AI', [1200, 100]),
  code('Read answer', [1440, 100], 'ai-text-read.js'),
  ifBool('Needs tool', [1680, 100], '={{ !!$json.toolCall }}'),
  rpcNode('Use tool', [1920, 0], 'zella_ai_text_tool', '={{ JSON.stringify($json.toolCall) }}', { full: true }),
  code('Plan final', [2160, 0], 'ai-text-followup.js'),
  askAI('Ask AI again', [2400, 0]),
  code('Read final', [2640, 0], 'ai-text-read.js', { FINAL: 'true' }),
  rpcNode('Report', [2880, 200], 'zella_ai_text_report', '={{ JSON.stringify($json.report) }}', { full: true }),
], {
  'Run now': { main: [[link('Claim texts')]] },
  'Claim texts': { main: [[link('Split texts')]] },
  'Split texts': { main: [[link('Plan reply')]] },
  'Plan reply': { main: [[link('Has request')]] },
  'Has request': { main: [[link('Ask AI')], [link('Report')]] },
  'Ask AI': { main: [[link('Read answer')]] },
  'Read answer': { main: [[link('Needs tool')]] },
  'Needs tool': { main: [[link('Use tool')], [link('Report')]] },
  'Use tool': { main: [[link('Plan final')]] },
  'Plan final': { main: [[link('Ask AI again')]] },
  'Ask AI again': { main: [[link('Read final')]] },
  'Read final': { main: [[link('Report')]] },
}, NO_SAVED_RUNS);
writeFileSync(join(out, 'zella-ai-text-replies.json'), JSON.stringify(aiTextReplies, null, 2) + '\n');

// ------------------------------------------------------------------ Text Suggestions (suggested replies, D-369)
// Woken by the database when the team has to answer a text (zella_kick_text_suggestions, sql/zella_message_suggestions.sql), with a
// once a minute safety net. One text per run: claim, ask the AI once, report. It has no tools and sends nothing: the
// report only saves words a person may send. The AI box ships with no credential, as the text answers.
const textSuggestions = wf('Zella Voice - Text Suggestions', [
  runTrigger('text-suggestions'),
  rpcNode('Claim texts', [240, 200], 'zella_text_suggestion_claim', '={{ JSON.stringify({ p_limit: 1 }) }}'),
  codeAll('Split texts', [480, 200], 'ai-text-split.js'),
  code('Plan suggestion', [720, 200], 'text-suggestion-plan.js'),
  ifBool('Has request', [960, 200], '={{ !!$json.request }}'),
  askAI('Ask AI', [1200, 100]),
  code('Read answer', [1440, 100], 'text-suggestion-read.js'),
  rpcNode('Report', [1680, 200], 'zella_text_suggestion_report', '={{ JSON.stringify($json.report) }}', { full: true }),
], {
  'Run now': { main: [[link('Claim texts')]] },
  'Claim texts': { main: [[link('Split texts')]] },
  'Split texts': { main: [[link('Plan suggestion')]] },
  'Plan suggestion': { main: [[link('Has request')]] },
  'Has request': { main: [[link('Ask AI')], [link('Report')]] },
  'Ask AI': { main: [[link('Read answer')]] },
  'Read answer': { main: [[link('Report')]] },
}, NO_SAVED_RUNS);
writeFileSync(join(out, 'zella-text-suggestions.json'), JSON.stringify(textSuggestions, null, 2) + '\n');

writeFileSync(join(out, 'zella-sms-sender.json'), JSON.stringify(smsSender, null, 2) + '\n');
writeFileSync(join(out, 'zella-email-sender.json'), JSON.stringify(emailSender, null, 2) + '\n');
writeFileSync(join(out, 'zella-owner-emails.json'), JSON.stringify(ownerEmails, null, 2) + '\n');
writeFileSync(join(out, 'zella-followup-emails.json'), JSON.stringify(followupEmails, null, 2) + '\n');
writeFileSync(join(out, 'zella-followup-texts.json'), JSON.stringify(followupSender, null, 2) + '\n');
writeFileSync(join(out, 'zella-outbound-calls.json'), JSON.stringify(outboundCalls, null, 2) + '\n');
writeFileSync(join(out, 'zella-knowledge.json'), JSON.stringify(knowledge, null, 2) + '\n');
writeFileSync(join(out, 'zella-assistant-tools.json'), JSON.stringify(assistantTools, null, 2) + '\n');
writeFileSync(join(out, 'zella-meta-webhook.json'), JSON.stringify(metaWebhook, null, 2) + '\n');
writeFileSync(join(out, 'zella-meta-leads.json'), JSON.stringify(metaLeads, null, 2) + '\n');
writeFileSync(join(out, 'zella-meta-sender.json'), JSON.stringify(metaSender, null, 2) + '\n');
writeFileSync(join(out, 'zella-meta-health.json'), JSON.stringify(metaHealth, null, 2) + '\n');
writeFileSync(join(out, 'zella-failure-alert.json'), JSON.stringify(failureAlert, null, 2) + '\n');
writeFileSync(join(out, 'zella-admin-alerts.json'), JSON.stringify(adminAlerts, null, 2) + '\n');
writeFileSync(join(out, 'zella-message-sender.json'), JSON.stringify(messageSender, null, 2) + '\n');
writeFileSync(join(out, 'zella-staff-texts.json'), JSON.stringify(staffTexts, null, 2) + '\n');
writeFileSync(join(out, 'zella-website-crawler.json'), JSON.stringify(websiteCrawler, null, 2) + '\n');
writeFileSync(join(out, 'zella-inbound-email.json'), JSON.stringify(inboundEmail, null, 2) + '\n');
writeFileSync(join(out, 'zella-voice-rules.json'), JSON.stringify(voiceRules, null, 2) + '\n');
writeFileSync(join(out, 'zella-appointment-booking.json'), JSON.stringify(aiBooking, null, 2) + '\n');
writeFileSync(join(out, 'zella-email-events.json'), JSON.stringify(emailEvents, null, 2) + '\n');
writeFileSync(join(out, 'zella-calendar-sync.json'), JSON.stringify(calendarSync, null, 2) + '\n');
writeFileSync(join(out, 'zella-connection-tests.json'), JSON.stringify(connectionTests, null, 2) + '\n');
writeFileSync(join(out, 'zella-call-results.json'), JSON.stringify(callResults, null, 2) + '\n');
console.log('Built', [gateway, router, smsSender, followupSender, emailSender, followupEmails, ownerEmails, outboundCalls, callResults, knowledge, assistantTools, voiceRules, inboundEmail, metaWebhook, metaLeads, metaSender, metaHealth, aiBooking, emailEvents, calendarSync, connectionTests, websiteCrawler, staffTexts, messageSender, adminAlerts, spamResponse, brainTools, callReconcile, reviewReplies].map((w) => w.name + ' (' + w.nodes.length + ')').join(', '));
