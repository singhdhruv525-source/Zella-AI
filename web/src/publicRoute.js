import { UNSUBSCRIBE_PATH } from "./unsubscribeLink.js";

// Which top level page the address opens (App.jsx). Pure, so it is tested without a browser (publicRoute.test.mjs).
//
//   "app-home"    app.<domain>/ : the front page of the business CRM host opens /app
//   "continue"    /continue-plan, the link in the cancellation email
//   "broken-link" a customer link (/r/, /u/, /w/) cut short or mistyped
//   "reschedule", "unsubscribe", "waitlist"   complete customer links
//   "status", "privacy", "terms"               public pages
//   "documents"   /documents?d=&t=, a signed document link from an email (DocumentPage.jsx)
//   "business"    /app and /welcome, the business CRM and its email links
//   "signup"      /signup and its steps, self sign-up (ARCHITECTURE §10.21; behind self_signup_live)
//   "admin"       / on any other host, and the admin dashboard's own pages (it shows its own "Page not found" inside)
//   "unknown"     anything else: "Page not found" for someone signed out (a signed in person keeps the dashboard)

// The admin dashboard's top level pages (the paths in NAVIGATION, OwnerDashboard.jsx). A signed out admin who opens a
// saved address for one of them gets the sign in, then that page. The test checks this list against NAVIGATION.
export const ADMIN_PAGES = ["businesses", "verification", "industries", "modules", "plans", "offers", "ai-phone",
  "messaging", "providers", "operations", "support", "help-assistant", "security-abuse", "users", "audit-logs", "settings", "signups"];
// Old addresses the dashboard still opens and sends on (AI receptionists and Voice and numbers, now AI and phone: AP1).
// Automations and Integrations are tabs of Operations now (owner, 20 Dec 2026): /automations/* and /integrations open it.
export const LEGACY_ADMIN_PAGES = ["agents", "voice", "automations", "integrations"];

export function publicRoute(pathname, hostname = "") {
  const path = typeof pathname === "string" && pathname ? pathname : "/";
  if (path === "/") return /^app\./i.test(String(hostname)) ? "app-home" : "admin";
  if (path.startsWith("/continue-plan")) return "continue";
  if (/^\/(r|u|w)(\/|$)/.test(path) && !/^\/(r|w)\/[0-9a-fA-F]{64}\/?$/.test(path) && !UNSUBSCRIBE_PATH.test(path)) return "broken-link";
  if (/^\/r\/[0-9a-fA-F]{64}\/?$/.test(path)) return "reschedule";
  if (/^\/status\/?$/.test(path)) return "status";
  if (/^\/privacy\/?$/.test(path)) return "privacy";
  if (/^\/terms\/?$/.test(path)) return "terms";
  if (/^\/documents\/?$/.test(path)) return "documents";
  if (UNSUBSCRIBE_PATH.test(path)) return "unsubscribe";
  if (/^\/w\/[0-9a-fA-F]{64}\/?$/.test(path)) return "waitlist";
  if (/^\/(app|welcome|pay)(\/|$)/.test(path)) return "business";   // /pay: older Pay now links, redirected into the CRM
  if (/^\/signup(\/(account|consent|business|teach|voice|plan|review|pay|checklist|status))?\/?$/.test(path)) return "signup";
  const first = path.split("/")[1] ?? "";
  if (ADMIN_PAGES.includes(first) || LEGACY_ADMIN_PAGES.includes(first)) return "admin";
  return "unknown";
}
