// The AI model card on a business's AI receptionist tab (sql/zella_business_ai_model.sql, owner, 14 Dec 2026, D-295).
// Pure helpers: what the card shows from zella_business_model_get, and the server's refusals in plain words. The
// server decides everything (who may save, which models may be chosen); this only describes its answer (NN-6, UX-3).

const DATE = new Intl.DateTimeFormat("en-US", { month: "short", day: "numeric", year: "numeric", timeZone: "UTC" });
const day = (iso) => (iso ? DATE.format(new Date(iso)) : "");

// One row per model the owner may consider. "" is the platform default, always first. A model can be chosen only when
// its latest test calls passed; the default row is always available. The default row follows the platform default
// wherever it moves; today's default model is also listed on its own, so a business can be kept on it on purpose.
// A model's name as people read it (owner, 16 Dec 2026: "ai model name should be antropics"): an Anthropic model by
// Anthropic's own product name ("Claude Sonnet 5 by Anthropic"), worked out from the model's name in the approved list
// (words capitalized, version parts joined by a point), never a technical name on screen. Others keep their name.
export function modelName(value) {
  const v = String(value ?? "").trim();
  const m = /^claude-([a-z]+)-(\d+(?:-\d+)*)$/i.exec(v);
  if (!m) return v;
  return `Claude ${m[1].charAt(0).toUpperCase()}${m[1].slice(1).toLowerCase()} ${m[2].split("-").join(".")} by Anthropic`;
}

export function modelRows(data) {
  const choices = Array.isArray(data?.choices) ? data.choices : [];
  const def = data?.default ?? null;
  const rows = [{
    value: "", label: def ? `Platform default (${modelName(def)})` : "Platform default",
    note: "Follows the platform default, now and if it changes later", tone: "neutral", badge: "Default", selectable: true,
  }];
  for (const c of choices) {
    const passed = c.eval_state === "passed";
    rows.push({
      value: c.value, label: modelName(c.value),
      note: c.is_default ? "Today's platform default. Choosing it here keeps this business on it; it stays on it if the platform default changes" : "",
      tone: passed ? "success" : c.eval_state === "failed" ? "danger" : "warning",
      badge: passed ? `Passed ${day(c.eval_at)}` : c.eval_state === "failed" ? `Failed ${day(c.eval_at)}` : "Test calls not run yet",
      selectable: passed,
    });
  }
  return rows;
}

// What calls use now, in one sentence.
export function modelStatus(data) {
  const def = data?.default ?? null;
  const defText = def ? `the platform default (${modelName(def)})` : "the platform default";
  if (!data?.chosen) return def ? `Calls use ${defText}.` : "No platform model is set yet, so calls can't use one. Set it under AI and phone.";
  if (data.chosen_in_use) return `Calls use ${modelName(data.chosen)}, chosen for this business.`;
  const why = `${modelName(data.chosen)} was chosen for this business but is not in use: its latest test calls failed or it was taken off the list.`;
  return def ? `${why} Calls use ${defText}.` : `${why} No platform model is set either, so calls can't use one. Set it under AI and phone.`;
}

const REFUSALS = {
  OWNER_REQUIRED: "Only a Zella Voice owner can choose a business's AI model. Nothing was changed.",
  NOT_ALLOWED: "You don't have permission to see this business's AI model.",
  REASON_REQUIRED: "Write a short reason (at least 3 characters). Nothing was changed.",
  NOT_IN_ALLOWED_LIST: "That model is not on the allowed list. Nothing was changed.",
  NEEDS_PASSING_EVAL: "That model has no passing test calls, so it can't be used yet. Nothing was changed.",
  UNCHANGED: "That model is already chosen. Nothing was changed.",
  BUSINESS_NOT_FOUND: "This business was not found. Nothing was changed.",
};

export function modelError(error) {
  const msg = String(error?.message ?? error ?? "");
  const code = Object.keys(REFUSALS).find((k) => msg.includes(k));
  if (code) return REFUSALS[code];
  if (/zella_business_model_(get|save)/.test(msg) && /(does not exist|could not find|schema cache)/i.test(msg)) {
    return "Choosing a model per business isn't available yet: its database update hasn't been applied.";
  }
  return "Something went wrong. We couldn't confirm whether anything was saved; reload to check.";
}

// The company whose models these are, as stored in settings (voice_llm_provider)
const PROVIDERS = { anthropic: "Anthropic" };
export function providerName(data) {
  const p = String(data?.provider ?? "").trim();
  return PROVIDERS[p.toLowerCase()] ?? (p || "Not set");
}

// Whether Save is offered: a model other than the saved one (the save refuses the same one as UNCHANGED) and a reason of
// at least 3 characters. values: the card's form ({ model, reason }, "" is the platform default); chosen: the saved one.
export const modelSaveReady = (values, chosen) => (values.model || "") !== (chosen ?? "") && values.reason.trim().length >= 3;

// The status after a save, from the save's answer ({ chosen, effective }): with no model chosen, effective is the
// platform default calls use now, which may differ from the first read's (CodeAnt on #837)
export function afterModelSave(now, res) {
  const chosen = res?.chosen ?? null;
  const effective = res?.effective ?? null;
  return { ...now, ...(chosen == null ? { default: effective } : {}), chosen, chosen_in_use: chosen != null && effective === chosen };
}
