// What the Integrations tab asks the server (D-387), in one place so a test can put its own answers in (web/tests/integrationsPage.test.mjs). Nothing here imports the client:
// the page gives it the Settings page's own ask and read (settingsApi.js, which word every refusal) and the client. The database checks the person's role on every call (NN-6).
// The page's own reads (overview, the other CRM, a request) come from sql/zella_integrations_page.sql; until it is applied each one fails on its own and the rest of the page works.
import { connectProblem, overviewOf } from "./integrationsModel.js";

const CALENDAR = "id, provider, status, account_email, connected_at, last_pushed_at, last_pulled_at, last_error", RECORD = "provider, integration_type, status, account_email, created_at, last_synced_at, last_checked_at, last_error";
const words = (text) => Object.assign(new Error(text), { said: true });
const UNSURE = "The server didn't confirm this, so it may not be saved. Check it before you try again.";

export function integrationsApi({ ask, read, db }) {
  return {
    // every status read on its own: one that fails is said for its own services (src has no answer for it), never for all of them, and never as "not connected"
    async statuses(id) {
      const reads = {
        calendars: () => read(db.from("calendar_connections").select(CALENDAR).eq("business_id", id).neq("status", "disconnected")),
        mail: () => ask("zella_business_email_status", { p_business_id: id }),
        google: () => ask("zella_google_lead_status", { p_business_id: id }),
        other: () => read(db.from("integrations").select(RECORD).eq("business_id", id)),
        caps: () => ask("zella_capabilities", { p_business_id: id }),
        forms: () => ask("zella_website_forms", { p_business_id: id }),
        profile: () => ask("zella_google_profile_status", { p_business_id: id }),
      };
      const names = Object.keys(reads), got = await Promise.all(names.map(async (n) => { try { const data = await reads[n](); if (data === null || data === undefined) throw words("The server didn't answer. Try again."); return { data }; } catch (e) { return { error: e?.message || "That didn't load. Try again." }; } }));
      const src = {}, failed = [];
      names.forEach((n, i) => { if ("data" in got[i]) src[n] = got[i].data; else failed.push(n); });
      return { src, failed, error: got.find((g) => g.error)?.error ?? "" };
    },
    async overview(id) { const o = overviewOf(await ask("zella_integrations_overview", { p_business_id: id })); if (!o) throw words("The server didn't answer. Try again."); return o; },
    // name: the CRM's name, or null for none. Answers what the server saved, and only that is shown as saved (UX-2)
    async saveCrm(id, name) { const r = await ask("zella_other_crm_save", { p_business_id: id, p_name: name }); if (!r || typeof r !== "object" || !("other_crm" in r)) throw words(UNSURE); return typeof r.other_crm === "string" && r.other_crm.trim() ? r.other_crm.trim() : null; },
    async request(id, text) { const r = await ask("zella_integration_request", { p_business_id: id, p_text: text }); if (!r?.ticket_id) throw words("The server didn't confirm this, so the request may not be sent. Check your support requests before you send it again."); return r.ticket_id; },
    // the provider's own sign in page (calendar-connect); the person comes back to Settings, Calendar connections, which finishes it. Zella Voice never sees the password
    async startCalendar(id, provider) {
      const { data, error } = await db.functions.invoke("calendar-connect", { body: { action: "start", business_id: id, provider } });
      if (!error && data?.url) return data.url;
      let answer = null; try { answer = await error?.context?.json?.(); } catch { /* not JSON */ }
      throw words(connectProblem(answer?.error, provider));
    },
    async stopCalendar(id) { await ask("zella_calendar_disconnect", { p_business_id: id }); },
  };
}
