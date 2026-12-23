// The admin dashboard's Help assistant page (D-346, ARCHITECTURE §10.22.12): the words and rules the screens follow,
// pure so they are tested without a browser (tests/helpAssistant.test.mjs). The calls are in helpAssistantApi.js; the
// server checks every one of them (support.manage to read and edit, a Zella Voice owner to publish, archive or pick
// the model, the protected rules never a setting).
import { formatInstant, viewerZone } from "../../lib/time.js";
import { RECEPTIONIST } from "../../receptionistName.js";

export const EMPTY = "\u2013";
export const TABS = [["chat", "Live chat"], ["knowledge", "Knowledge"], ["behavior", "Behavior"], ["test", "Test"]];

const TOPICS = { product: "Product", ava: RECEPTIONIST, crm: "CRM", plans: "Plans", phone: "Phone", integrations: "Integrations", billing: "Billing",
  signup: "Signup", privacy: "Privacy", account: "Account", app: "The app", support: "Support" };
export const TOPIC_KEYS = Object.keys(TOPICS);
export const topicWords = (t) => TOPICS[t] ?? (t ? String(t).replace(/_/g, " ").replace(/^./, (c) => c.toUpperCase()) : EMPTY);
const AUDIENCE = { everyone: "Everyone", signup: "Signing up", business: "Live businesses" };
export const AUDIENCE_KEYS = Object.keys(AUDIENCE);
export const audienceWords = (a) => AUDIENCE[a] ?? EMPTY;
// on a phone the article list keeps only the title, Status and Open; the rest folds under the title (#931)
export const PHONE_HIDDEN = "tw:hidden tw:sm:table-cell";
export function articleSubline(row, now = new Date(), zone = viewerZone()) {
  return [topicWords(row?.topic), audienceWords(row?.audience), row?.updated_at ? whenWords(row.updated_at, now, zone) : null]
    .filter((x) => x && x !== EMPTY).join(", ");
}

// an article's status, as a chip
export function articleChip(row) {
  if (!row) return { tone: "neutral", text: EMPTY };
  if (row.status === "archived") return { tone: "neutral", text: "Archived" };
  if (row.status === "draft") return { tone: "neutral", text: "Draft" };
  if (row.has_draft) return { tone: "warning", text: "Published, draft waiting" };
  return { tone: "success", text: "Published" };
}
export function countChips(counts) {
  if (!counts) return [];
  const n = (x) => Number(x ?? 0);
  return [
    { tone: "success", text: `${n(counts.published)} published` },
    ...(n(counts.draft) ? [{ tone: "warning", text: `${n(counts.draft)} ${n(counts.draft) === 1 ? "draft" : "drafts"} waiting` }] : []),
    ...(n(counts.archived) ? [{ tone: "neutral", text: `${n(counts.archived)} archived` }] : []),
  ];
}
// the topics with how many articles each, for the filter (All topics first)
export function topicFilters(rows) {
  const by = new Map();
  for (const r of rows ?? []) by.set(r.topic, (by.get(r.topic) ?? 0) + 1);
  const keys = [...by.keys()].sort((a, b) => (TOPIC_KEYS.indexOf(a) + 1 || 99) - (TOPIC_KEYS.indexOf(b) + 1 || 99) || String(a).localeCompare(String(b)));
  return [["", "All topics", (rows ?? []).length], ...keys.map((k) => [k, topicWords(k), by.get(k)])];
}

// times, US style, in the admin's own display zone
export function whenWords(at, now = new Date(), zone = viewerZone()) {
  if (!at) return EMPTY;
  const d = new Date(at);
  if (Number.isNaN(d.getTime())) return EMPTY;
  const day = (x) => formatInstant(x, zone, { style: "date" });
  const time = formatInstant(d, zone, { style: "time" }) || EMPTY;
  return day(d) === day(now) ? `Today, ${time}` : `${formatInstant(d, zone, { style: "monthDay" }) || EMPTY}, ${time}`;
}

// one line of the version history
const ACTION = { draft_saved: "Draft saved", archived: "Archived", restored: "Restored into the draft", seeded: "First version" };
export function versionWords(v) {
  if (!v) return EMPTY;
  if (v.action === "published") return `Published, version ${v.version}`;
  return ACTION[v.action] ?? EMPTY;
}
export const versionBy = (v) => (v?.action === "seeded" && !v.by ? "From the help library" : v?.by || "Zella Voice team");
// a published version (or the first one) can come back into the draft; the history keeps each version's published words
export const canRestore = (v) => Boolean(v && v.id && (v.action === "published" || v.action === "seeded"));

