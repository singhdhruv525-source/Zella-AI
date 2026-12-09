// What the settings home says about this business's health (CRM redesign, settings batch 1), only from data the CRM
// already loads: the workspace (AI receptionist status, phone connected, industry) and zella_integration_summary.
// A row the data can't back is never drawn (no payment method row: no call returns it). Pure: web/tests/settingsHealth.test.mjs.
import { receptionistState } from "../businessWorkspace.js";

const MAX_ROWS = 4;
const count = (detail) => Number.parseInt(String(detail ?? ""), 10) || 0;
const plural = (n, one, many) => `${n} ${n === 1 ? one : many}`;

/**
 * "Needs your attention" rows, most important first, at most four.
 * w: the workspace; summary: zella_integration_summary's answer, or nothing when it didn't load.
 * Returns [{ key, title, detail, to }] where `to` is a settings address or a menu page key.
 */
export function attentionRows(w, summary) {
  const rows = [];
  if (!w?.phone_connected) rows.push({ key: "phone", title: "Your phone number isn't connected", detail: "Calls can't reach your AI receptionist until it is.", to: "settings/phone/setup" });
  const status = w?.receptionist?.status;
  if (status !== "active") {
    rows.push({ key: "receptionist", title: status === "paused" ? "Your AI receptionist is paused" : "Your AI receptionist isn't live yet",
      detail: "It doesn't answer calls until it's live.", to: "settings/receptionist/overview" });
  }
  const items = Array.isArray(summary?.items) ? summary.items : [];
  const find = (key) => items.find((i) => i?.key === key && i.ok === false);
  const calendar = find("calendar");
  if (calendar && calendar.detail !== "Not connected") rows.push({ key: "calendar", title: "Your calendar needs attention", detail: "Reconnect it on the Integrations page.", to: "integrations" });
  const social = find("social");
  if (social && social.detail !== "Not connected") rows.push({ key: "social", title: "Facebook, Instagram or WhatsApp needs reconnecting", detail: "Reconnect it on the Integrations page.", to: "integrations" });
  const texts = find("texts");
  if (texts) rows.push({ key: "texts", title: `${plural(count(texts.detail), "text", "texts")} failed in the last day`, detail: "See what happened in Delivery history.", to: "settings/messages/history" });
  const emails = find("emails");
  if (emails) rows.push({ key: "emails", title: `${plural(count(emails.detail), "email", "emails")} failed in the last day`, detail: "See what happened in Delivery history.", to: "settings/messages/history" });
  return rows.slice(0, MAX_ROWS);
}

/**
 * The live status on a section card, or null where the CRM has no data for it. Returns { text, tone } with tone a
 * settings Pill tone from the badge tones table: "success" (live, connected), "warning" (not yet, paused) or "" (neutral).
 */
export function sectionStatus(w, key) {
  if (key === "industry") return w?.industry ? { text: w.industry, tone: "" } : null;
  if (key === "receptionist") {
    const s = receptionistState(w ?? {});
    return { text: s.label, tone: s.live ? "success" : "warning" };
  }
  if (key === "phone") return w?.phone_connected ? { text: "Connected", tone: "success" } : { text: "Not connected", tone: "warning" };
  return null;
}

// The page rows that carry a status (the section's own status, on the page that is about it).
const PAGE_STATUS = { "industry/profile": "industry", "receptionist/overview": "receptionist", "phone/numbers": "phone" };

/** The status on a page's row in its section, or null. Returns { text, tone } as sectionStatus. */
export function pageStatus(w, section, page) {
  const key = PAGE_STATUS[`${section}/${page}`];
  return key ? sectionStatus(w, key) : null;
}
