// An industry's identity in the admin (admin redesign "industry spaces", 1 Dec 2026): its tint, deep, ink and picture.
// The database holds the one definition (sql/zella_industry_identity.sql: the column default, the picture list in
// zella_industry_identity_valid and zella_contrast_ratio); this file mirrors it for drawing and previews, and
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

const channel = (v) => (v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4);
const luminance = (hex) => {
  const [r, g, b] = [1, 3, 5].map((k) => channel(parseInt(hex.slice(k, k + 2), 16) / 255));
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
};

// WCAG 2.2 contrast ratio of two #RRGGBB colours, unrounded (as zella_contrast_ratio): compare this with 4.5, never a
// rounded copy, or 4.496:1 would pass as 4.50
export function contrastRatio(a, b) {
  const [hi, lo] = [luminance(a), luminance(b)].sort((x, y) => y - x);
  return (hi + 0.05) / (lo + 0.05);
}

// The ratio as shown, to 2 places and cut rather than rounded up, so a failing ratio never reads as 4.50
export const contrastLabel = (ratio) => (Math.floor(ratio * 100) / 100).toFixed(2);

// A failed save of an industry's colors, in words, from the database's error code (sql/zella_industry_identity.sql and
// zella_admin_require). Anything else gets one plain line, never the server's own text (UX-10, SEC-14).
const SAVE_ERRORS = Object.freeze({
  CONTRAST_TOO_LOW: "The colors weren't saved. The text color is too light on this background to read. Choose a darker text color or a lighter background.",
  INVALID_IDENTITY: "The colors weren't saved. A color or the picture isn't valid. Check them and try again.",
  NOT_ALLOWED: "The colors weren't saved. Only Zella Voice admins who can configure the platform can change an industry's colors.",
  NOT_FOUND: "The colors weren't saved. This industry no longer exists. Reload the page.",
});
export function identitySaveError(error) {
  const code = String(error?.message ?? "").split(":")[0].trim();
  if (Object.hasOwn(SAVE_ERRORS, code)) return SAVE_ERRORS[code];
  return "The colors weren't saved. Try again, or contact Zella Voice support if it keeps happening.";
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
