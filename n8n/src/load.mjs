// Shared by build.mjs and test.mjs, so the tests run exactly the code that ships.
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

// Meta's Graph API: the one place its version is written (audit M1). Meta keeps a version about two years, then sends calls to it
// to the next one; ends is this one's last day (developers.facebook.com/docs/graph-api/changelog/versions, read 22 Dec 2026).
// Before moving it, read every changelog entry in between for the calls we make: a lead's fields, /me, a page's or a
// WhatsApp number's /messages, message_templates. The app's own version and each webhook field's version are set in Meta's app
// settings (n8n/GO-LIVE.md). __META_GRAPH__ in a step's code becomes the address.
export const META_GRAPH = { version: 'v25.0', ends: '2028-07-29', url: 'https://graph.facebook.com/v25.0/' };

const here = dirname(fileURLToPath(import.meta.url));
export const eventTypes = JSON.parse(readFileSync(join(here, 'events.json'), 'utf8'));

// Code shared with the Supabase edge functions: one implementation, inlined into the n8n Code node (exports removed).
const shared = (name) => readFileSync(join(here, '../../web/supabase/functions/_shared', name), 'utf8').replace(/^export /gm, '');

export function loadCode(file, vars = {}) {
  let text = readFileSync(join(here, file), 'utf8').replace('__EVENT_TYPES__', JSON.stringify(eventTypes));
  if (text.includes('__VAPI_CALL_EVENTS__')) text = text.replace('__VAPI_CALL_EVENTS__', () => shared('vapi-call-events.js'));
  if (text.includes('__MAILBOX_RESULT__')) text = text.replace('__MAILBOX_RESULT__', () => readFileSync(join(here, 'mailbox-result.js'), 'utf8'));
  // Parts shared by the reminder and follow-up workers (ARC-7): the placeholder's whole line becomes the part, so the
  // shipped code is exactly what each worker had before the parts were shared. The line may end in \r\n (a Windows
  // checkout), so the end of line is matched either way.
  for (const [mark, file] of [['__FOLLOWUP_KINDS__', 'followup-kinds.js'], ['__APPOINTMENT_WHEN__', 'appointment-when.js']]) {
    if (text.includes(mark)) text = text.replace(new RegExp(mark + '\\r?\\n'), () => readFileSync(join(here, file), 'utf8'));
  }
  if (text.includes('__VAPI_BRAIN_TOOLS__')) text = text.replace('__VAPI_BRAIN_TOOLS__', () => shared('vapi-brain-tools.js'));
  // the email provider's answer read once for reminders and follow ups (ARC-7): the placeholder's line becomes the part
  // (its end of line matched either way, as above: a Windows checkout ends it in \r\n)
  if (text.includes('__EMAIL_SEND_RESULT__')) text = text.replace(/__EMAIL_SEND_RESULT__\r?\n/, () => readFileSync(join(here, 'email-send-result.js'), 'utf8'));
  for (const [mark, file] of [['__EMAIL_UNSURE__', 'email-unsure.js'], ['__RESEND_UNSURE__', 'resend-unsure.js']]) {
    if (text.includes(mark)) text = text.replace(new RegExp(mark + '\\r?\\n'), () => readFileSync(join(here, file), 'utf8'));
  }
  text = text.replaceAll('__META_GRAPH__', META_GRAPH.url);
  if (text.includes('__TELNYX_RESULT__')) text = text.replace(/__TELNYX_RESULT__\r?\n/, () => readFileSync(join(here, 'telnyx-result.js'), 'utf8'));
  for (const [k, v] of Object.entries(vars)) text = text.replaceAll('__' + k + '__', v);
  // the Decide steps' result, one copy for reminders and follow ups (ARC-7): the placeholder's line becomes the part;
  // the line may end in \r\n (a Windows checkout), so the end of line is matched either way
  for (const [mark, file] of [['__SMS_DECIDE_RESULT__', 'sms-decide-result.js'], ['__EMAIL_DECIDE_RESULT__', 'email-decide-result.js']]) {
    if (text.includes(mark)) text = text.replace(new RegExp(mark + '\\r?\\n'), () => readFileSync(join(here, file), 'utf8'));
  }
  return text;
}

// Run a Code-node body the way n8n does for "run once for each item".
export function runCode(file, { json = {}, nodes = {}, vars = {} } = {}) {
  const fn = new Function('$json', '$', loadCode(file, vars));
  const lookup = (name) => {
    if (!(name in nodes)) throw new Error('Test did not provide node: ' + name);
    return { item: { json: nodes[name] } };
  };
  return fn(json, lookup);
}

// Same, for Code nodes that read the raw request body (they use await).
const AsyncFn = Object.getPrototypeOf(async function () {}).constructor;
export async function runCodeAsync(file, { json = {}, raw = '', vars = {}, nodes = {} } = {}) {
  const fn = new AsyncFn('$json', '$', loadCode(file, vars));
  const lookup = (name) => {
    if (!(name in nodes)) throw new Error('Test did not provide node: ' + name);
    return { item: { json: nodes[name] } };
  };
  return fn.call({ helpers: { getBinaryDataBuffer: async () => Buffer.from(raw) } }, json, lookup);
}

// Same, for Code nodes that run once for all items ("run once for all items"): they read $input.first() / $input.all().
export function runCodeAll(file, { items = [], nodes = {}, vars = {} } = {}) {
  const fn = new Function('$input', '$', loadCode(file, vars));
  const $input = { first: () => items[0], all: () => items, item: items[0] };
  const lookup = (name) => {
    if (!(name in nodes)) throw new Error('Test did not provide node: ' + name);
    return { item: { json: nodes[name] }, all: () => [].concat(nodes[name]).map((json) => ({ json })) };
  };
  return fn($input, lookup);
}
