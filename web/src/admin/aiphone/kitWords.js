// Pure words of the AI and phone views in the UI Kit (no imports, so they are tested without a browser).

// the old status tones in the kit's badge tones
export const TONE = { ok: "success", amb: "warning", red: "danger", grey: "neutral", w: "warning", info: "info", on: "success", off: "neutral" };
export const toneOf = (t) => TONE[t] ?? "neutral";

// the providers on Today's status card, named with their role; unknown is never shown as working (owner, 20 Dec 2026)
export const PROVIDER_NAME = { vapi: "Vapi, the voice provider", telnyx: "Telnyx, the phone carrier" };
export function providerWord(p, checksLive) {
  if (checksLive !== true) return ["Not checked", "grey"];
  if (p?.ok === true) return ["Working", "ok"];
  if (p?.ok === false) return ["Down", "red"];
  return ["Unknown", "grey"];
}