// the server's refusals, in words (each with Try again where trying again can help)
const ERRORS = {
  NOT_ALLOWED: "You don't have access to this.",
  not_allowed: "You don't have access to this.",
  OWNER_ONLY: "Only a Zella Voice owner can do this.",
  BAD_ARTICLE: "Check the article: a title of up to 120 characters, words of up to 20,000, a topic, and no card numbers or keys.",
  SLUG_TAKEN: "An article with this title already exists. Change the title and try again.",
  NOTHING_TO_PUBLISH: "There is no draft to publish.",
  NOT_FOUND: "This article isn't there any more. Go back to the list.",
  PROTECTED: "This rule is always on and can't be changed here.",
  BAD_SETTING: "Check the values: a greeting of up to 300 characters, a wait of up to 120, up to 6 quick questions of up to 60 characters, and limits within their range.",
  BAD_TEST: "Write a question of up to 500 characters and try again.",
  bad_test: "Write a question of up to 500 characters and try again.",
  rate_limited: "That's a lot of tests in a short time. Wait a few minutes and try again.",
};
export const TRY_AGAIN = "Something went wrong. Try again.";
export function codeOf(error) {
  const m = String(error?.code ?? error?.message ?? "").match(/^([A-Za-z_]+)/);
  return m ? m[1] : null;
}
export const errorWords = (error) => ERRORS[codeOf(error)] ?? TRY_AGAIN;

// a new article's address, from its title (the server checks it again)
export function slugFrom(title) {
  const s = String(title ?? "").toLowerCase().normalize("NFKD").replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "").slice(0, 60).replace(/-+$/g, "");
  return /^[a-z0-9][a-z0-9-]{1,60}$/.test(s) ? s : null;
}

// what an article form may send; null when it is fine, else the words to show
const CARD = /\d(?:[ .-]?\d){12,}/;
const KEY = /(sk|rk|pk)_(live|test)_[A-Za-z0-9]|whsec_[A-Za-z0-9]/;
export function articleProblem(form, isNew) {
  const title = String(form?.title ?? "").trim(), body = String(form?.body ?? "").trim();
  if (!title) return "Write a title.";
  if (title.length > 120) return "Keep the title to 120 characters.";
  if (!body) return "Write the words the assistant reads.";
  if (body.length > 20000) return "Keep the words to 20,000 characters.";
  if (!form?.topic || !/^[a-z][a-z_]{1,30}$/.test(form.topic)) return "Pick a topic.";
  if (!AUDIENCE[form?.audience ?? "everyone"]) return "Pick who sees it.";
  if (CARD.test(title) || KEY.test(title) || CARD.test(body) || KEY.test(body)) return "Take out the long number or key: the library is public.";
  if (isNew && !slugFrom(title)) return "Use letters or numbers in the title.";
  return null;
}

// the editor's state of an article from the server: the draft when there is one, else the published words
export function editorForm(article) {
  if (!article) return { topic: "", audience: "everyone", title: "", body: "", sourceNote: "" };
  return { topic: article.topic ?? "", audience: article.audience ?? "everyone", title: article.draft_title ?? article.title ?? "",
    body: article.draft_body ?? article.body ?? "", sourceNote: article.source_note ?? "" };
}
export function editorDirty(article, form) {
  const base = editorForm(article);
  return ["topic", "audience", "title", "body"].some((k) => String(base[k] ?? "").trim() !== String(form?.[k] ?? "").trim());
}
export function editorHeading(article) {
  if (!article) return { title: "New article", note: "Saved as a draft. The assistant uses it only once a Zella Voice owner publishes it.", chips: [{ tone: "neutral", text: "Draft" }] };
  const chips = [];
  if (article.status === "published") chips.push({ tone: "success", text: `Published, version ${article.version}` });
  if (article.status === "archived") chips.push({ tone: "neutral", text: "Archived" });
  if (article.has_draft || article.status === "draft") chips.push({ tone: "warning", text: "Draft" });
  const note = article.status === "archived" ? "The assistant doesn't use this article. Saving a draft brings it back as a draft."
    : article.status === "published" && article.has_draft ? `Version ${article.version} is published. Your draft is not used by the assistant until a Zella Voice owner publishes it.`
      : article.status === "published" ? `Version ${article.version} is what the assistant reads.`
        : "A draft. The assistant uses it only once a Zella Voice owner publishes it.";
  return { title: article.draft_title ?? article.title ?? EMPTY, note, chips };
}
export const canPublish = (article, isOwner) => Boolean(isOwner && article && (article.has_draft || article.status === "draft"));
export const canArchive = (article, isOwner) => Boolean(isOwner && article && article.status !== "archived");

