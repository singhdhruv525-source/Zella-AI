// An industry's identity in the admin (admin redesign "industry spaces", 1 Dec 2026): its tint, deep, ink and picture.
// The database holds the one definition (sql/zella_industry_identity.sql: the column default, the picture list in
// zella_industry_identity_valid); this file mirrors it for drawing and previews, and
// web/tests/spacesIdentity.test.mjs fails if the two drift. Pure.

export const DEFAULT_IDENTITY = Object.freeze({ tint: "#F1EFEA", deep: "#C9C5BC", ink: "#3B3F4C", art: "generic" });

export const ART_KEYS = Object.freeze([
  "salon", "spa", "dental", "health", "plumbing", "electrical", "hvac", "cleaning", "home", "landscaping", "pest", "vet",
  "fitness", "legal", "finance", "insurance", "realestate", "property", "restaurant", "hospitality", "travel", "auto",
  "education", "childcare", "photo", "retail", "professional", "generic",
]);

const HEX = /^#[0-9A-Fa-f]{6}$/;

// the industry's identity, or the default when it has none or it isn't valid (never a blank or broken colour)
export function identityOf(industry) {
  const i = industry?.identity;
  if (!i || typeof i !== "object") return DEFAULT_IDENTITY;
  const keys = Object.keys(i).sort().join(",");
  if (keys !== "art,deep,ink,tint" || ![i.tint, i.deep, i.ink].every((c) => HEX.test(String(c))) || !ART_KEYS.includes(i.art)) {
    return DEFAULT_IDENTITY;
  }
  return { tint: i.tint, deep: i.deep, ink: i.ink, art: i.art };
}

// A failed save of an industry's picture (its colors are no longer edited, D-287), in words, from the database's error code (sql/zella_industry_identity.sql and
// zella_admin_require). Anything else gets one plain line, never the server's own text (UX-10, SEC-14).
const SAVE_ERRORS = Object.freeze({
  // the stored colors are sent back unchanged, so these two mean the stored identity itself fails the database's check
  CONTRAST_TOO_LOW: "The picture wasn't saved. This industry's stored identity doesn't pass the database's check. Contact Zella Voice support.",
  INVALID_IDENTITY: "The picture wasn't saved. The picture or this industry's stored identity isn't valid. Reload the page and try again.",
  NOT_ALLOWED: "The picture wasn't saved. Only Zella Voice admins who can configure the platform can change an industry's picture.",
  NOT_FOUND: "The picture wasn't saved. This industry no longer exists. Reload the page.",
});
export function identitySaveError(error) {
  const code = String(error?.message ?? "").split(":")[0].trim();
  if (Object.hasOwn(SAVE_ERRORS, code)) return SAVE_ERRORS[code];
  return "The picture wasn't saved. Try again, or contact Zella Voice support if it keeps happening.";
}

// How a screen draws an industry (owner, 13 Dec 2026: "no more colors for industries", D-283): every industry in the
// same Zella Voice palette, told apart by its own icon. The stored colours stay as data for the colour editor.
const PALETTE = Object.freeze({ tint: "var(--zella-subtle)", deep: "var(--zella-border)", ink: "var(--zella-text)" });
// Idempotent: IndustryArt and IndustryBadge call it on what they are given, and most callers already pass its result.
export function displayIdentity(industry) {
  const i = industry?.identity;
  const drawn = i && typeof i === "object" && i.tint === PALETTE.tint && i.deep === PALETTE.deep && i.ink === PALETTE.ink
    && ART_KEYS.includes(i.art);
  return { ...PALETTE, art: drawn ? i.art : identityOf(industry).art };
}

// The Material Symbols icon for each industry picture (D-283: industries are told apart by an icon, not a colour).
const ICONS = Object.freeze({
  salon: "content_cut", spa: "spa", dental: "dentistry", health: "medical_services", plumbing: "plumbing",
  electrical: "electrical_services", hvac: "hvac", cleaning: "cleaning_services", home: "home_repair_service",
  landscaping: "yard", pest: "pest_control", vet: "pets", fitness: "fitness_center", legal: "gavel",
  finance: "account_balance", insurance: "shield", realestate: "real_estate_agent", property: "apartment",
  restaurant: "restaurant", hospitality: "hotel", travel: "flight", auto: "directions_car", education: "school",
  childcare: "child_care", photo: "photo_camera", retail: "storefront", professional: "work", generic: "category",
});
export function industryIcon(art) {
  return Object.hasOwn(ICONS, art) ? ICONS[art] : "category";
}
