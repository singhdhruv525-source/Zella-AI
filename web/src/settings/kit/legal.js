// The legal documents in words, and their steps (Settings, Legal). Pure: tested in web/tests/settingsKit.test.mjs.
export const LEGAL_LABELS = Object.freeze({ terms: "Terms of Service", privacy: "Privacy Policy", acceptable_use: "Acceptable Use Policy", dpa: "Data Processing Agreement", cookies: "Cookie Policy", ai_disclosure: "AI disclosure", recording_consent: "Recording and consent" });
export const LEGAL_KINDS = Object.freeze(Object.keys(LEGAL_LABELS));
export const LEGAL_STEPS = Object.freeze([["draft", "Draft"], ["in_review", "In review"], ["published", "Published"], ["retired", "Retired"]]);
// the next step from each status, as the server allows it (owner-provision-business settings.ts legal_transition)
export const NEXT_STEPS = Object.freeze({ draft: [["in_review", "Send for review"]], in_review: [["draft", "Back to draft"], ["published", "Publish"]], published: [["retired", "Retire"]] });

// How many versions are published, and how many wait (drafts and those in review).
export function legalSummary(docs) {
  const list = Array.isArray(docs) ? docs : [];
  return {
    published: list.filter((d) => d.status === "published").length,
    waiting: list.filter((d) => d.status === "draft" || d.status === "in_review").length,
  };
}
// What a kind's card says about accepting it: the published version's rule (a newer draft may differ), or that none is
// published yet.
export function legalAcceptanceText(docs, kind) {
  const live = (Array.isArray(docs) ? docs : []).find((d) => d.kind === kind && d.status === "published");
  if (!live) return "No version is published yet.";
  return live.requires_acceptance ? "Business owners must accept the published version." : "Business owners don't need to accept the published version.";
}
