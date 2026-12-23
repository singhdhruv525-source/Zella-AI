// The AI receptionist step's summary rows (owner approved mock-up create-receptionist, layout C, 16 Dec 2026): one line
// for each part, in the business's own words, and which part needs attention. Pure, so it is tested without a browser.
import { CAPABILITIES, ESCALATION_TRIGGERS, PERSONALITIES, POLICIES, TRANSFER_TYPES } from "./receptionistOptions.js";
import { phoneShown } from "./teamStep.js";

// replies to customers' texts are set on the Automations step (owner, 15 Dec 2026), so the tick isn't offered here; a
// business that already has it keeps it saved as it is
export const HIDDEN_CAPABILITIES = new Set(["handle_sms"]);
export const SHOWN_CAPABILITIES = CAPABILITIES.filter(([key]) => !HIDDEN_CAPABILITIES.has(key));

const lower = (s) => s.charAt(0).toLowerCase() + s.slice(1);
const plural = (n, one, many) => `${n} ${n === 1 ? one : many}`;
const lines = (text) => String(text ?? "").split("\n").map((l) => l.trim()).filter(Boolean);

export function styleSummary(value) {
  const t = PERSONALITIES.find(([key]) => key === value?.personality);
  return t ? `${t[1]} tone: ${lower(t[2])}. The AI model is chosen in this part.` : "No tone chosen yet. The AI model is chosen in this part.";
}

export function actionsSummary(value) {
  const on = SHOWN_CAPABILITIES.filter(([key]) => (value?.capabilities ?? []).includes(key));
  if (!on.length) return `None of ${SHOWN_CAPABILITIES.length} selected.`;
  return `${on.length} of ${SHOWN_CAPABILITIES.length}: ${on.map(([, label]) => lower(label)).join(", ")}.`;
}

export function transferSummary(value) {
  const e = value?.escalation ?? {};
  const reasons = (e.triggers ?? []).filter((t) => ESCALATION_TRIGGERS.some(([key]) => key === t)).length;
  const to = TRANSFER_TYPES.find(([key]) => key === e.transferTo?.type)?.[1] ?? "nobody chosen";
  const name = String(e.transferTo?.name ?? "").trim();
  const phone = e.transferTo?.phone ? phoneShown(e.transferTo.phone) : "";
  const never = lines(value?.restrictions).length;
  return `${plural(reasons, "reason", "reasons")} to transfer, to ${lower(to)}${name ? ` (${name})` : ""}${phone ? ` at ${phone}` : ""}. ${plural(never, "thing", "things")} it must never say.`;
}

export function knowledgeSummary(value) {
  const faqs = (value?.faqs ?? []).filter((f) => String(f.question ?? "").trim()).length;
  const policies = POLICIES.filter(([key]) => String(value?.policies?.[key] ?? "").trim()).length;
  const notes = [value?.instructions, value?.bookingNotes].filter((t) => String(t ?? "").trim()).length;
  return `${plural(faqs, "FAQ", "FAQs")}, ${plural(policies, "policy", "policies")}${notes ? `, ${plural(notes, "note", "notes")}` : ""}. Optional now; the owner can add more later.`;
}

// the part a problem belongs to, so its row says Needs attention: the transfer number, an FAQ without an answer, an
// AI model change not saved yet. phoneProblem is the wizard's own phone check (validatePhone).
export function problemParts(value, { modelDirty = false, phoneProblem = () => "" } = {}) {
  const out = new Set();
  if (modelDirty) out.add("style");
  if (phoneProblem(value?.escalation?.transferTo?.phone)) out.add("transfer");
  if ((value?.faqs ?? []).some((f) => String(f.question ?? "").trim() && !String(f.answer ?? "").trim())) out.add("knowledge");
  return out;
}

// the side panel stays open while the AI model has an unsaved choice: closing it would drop the choice (CodeAnt, #849)
export function panelCloseBlock({ modelDirty }) {
  return modelDirty ? "The AI model has unsaved changes. Select Save model to save it, or the Cancel next to Save model to undo it, before closing." : null;
}
