// Settings pages that repeated a menu page were removed (admin dashboard review, 29 Nov 2026). Their old addresses
// open the page that has them now, so saved links keep working. A key without a page is a removed category: any of
// its old pages, and the category itself, go to that page. Pure: tested in web/tests/settingsMoved.test.mjs.
export const MOVED = {
  "tenants/all": "/businesses", "tenants/lifecycle": "/businesses", "tenants/details": "/businesses",
  "users/admins": "/users",
  "billing/invoices": "/plans", "billing/refunds": "/plans",
  "ai/registry": "/agents",
  offers: "/offers",
  support: "/operations",
};

// Where /settings/<section>/<sub> now lives, or null when it is still a Settings page.
export function movedTo(section, sub) {
  if (!section) return null;
  if (sub && MOVED[`${section}/${sub}`]) return MOVED[`${section}/${sub}`];
  return MOVED[section] ?? null;
}
