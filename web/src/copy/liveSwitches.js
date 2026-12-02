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
  spam_workflow_live: { thing: "Spam alerts", on: "Spam alerts are on", off: "Spam alerts are off" },
  spam_ai_live: { thing: "Spam AI review", on: "Spam AI review is on", off: "Spam AI review is off" },
  calendar_sync_live: { thing: "Calendar sync", on: "Calendar sync is on", off: "Calendar sync is off" },
  call_reconcile_live: { thing: "Call record checks", on: "Call record checks are on", off: "Call record checks are off" },
  website_crawl_live: { thing: "Website reading", on: "Website reading is on", off: "Website reading is off" },
  voice_samples_live: { thing: "Voice samples", on: "Voice samples are on", off: "Voice samples are off" },
  vapi_deletion_live: { thing: "Voice assistant clean up", on: "Voice assistant clean up is on", off: "Voice assistant clean up is off" },
  number_orders_enabled: { thing: "Number buying", on: "Number buying is on", off: "Number buying is off" },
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