// the Behavior tab
export const CRITICAL = [
  ["billing", "Billing problems", "A double or unknown charge, a refund or a dispute"],
  ["upset", "Upset or cancelling", "Plainly angry, or wants to cancel"],
  ["service", `${RECEPTIONIST} or calls not working`, "A live business's calls failing"],
  ["repeated_error", "A step failing again and again", "The same signup step failing 3 times"],
];
export const LOCKED = [
  ["A card number sent, or a security worry", "Hidden and never kept"],
  ["A threat of harm", "Always urgent"],
];
export const DEFAULT_PROTECTED = ["Every assistant message is labeled AI", "Never shares anything about another business",
  "Card numbers are hidden and never kept", "Threats call the team at once", "Abusive messages get a polite answer and are flagged"];
export const DEFAULT_GREETING = "Hi, I'm the Zella Voice assistant. Ask me anything about Zella Voice.";
export const DEFAULT_WAIT = "Usually 5 to 10 minutes.";
export const DEFAULT_CHIPS = [`What does ${RECEPTIONIST} do?`, "Which plan fits me?", "Why is my card held?", "I'm stuck on this step"];
const str = (v) => (typeof v === "string" ? v : null);

// the form from the server's settings (a setting never saved shows the default the chat uses)
export function settingsForm(s) {
  const rules = s?.critical_rules && typeof s.critical_rules === "object" ? s.critical_rules : {};
  return {
    greeting: str(s?.greeting) ?? DEFAULT_GREETING,
    // a saved list is kept as it is, an empty one too (the server accepts [] and the chat then shows none)
    chips: Array.isArray(s?.chips) ? s.chips.filter((c) => typeof c === "string") : [...DEFAULT_CHIPS],
    wait_text: str(s?.wait_text) ?? DEFAULT_WAIT,
    abuse_threshold: Number(s?.abuse_threshold ?? 3),
    max_misses: Number(s?.max_misses ?? 2),
    critical_rules: Object.fromEntries(CRITICAL.map(([k]) => [k, rules[k] !== false])),
    model: str(s?.model) ?? "",
  };
}
const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
// only what changed is sent; the model only when it changed (and only an owner may change it)
export function settingsChanges(saved, form) {
  const base = settingsForm(saved), out = {};
  for (const k of ["greeting", "wait_text"]) if (form[k].trim() !== base[k].trim()) out[k] = form[k].trim();
  if (!same(form.chips, base.chips)) out.chips = form.chips;
  for (const k of ["abuse_threshold", "max_misses"]) if (Number(form[k]) !== base[k]) out[k] = Number(form[k]);
  if (!same(form.critical_rules, base.critical_rules)) out.critical_rules = form.critical_rules;
  if (form.model && form.model !== base.model) out.model = form.model;
  return out;
}
// true while the Behavior form differs from the saved settings (its leave guard, CodeAnt on #931)
export function settingsDirty(saved, form) {
  if (!saved || !form) return false;
  return Object.keys(settingsChanges(saved, form)).length > 0;
}
// Behavior errors, each kept by its field so it shows next to it (#931); settingsProblem is the first one
export function settingsErrors(form) {
  const g = String(form?.greeting ?? "").trim(), w = String(form?.wait_text ?? "").trim(), out = {};
  if (!g || g.length > 300) out.greeting = "Write a greeting of up to 300 characters.";
  if (!w || w.length > 120) out.wait_text = "Write the wait in up to 120 characters.";
  const a = Number(form?.abuse_threshold), m = Number(form?.max_misses);
  if (!Number.isInteger(a) || a < 1 || a > 10) out.abuse_threshold = "Abusive messages before the pause: a whole number from 1 to 10.";
  if (!Number.isInteger(m) || m < 1 || m > 5) out.max_misses = "Answers it couldn't give: a whole number from 1 to 5.";
  return out;
}
export function settingsProblem(form) {
  const e = settingsErrors(form);
  return Object.values(e)[0] ?? null;
}
// the Behavior fields in screen order, by the key their error is kept under
export const FIELD_IDS = [["greeting", "ha-greeting"], ["chips", "ha-chip"], ["wait_text", "ha-wait"], ["abuse_threshold", "ha-abuse"], ["max_misses", "ha-misses"]];
export function firstInvalidField(errors) {
  const hit = FIELD_IDS.find(([k]) => errors?.[k]);
  return hit ? hit[1] : null;
}
// the quick questions: up to 6, each 1 to 60 characters, no repeats
export function addChip(list, text) {
  const t = String(text ?? "").trim();
  if (!t) return { list, problem: "Write the question first." };
  if (t.length > 60) return { list, problem: "Keep a quick question to 60 characters." };
  if (list.length >= 6) return { list, problem: "Up to 6 quick questions." };
  if (list.some((c) => c.toLowerCase() === t.toLowerCase())) return { list, problem: "That question is already there." };
  return { list: [...list, t], problem: null };
}
export const removeChip = (list, text) => list.filter((c) => c !== text);

