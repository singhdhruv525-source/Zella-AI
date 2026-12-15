// Create a business, the team step (owner approved mock-up create-team, 15 Dec 2026; D-308): the step's pure parts.
// The database decides (sql/zella_team_save_rules.sql: a name up to 120 characters, a role up to 80, a US phone, an
// email); these give the same answer on screen first, in words, so the admin fixes a person before saving. Tested in
// web/tests/teamStep.test.mjs.
import { checkEmail } from "../formValidation.js";
import { usPhoneProblem, usPhoneText } from "./usPhone.js";

export const TEAM_LIMIT = 50;
// the most active members the setup read loads (onboarding.ts KNOWN_LIMIT; the team save takes as many known ids)
export const KNOWN_LIMIT = 1000;
export const NAME_MAX = 120;
export const ROLE_MAX = 80;

// the ids of the saved members this screen loaded ("known"): the team save switches off only those left off the list,
// so a member added in the CRM since this screen loaded stays on (CodeAnt on #840). Only real ids, each once, and every
// one loaded: a business can have more active members than the list's 50 (added in the CRM), and one past the 50th that
// the admin removes must be switched off too. The read loads at most KNOWN_LIMIT, so this never sends more.
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export const knownIds = (savedTeam) =>
  [...new Set((Array.isArray(savedTeam) ? savedTeam : []).map((m) => m?.id).filter((id) => typeof id === "string" && UUID_RE.test(id)))];

// the industry's word inside a sentence: lower case, except a word written all in capitals ("HVAC technician")
export const lowerWord = (w) => String(w ?? "").split(" ").map((x) => (x.length > 1 && x === x.toUpperCase() ? x : x.toLowerCase())).join(" ");

// the industry's own words for one person and for the team (Stylist and Stylists, Attorney and Attorneys), from
// termFor(terminology, "staff") and termFor(terminology, "staff_plural") (setupData.js)
export function staffWords(one, many) {
  return { one, many, oneLower: lowerWord(one), manyLower: lowerWord(many) };
}

// a person's problems, field by field ("" when fine). was: that person as last saved (null for a new person). As the
// database (zella_staff_member_rules), a field is checked when it is new or changed: a name, role, phone or email saved
// before the rule stays while it is exactly as saved. A name is always needed.
// a person's phone by the database's US rule (zella_staff_member_rules, STAFF_PHONE_NOT_US), "" when fine; savedPhone: the
// phone as last saved, kept while it is unchanged. The wizard's team step and the CRM's team page (BusinessTeam.jsx).
export const staffPhoneProblem = (phone, savedPhone = "") => (phone ? usPhoneProblem(usPhoneText(phone), savedPhone ?? "") : "");
const unchanged = (p, was, k) => Boolean(was) && String(p[k] ?? "") === String(was[k] ?? "");
export function personProblems(p, was = null) {
  const name = String(p.name ?? "").trim();
  const title = String(p.title ?? "").trim();
  const phone = String(p.phone ?? "");
  return {
    // characters, as the database counts them (PostgreSQL length), never UTF-16 code units
    name: !name ? "Enter the person's name." : !unchanged(p, was, "name") && [...name].length > NAME_MAX ? `Use a name of up to ${NAME_MAX} characters.` : "",
    title: !unchanged(p, was, "title") && [...title].length > ROLE_MAX ? `Use a role of up to ${ROLE_MAX} characters.` : "",
    phone: staffPhoneProblem(phone, was?.phone ?? ""),
    email: unchanged(p, was, "email") ? "" : checkEmail(p.email),
  };
}

// the person the form keeps: a field exactly as saved stays as saved (so the database sees it unchanged); a changed one
// is tidied (name and role trimmed, email trimmed and in lower case)
export function finishPerson(draft, was = null) {
  const tidy = { name: draft.name.trim(), title: draft.title.trim(), phone: draft.phone, email: draft.email.trim().toLowerCase() };
  return Object.fromEntries(Object.entries(tidy).map(([k, v]) => [k, unchanged(draft, was, k) ? draft[k] : v]));
}
export const hasProblem = (problems) => Object.values(problems).some(Boolean);

// whether a person on screen is new or changed since the last save (saved: the saved team, or null before any save)
export function rowState(person, saved) {
  if (!person.id) return "new";
  const was = (saved ?? []).find((m) => m.id === person.id);
  if (!was) return "new";
  // exact, as the save compares (finishPerson): a value that differs only by spaces or case is saved, so it shows as changed
  const same = ["name", "title", "phone", "email"].every((k) => String(was[k] ?? "") === String(person[k] ?? ""));
  return same ? "" : "changed";
}

// a US phone shown the US way, without a dash: (512) 555 0142; anything else as it was typed
export function phoneShown(value) {
  const t = usPhoneText(value);
  return /^\d{10}$/.test(t) ? `(${t.slice(0, 3)}) ${t.slice(3, 6)} ${t.slice(6)}` : t;
}

// the first whole character of each word ([...w][0]), never half of an emoji or other wide character
export const initials = (name) => String(name ?? "").trim().split(/\s+/).filter(Boolean).map((w) => [...w][0]).slice(0, 2).join("").toUpperCase() || "?";
