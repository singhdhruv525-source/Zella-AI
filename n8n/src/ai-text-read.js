// Zella Voice - AI Text Replies: read the AI's answer. A tool request becomes one call to zella_ai_text_tool (bound by
// the database to this text's business and number); a finished answer becomes the report (zella_ai_text_report checks
// it again: a reply that says a booking changed needs a successful booking tool call). Anything unreadable is reported
// failed, so the database retries it and then hands it to the team. After the tool's result (final), another tool
// request is not followed: the text goes to the team.
const plan = $('Plan reply').item.json;
const final = '__FINAL__' === 'true';
const status = Number($json.statusCode);
const b = $json.body && typeof $json.body === 'object' ? $json.body : {};
const base = { p_item_id: plan.itemId, p_claim_token: plan.claimToken };
const report = (outcome) => ({ json: { toolCall: null, report: { ...base, p_outcome: outcome } } });
if (!(status >= 200 && status < 300) || !Array.isArray(b.content)) return report({ kind: 'failed', why: 'ai_unavailable' });
const TOOLS = { check_availability: ['booking', 'availability'], book_appointment: ['booking', 'book'], find_my_appointments: ['manage_booking', 'find'],
  reschedule_appointment: ['manage_booking', 'reschedule'], cancel_appointment: ['manage_booking', 'cancel'], team_task: ['team_task', 'add'] };
const use = b.content.find((c) => c && c.type === 'tool_use');
if (use) {
  if (final) return report({ kind: 'handover', reason: 'complex', note: 'The AI needed more than one step for this text.' });
  const t = TOOLS[use.name];
  if (!t) return report({ kind: 'handover', reason: 'complex', note: 'The AI asked for a tool it does not have.' });
  const args = use.input && typeof use.input === 'object' && !Array.isArray(use.input) ? use.input : {};
  // only the first tool request is followed, so only it goes back with its result (every tool step needs one)
  const assistant = b.content.filter((c) => c && (c.type === 'text' || c === use));
  return { json: { report: null, toolUseId: use.id, assistant,
    toolCall: { ...base, p_tool: t[0], p_action: t[1], p_args: args } } };
}
const text = b.content.filter((c) => c && c.type === 'text').map((c) => c.text).join('');
let d;
try { d = JSON.parse(text.replace(/^```(?:json)?\s*|\s*```$/g, '').trim()); } catch (e) { return report({ kind: 'failed', why: 'unreadable' }); }
const REASONS = ['angry', 'sensitive', 'complex', 'uncertain', 'asked_for_person', 'emergency'];
if (d && d.kind === 'handover') {
  return report({ kind: 'handover', reason: REASONS.includes(d.reason) ? d.reason : 'uncertain', note: typeof d.note === 'string' ? d.note.slice(0, 500) : '' });
}
const reply = d && d.kind === 'reply' && typeof d.text === 'string' ? d.text.replace(/\s+/g, ' ').trim().slice(0, 600) : '';
if (!reply) return report({ kind: 'failed', why: 'empty' });
return report({ kind: 'reply', text: reply, bookingChanged: d.bookingChanged === true });