// the Test tab
const STEPS = [["", "No signup step"], ["account", "Step 1 of 9, Account"], ["consent", "Step 2 of 9, Your calls"], ["business", "Step 3 of 9, Business"],
  ["teach", `Step 4 of 9, Teach ${RECEPTIONIST}`], ["voice", "Step 5 of 9, Receptionist"], ["plan", "Step 6 of 9, Plan"], ["review", "Step 7 of 9, Review"],
  ["pay", "Step 8 of 9, Payment"], ["setup", "Step 9 of 9, Setup"], ["waiting", "Waiting for review"]];
export const TEST_STEPS = STEPS;
export const TEST_SOURCES = [["draft", "Published, plus the drafts"], ["published", "Published only"]];
const REASON = { asked_for_person: "Asked for a person", critical_billing: "Critical: billing", critical_security: "Critical: security",
  critical_upset: "Critical: upset", critical_service: "Critical: calls not working", critical_repeated_error: "Critical: repeated error",
  critical_threat: "Critical: threat", cannot_answer: "Couldn't answer" };
export const reasonWords = (r) => REASON[r] ?? "Goes to the team";
const STEP_NAMES = Object.fromEntries(STEPS.filter(([k]) => k).map(([k, v]) => [k, v.replace(/^Step \d of 9, /, "")]));
// the test's result: a chip, the words shown in the assistant's bubble (when there are any) and a note
export function testResult(out) {
  const o = out?.outcome;
  if (!o) return null;
  switch (o.kind) {
    case "reply": return { tone: "success", chip: "Answered", text: o.text,
      buttons: (o.actions ?? []).map((a) => (a.kind === "open_plans" ? "Compare the plans" : a.kind === "go_step" && STEP_NAMES[a.step] ? `Go to ${STEP_NAMES[a.step]}` : null)).filter(Boolean) };
    case "unsure": return { tone: "warning", chip: "Not sure", text: o.text || null, note: "In a chat, a second answer like this calls the team." };
    case "handover": return { tone: "danger", chip: reasonWords(o.reason), text: o.text || null,
      note: out.called === false ? "The rules sent this to the team before any AI call." : "In a chat, this calls the team." };
    case "abusive": return { tone: "warning", chip: "Abusive language", text: null, note: "In a chat, the assistant answers politely and the message is flagged." };
    case "threat": return { tone: "danger", chip: "Critical: threat", text: null, note: "In a chat, the team is called at once with an urgent alert." };
    case "failed":
      if (o.why === "not_configured") return { tone: "neutral", chip: "Not set up yet", text: null, note: "Add the AI provider key in Supabase and pick a model on the Behavior tab. Nothing was called." };
      if (o.why === "nothing_to_answer") return { tone: "neutral", chip: "Nothing to answer", text: null, note: "Write a question and try again." };
      return { tone: "danger", chip: "No answer", text: null, note: "The AI service didn't answer. Try again." };
    default: return { tone: "neutral", chip: "No answer", text: null, note: TRY_AGAIN };
  }
}
export const articleStateChip = (state) => (state === "draft" ? { tone: "warning", text: "Draft" } : { tone: "success", text: "Published" });
export const testProblem = (q) => (!String(q ?? "").trim() ? "Write a question." : String(q).length > 500 ? "Keep the question to 500 characters." : null);

// CodeAnt on #931 (5006254260): the model picker's choices. Once a model is saved there is no empty choice (the server
// refuses ""); before that, the empty one is a disabled placeholder. A saved model no longer on the approved list is
// still shown, so the picker never goes blank.
export function modelOptions(models, savedModel) {
  const list = Array.isArray(models) ? models.filter((m) => typeof m === "string" && m) : [];
  const saved = typeof savedModel === "string" && savedModel ? savedModel : "";
  const values = [...new Set([...list, ...(saved ? [saved] : [])])];
  const opts = values.map((m) => ({ value: m, label: m }));
  return saved ? opts : [{ value: "", label: list.length ? "Not picked yet" : "No approved models yet", disabled: true }, ...opts];
}

// CodeAnt on #931 (5006255808): Archive's confirmation, which says unsaved edits are lost, like Restore's
export function archiveWords(dirty) {
  const rest = "The assistant stops using it from the next question. You can bring it back by saving a draft and publishing it.";
  return dirty ? `You have unsaved changes. Archiving discards them. ${rest}` : rest;
}
