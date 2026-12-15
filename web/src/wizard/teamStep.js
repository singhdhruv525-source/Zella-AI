// Create a business, the team step (owner approved mock-up create-team, 15 Dec 2026; D-308): the step's pure parts.
// The database decides (sql/zella_team_save_rules.sql: a name up to 120 characters, a role up to 80, a US phone, an
// email); these give the same answer on screen first, in words, so the admin fixes a person before saving. Tested in
// web/tests/teamStep.test.mjs.
import { checkEmail } from "../formValidation.js";
import { usPhoneProblem, usPhoneText } from "./usPhone.js";

export const TEAM_LIMIT = 50;
export const NAME_MAX = 120;
export const ROLE_MAX = 80;

// the industry's word inside a sentence: lower case, except a word written all in capitals ("HVAC technician")
export const lowerWord = (w) => String(w ?? "").split(" ").map((x) => (x.length > 1 && x === x.toUpperCase() ? x : x.toLowerCase())).join(" ");

// the industry's own words for one person and for the team (Stylist and Stylists, Attorney and Attorneys), from
// termFor(terminology, "staff") and termFor(terminology, "staff_plural") (setupData.js)
export function staffWords(one, many) {
  return { one, many, oneLower: lowerWord(one), manyLower: lowerWord(many) };
}

// a person's problems, field by field ("" when fine); kept: the phone saved before, kept while it isn't changed
export function personProblems(p, kept = "") {
  const name = String(p.name ?? "").trim();
  const title = String(p.title ?? "").trim();
  const phone = String(p.phone ?? "");
  return {
    // characters, as the database counts them (PostgreSQL length), never UTF-16 code units
    name: !name ? "Enter the person's name." : [...name].length > NAME_MAX ? `Use a name of up to ${NAME_MAX} characters.` : "",
    title: [...title].length > ROLE_MAX ? `Use a role of up to ${ROLE_MAX} characters.` : "",
    phone: phone ? usPhoneProblem(usPhoneText(phone), kept) : "",
    email: checkEmail(p.email),
  };
}
export const hasProblem = (problems) => Object.values(problems).some(Boolean);

// whether a person on screen is new or changed since the last save (saved: the saved team, or null before any save)
export function rowState(person, saved) {
  if (!person.id) return "new";
  const was = (saved ?? []).find((m) => m.id === person.id);
  if (!was) return "new";
  const same = ["name", "title", "phone", "email"].every((k) => String(was[k] ?? "").trim() === String(person[k] ?? "").trim());
  return same ? "" : "changed";
}

// a US phone shown the US way, without a dash: (512) 555 0142; anything else as it was typed
export function phoneShown(value) {
  const t = usPhoneText(value);
  return /^\d{10}$/.test(t) ? `(${t.slice(0, 3)}) ${t.slice(3, 6)} ${t.slice(6)}` : t;
}

// the first whole character of each word ([...w][0]), never half of an emoji or other wide character
export const initials = (name) => String(name ?? "").trim().split(/\s+/).filter(Boolean).map((w) => [...w][0]).slice(0, 2).join("").toUpperCase() || "?";
