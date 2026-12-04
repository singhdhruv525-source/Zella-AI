// What the CRM call view says about a call's emergency email (owner decisions, 4 Dec 2026). The words follow the real
// outbox state the database reads (zella_call_alert_email): emailed only once the provider accepted it, queued while it
// waits, and "not sent" with "dry run" while email is switched off (UX-1, UX-2, NN-11). Never names a person.
const who = (n) => (n === 1 ? "1 owner or admin" : `${n} owners and admins`);

export function alertEmailWords(state, lastSentLabel) {
  if (!state || state.alerted !== true) return null;
  const e = state.emails ?? {};
  const sent = Number(e.sent) || 0, queued = Number(e.queued) || 0, dry = Number(e.dry_run) || 0;
  const failed = Number(e.failed) || 0, gone = Number(e.suppressed) || 0, waiting = Number(state.waiting) || 0;
  const parts = [];
  if (sent) parts.push(`Emailed to ${who(sent)}.${lastSentLabel ? ` Last sent ${lastSentLabel}.` : ""}`);
  if (queued) parts.push(`Queued for ${who(queued)}. Not sent yet.`);
  if (dry) parts.push(`Not sent: email is switched off, so it was recorded as a test (dry run) for ${who(dry)}.`);
  if (failed) parts.push(`Couldn't be sent to ${who(failed)} yet.`);
  if (gone) parts.push(`Not sent to ${who(gone)} who left the team.`);
  // still being handed over to send (some people not queued yet, or everyone queued and the last step not done): the
  // label says Waiting, whatever else already went or failed (UX-2); a failure stays in the words and the danger tone
  if (waiting) parts.push(parts.length ? "Still handing the emails over to send." : "Waiting to be queued. Not sent yet.");
  if (!parts.length) parts.push("No email was queued for this emergency.");
  const label = waiting ? "Waiting" : failed ? (sent ? "Partly sent" : "Not sent") : sent && !queued && !dry && !gone ? "Emailed" : sent ? "Partly sent"
    : queued ? "Queued" : "Not sent";
  const tone = failed ? "danger" : label === "Emailed" ? "success" : label === "Queued" || label === "Waiting" ? "info" : "warning";
  return { tone, label, text: parts.join(" ") };
}

// A link from the emergency email opens its call: /app/calls?call=<id>. A plain id only; anything else is ignored.
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export function callFromLink(search) {
  const id = new URLSearchParams(search ?? "").get("call");
  return id && UUID.test(id) ? id.toLowerCase() : null;
}
