// The live switches (platform_settings: sms_live, email_live, calls_live, provider_checks_live) in the words admins
// read. The key is code: pages show these phrases, and put the key only in a tooltip (switchHint) for whoever needs
// to find the setting (UI-21). Nothing here changes a switch; they are set on the server at go live.

export const LIVE_SWITCHES = {
  sms_live: { thing: "Texts", on: "Texts are live", off: "Texts are in test mode" },
  email_live: { thing: "Emails", on: "Emails are live", off: "Emails are in test mode" },
  calls_live: { thing: "Outbound AI calls", on: "Outbound AI calls are on", off: "Outbound AI calls are off" },
  provider_checks_live: { thing: "Provider checks", on: "Provider checks are on", off: "Provider checks are off" },
  // the rest of the switches on Live switches (sql/zella_live_switches.sql live_switch_catalog)
  n8n_dispatch_enabled: { thing: "Background workers", on: "Background workers are on", off: "Background workers are off" },
  call_intel_live: { thing: "Call summaries", on: "Call summaries are on", off: "Call summaries are off" },
  knowledge_ai_live: { thing: "Knowledge drafting", on: "Knowledge drafting is on", off: "Knowledge drafting is off" },
  reviews_live: { thing: "Review requests", on: "Review requests are on", off: "Review requests are off" },
  review_ai_live: { thing: "Review reply drafts", on: "Review reply drafts are on", off: "Review reply drafts are off" },
  // sql/zella_message_suggestions.sql (D-369): replies the AI suggests and a person sends
  text_suggestions_live: { thing: "Suggested text replies", on: "Suggested text replies are on", off: "Suggested text replies are off" },
  spam_workflow_live: { thing: "Spam alerts", on: "Spam alerts are on", off: "Spam alerts are off" },
  spam_ai_live: { thing: "Spam AI review", on: "Spam AI review is on", off: "Spam AI review is off" },
  calendar_sync_live: { thing: "Calendar sync", on: "Calendar sync is on", off: "Calendar sync is off" },
  call_reconcile_live: { thing: "Call record checks", on: "Call record checks are on", off: "Call record checks are off" },
  website_crawl_live: { thing: "Website reading", on: "Website reading is on", off: "Website reading is off" },
  voice_samples_live: { thing: "Voice samples", on: "Voice samples are on", off: "Voice samples are off" },
  vapi_deletion_live: { thing: "Voice assistant clean up", on: "Voice assistant clean up is on", off: "Voice assistant clean up is off" },
  number_orders_enabled: { thing: "Number buying", on: "Number buying is on", off: "Number buying is off" },
  // sql/zella_payment_stop.sql (D-125): while off, a failed payment only records what it would have stopped
  payment_stop_live: { thing: "Stop for failed payments", on: "Stop for failed payments is on", off: "Stop for failed payments is off" },
  // sql/zella_invite_email_gate.sql (D-113): while off, team and owner invitations are saved and no email is sent
  auth_invite_emails_live: { thing: "Invitation emails", on: "Invitation emails are on", off: "Invitation emails are off" },
};

// "Texts are in test mode", "Outbound AI calls are on"; an unknown key still reads as words.
export function switchText(key, on) {
  const s = LIVE_SWITCHES[key];
  if (s) return on ? s.on : s.off;
  const name = String(key ?? "").replace(/_live$/, "").replace(/_/g, " ").trim() || "This switch";
  return `${name.charAt(0).toUpperCase()}${name.slice(1)} ${on ? "is on" : "is off"}`;
}

// The setting behind a phrase, for a title tooltip: "Setting sms_live".
export const switchHint = (key) => `Setting ${key}`;

// Several switches that are off, as one sentence: "Texts and emails are in test mode."
export function offSentence(keys) {
  const things = keys.map((k) => LIVE_SWITCHES[k]?.thing ?? switchText(k, false));
  if (!things.length) return "";
  if (things.length === 1) return `${switchText(keys[0], false)}.`;
  const list = `${things.slice(0, -1).join(", ")} and ${things.at(-1).toLowerCase()}`;
  return `${list} are in test mode.`;
}

// Turn off shows for a switch that is on, or that is off with a request waiting to turn it on: switching off cancels
// that request (the server does both), so an admin who may switch off can always stop it (review 6182355085)
export const offAllowed = (s, canTurnOff, waiting) => Boolean(canTurnOff && (s?.on || waiting?.has(`${s?.key}:`)));

// What a switch off did, from the server's answer: changed, and how many waiting requests it cancelled (never "nothing
// changed" when a request was cancelled)
export function offNotice(r, businessId, key) {
  const cancelled = Number(r?.requests_cancelled) > 0;
  const req = businessId ? " The waiting request to return it to full service was cancelled." : " The waiting request to turn it on was cancelled.";
  if (r?.changed === false) {
    return (businessId ? "It was already in message only." : "It was already off.") + (cancelled ? req : " Nothing changed.");
  }
  return (businessId ? "The business is in message only now." : `${switchText(key, false)} now.`) + (cancelled ? req : "");
}
