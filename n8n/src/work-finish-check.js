// Zella Voice - every queue that has moved to the work envelope (SMS Sender, Email Sender, Follow-up Texts): read every
// finish answer once the finishes ran (OBS-1, AUT-4).
// CLAIM_LOST (a stale, replayed or replaced claim; the database changed nothing) is counted and stops there: no retry,
// no alert per item. Any refused finish (TENANT_MISMATCH above all) fails the run after every item was tried, so the
// error workflow raises a platform alert (AUT-9). Only the error code is named, never details (SEC-14, PRV-7).
const items = $input.all();
const counts = {};
const refused = [];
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
  const m = b && typeof b === 'object' && typeof b.message === 'string' ? b.message.match(/^([A-Z][A-Z_]{2,40})(:|$)/) : null;
  refused.push(m ? m[1] : 'database error ' + (status || 'no answer'));
}
if (refused.length) {
  throw new Error('Finish refused: ' + [...new Set(refused)].join(', ') + ' (' + refused.length + ' of ' + items.length + ')');
}
return [{ json: { outcome: 'ok', finished: items.length, counts } }];
