// The Setup builder's live preview (admin redesign screen 3): how a call will sound, built only from what the admin has
// entered (the greeting exactly as stored, the hours, the services), the status pill and the go-live count. Nothing
// here is invented (NN-7, AI-1): what isn't entered yet is said plainly instead. Pure; tested in
// web/tests/setupBuilder.test.mjs.
import { clock } from "../schedulingLogic.js";
import { stageLabel, stageTone } from "../ownerFormat.js";

const MISSING = {
  greeting: "Add a greeting to hear how a call starts.",
  hours: "Add opening hours to hear how closed days sound.",
  services: "Add services to hear how they are described.",
};
const SHOWN = 3;

// "A", "A and B", "A, B and C", "A, B, C and 2 more" (no serial comma)
function listOf(names) {
  const head = names.slice(0, SHOWN);
  const rest = names.length - head.length;
  if (rest > 0) return `${head.join(", ")} and ${rest} more`;
  return head.length > 1 ? `${head.slice(0, -1).join(", ")} and ${head.at(-1)}` : head[0];
}

function hoursLines(hours, days) {
  const open = days.find(([d]) => !hours?.[d]?.closed && hours?.[d]?.open && hours?.[d]?.close);
  if (!open) return [{ who: "missing", text: MISSING.hours }];
  const [day, dayName] = open;
  const when = `On ${dayName} we're open from ${clock(hours[day].open)} to ${clock(hours[day].close)}.`;
  const closed = days.find(([d]) => hours?.[d]?.closed);
  if (closed) {
    return [{ who: "caller", text: `Are you open on ${closed[1]}?` }, { who: "ai", text: `We're closed on ${closed[1]}. ${when}` }];
  }
  return [{ who: "caller", text: "When are you open?" }, { who: "ai", text: when }];
}

// greeting: the stored greeting; hours: { mon: { closed, open, close } }; services: [{ name }]; days: DAYS
// (wizard/options.js); servicesWord: the business's word for services. Returns [{ who: "ai" | "caller" | "missing", text }].
export function callPreview({ greeting, hours, services, days, servicesWord = "Services" }) {
  const lines = [];
  const said = String(greeting ?? "");
  lines.push(said.trim() ? { who: "ai", text: said } : { who: "missing", text: MISSING.greeting });
  lines.push(...hoursLines(hours, days));
  const names = (services ?? []).map((s) => String(s?.name ?? "").trim()).filter(Boolean);
  if (names.length) {
    lines.push({ who: "caller", text: `What ${String(servicesWord).toLowerCase()} do you offer?` }, { who: "ai", text: `We offer ${listOf(names)}.` });
  } else {
    lines.push({ who: "missing", text: MISSING.services });
  }
  return lines;
}

// rows: reviewRows(...).rows from saved data (the Review step's own checks); saved: whether the business exists yet
export function goLiveCount(rows, saved) {
  if (!saved || !rows?.length) return "Not checked yet";
  return `${rows.filter((r) => r.ok).length} of ${rows.length} checks done`;
}

// The pill on the business card, from the saved onboarding status. A draft names the step the wizard opens at (nextLabel,
// from resumeKey on what is saved), so the card and the rail never disagree; without it, the status ladder's guess.
const FINISHED = ["testing", "ready", "active"];
export function previewStatus(status, saved, nextLabel) {
  if (!saved) return { label: "Not saved yet", tone: "neutral" };
  const tone = stageTone(status);
  if (nextLabel && !FINISHED.includes(status) && tone === "warning") return { label: `Draft, next step: ${nextLabel.replace(/ & /g, " and ")}`, tone };
  // "Live" only after go live is recorded (SETUP_COPY_DECK.md); an active workspace may still have its receptionist off
  if (status === "active") return { label: "Workspace active", tone };
  return { label: stageLabel(status).replace(/ & /g, " and "), tone };
}
