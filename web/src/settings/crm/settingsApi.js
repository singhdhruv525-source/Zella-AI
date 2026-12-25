// What the Settings page asks the database, and its refusals in words. The database checks the person's role on every call; the page only hides what would be refused.
import { changed, explain, orThrow } from "../../BusinessShared";
import { supabase } from "../../supabase";

const SAY = {
  NOT_ALLOWED: "Your role can't change this. Ask an owner or admin.", "row-level security": "Your role can't change this. Ask an owner or admin.", NOT_CHANGED: "Nothing was changed. It may have been removed, or your role can't change it.",
  NAME_REQUIRED: "Enter the business name.", BAD_EMAIL: "Enter a valid email address.", BAD_PHONE: "Enter a US phone number.", BAD_WEBSITE: "Enter a valid website address, like example.com.", BAD_TIMEZONE: "Choose a time zone.", BAD_COUNTRY: "Choose a country.",
  BAD_LOGO_URL: "That logo couldn't be used. Upload it again.", BAD_HOURS: "Check the opening and closing times.", CLOSES_BEFORE_OPENS: "The opening and closing times can't be the same.", HOURS_OVERLAP: "Two time ranges overlap. Check ranges that continue into the next day.",
  BAD_DATES: "The end date can't be before the start date, or more than a year after it.", IN_THE_PAST: "That date has passed.", BAD_DURATION: "Duration is from 5 to 480 minutes.", NO_RECEPTIONIST: "Services are saved with your AI receptionist, which isn't set up yet.",
  BAD_URL: "Enter a full link that starts with https://", BAD_ORIGIN: "Enter each website as an address only, like https://www.example.com.", TOO_MANY_ORIGINS: "Add up to 10 websites.", TARGET_NOT_ACTIVE: "That person isn't an active member of the team.",
  TOO_MANY_REQUESTS: "You've sent 10 integration requests in the last 24 hours. Try again tomorrow.", HOUR_REQUIRED: "Choose a time.", BAD_RECIPIENTS: "Choose at least one recipient.", lead_questions_business_id_key_key: "This question already exists.",
};
export const say = (e) => { const m = e?.message ?? String(e), k = Object.keys(SAY).find((c) => m.includes(c)); return k ? SAY[k] : explain(e); };
const words = (e) => (e?.said ? e : Object.assign(new Error(say(e)), { said: true }));
export async function ask(name, args) { const { data, error } = await supabase.rpc(name, args); if (error) throw words(error); return data; }
export async function read(query) { const r = await query; if (r.error) throw words(r.error); return orThrow(r); }
// a table write that must change the row asked for: row security turns a refusal into no rows, which is never shown as saved
export async function write(query) { const r = await changed(query); if (r.error) throw words(r.error); return r.data; }
export async function settingsOf(w) { const s = await ask("zella_business_settings", { p_business_id: w.id }); if (!s) throw words("The server didn't answer. Try again."); return s; }
// saved over what the database has now, not over what this page opened with, so a change somebody else made to another field stays. moved(now): the same field was changed meanwhile
export async function saveProfile(w, fields, moved) { const now = await settingsOf(w); if (moved?.(now.business)) throw Object.assign(new Error(STALE), { said: true }); return ask("zella_save_business_profile", { p_business_id: w.id, p_fields: { ...now.business, ...fields } }); }
// a list that is saved as a whole: refused when it isn't the one on screen any more
export const STALE = "Someone else changed this. The latest version is now shown, so make your change again.";
export const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
// A new form is live at once, and one without websites takes submissions from any (review of #1013). So the server checks the websites first, which changes nothing, and the form is made with
// them in one call: a website it refuses leaves no form behind.
export async function createForm(businessId, name, websites, call = ask) {
  const allowed = await call("zella_clean_origins", { p_origins: websites }); if (!allowed?.length) throw words("BAD_ORIGIN");
  return call("zella_create_website_form", { p_business_id: businessId, p_name: name, p_allowed_origins: allowed });
}
