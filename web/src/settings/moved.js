// Settings pages that repeated a menu page were removed (admin dashboard review, 29 Nov 2026). Their old addresses
// open the page that has them now, so saved links keep working. A key without a page is a removed category: any of
// its old pages, and the category itself, go to that page. Pure: tested in web/tests/settingsMoved.test.mjs.
export const MOVED = {
  "tenants/all": "/businesses", "tenants/lifecycle": "/businesses", "tenants/details": "/businesses",
  "users/admins": "/users",
  "billing/invoices": "/plans", "billing/refunds": "/plans",
  // AI and phone (owner decision AP1): one area; Settings keeps only the provider keys (ai/keys)
  "ai/registry": "/ai-phone/receptionists", "ai/providers": "/ai-phone/receptionists", "ai/configuration": "/ai-phone/receptionists",
  "ai/testing": "/ai-phone/quality", "ai/guardrails": "/ai-phone/receptionists",
  "voice/providers": "/ai-phone/providers", "voice/numbers": "/ai-phone/numbers", "voice/usage": "/ai-phone/providers", "voice/costs": "/ai-phone/providers",
  "voice/limits": "/plans", voice: "/ai-phone",
  offers: "/offers",
  support: "/operations",
};

// Where /settings/<section>/<sub> now lives, or null when it is still a Settings page.
export function movedTo(section, sub) {
  if (!section) return null;
  // Own keys only, so a section named like an Object property ("constructor") isn't read as a destination.
  const page = sub ? `${section}/${sub}` : null;
  if (page && Object.hasOwn(MOVED, page)) return MOVED[page];
  return Object.hasOwn(MOVED, section) ? MOVED[section] : null;
}
