// Zella Voice - every queue that has moved to the work envelope (SMS Sender, Email Sender, Follow-up Texts): read every
// finish answer once the finishes ran (OBS-1, AUT-4). CLAIM_LOST (a stale, replayed or replaced claim; the database
// changed nothing) is counted and stops there: no retry, no alert per item. A refused finish (TENANT_MISMATCH above all)
// never stops the run: with executionOrder v1 this box runs once per branch that reaches Finish, so a throw here would
// stop the branches still to come and leave their items claimed. Instead it hands one urgent platform alert to the next
// step (AUT-9, OBS-2). Only error codes are named, never details (SEC-14, PRV-7).
const items = $input.all();
const counts = {};
const refused = [];
let lost = 0;   // no answer at all: it may have been recorded. If not, the item stays claimed and the sweep takes it up again
for (const item of items) {
  const status = Number(item.json.statusCode);
  const b = item.json.body;
  if (status >= 200 && status < 300) {
    const k = b === 'CLAIM_LOST' ? 'claim_lost'
      : (typeof b === 'string' && /^[a-z_]{1,30}$/.test(b) ? b
      : (b && typeof b === 'object' && 'requeued' in b ? (b.ok === true ? 'paced' : 'not_paced') : 'unknown'));   // zella_business_email_paced
    counts[k] = (counts[k] || 0) + 1;
    continue;
  }
  if (!(status >= 100)) { lost++; continue; }
  const m = b && typeof b === 'object' && typeof b.message === 'string' ? b.message.match(/^([A-Z][A-Z_]{2,40})(:|$)/) : null;
  refused.push(m ? m[1] : 'database error ' + status);
}
const codes = [...new Set(refused)];
const wf = '__WORKFLOW__';
const alert = refused.length || lost ? {
  p_kind: 'workflow_failed',
  p_title: (refused.length ? 'Automation finish refused: ' : 'Automation finish not confirmed: ') + wf,
  p_severity: 'urgent',
  p_detail: [refused.length ? 'The database refused ' + refused.length + ' of ' + items.length + ' finishes (' + codes.join(', ') + '). Nothing changed for those items. Check the work envelope.' : '',
    lost ? lost + ' of ' + items.length + ' finishes got no answer, so they may or may not be recorded. An item left open is picked up again by itself, and what may have been sent is held, not sent twice.' : ''].filter(Boolean).join(' '),
  p_dedupe_key: wf + (refused.length ? '|finish refused' : '|finish not confirmed'),
  p_meta: { workflow: wf, refused: codes },
} : null;
return [{ json: { outcome: refused.length ? 'refused' : lost ? 'unanswered' : 'ok', finished: items.length, counts, refused: codes, alert } }];
