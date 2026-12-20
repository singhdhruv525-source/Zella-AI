// Admin Settings keeps only what is platform wide (owner, 20 Dec 2026), in six sections: /settings (Platform),
// /settings/rules, /settings/data, /settings/legal, /settings/system and /settings/account. Every older Settings
// address opens the page that has it now, so saved links keep working (the admin dashboard review of 29 Nov 2026 began
// this). A key without a page is a removed category: any of its old pages, and the category itself, go to that page.
// Pure: tested in web/tests/settingsMoved.test.mjs.
export const MOVED = {
  // Platform: details, language and time, branding and maintenance stay; operational rules are Rules now
  "general/profile": "/settings", "general/branding": "/settings", "general/localization": "/settings", "general/maintenance": "/settings",
  "general/operations": "/settings/rules", general: "/settings",
  // Businesses: onboarding and provisioning are on the Businesses page; data lifecycle is Data and privacy
  "tenants/all": "/businesses", "tenants/lifecycle": "/businesses", "tenants/details": "/businesses",
  "tenants/onboarding": "/businesses", "tenants/provisioning": "/businesses", "tenants/data": "/settings/data", tenants: "/businesses",
  // Admins and roles, permissions and the sign in policy: Security, Users and access (owner, 20 Dec 2026)
  "users/admins": "/users", "users/roles": "/users", "users/permissions": "/users", "users/auth": "/users", users: "/users",
  // Plans, limits and billing: Plans and offers; unpaid bills and calling usage rules are there too (owner, 20 Dec 2026)
  "plans/promotions": "/offers", plans: "/plans",
  "billing/invoices": "/plans", "billing/refunds": "/plans", billing: "/plans",
  // AI and phone (owner decision AP1): one area; the provider keys show on Settings, System
  "ai/registry": "/ai-phone/receptionists", "ai/providers": "/ai-phone/receptionists", "ai/configuration": "/ai-phone/receptionists",
  "ai/testing": "/ai-phone/quality", "ai/guardrails": "/ai-phone/receptionists", "ai/keys": "/settings/system", ai: "/ai-phone",
  "voice/providers": "/ai-phone/providers", "voice/numbers": "/ai-phone/numbers", "voice/usage": "/ai-phone/providers", "voice/costs": "/ai-phone/providers",
  "voice/limits": "/plans", voice: "/ai-phone",
  offers: "/offers",
  // Texts and email: Messaging
  "comms/sms": "/messaging/sms", "comms/email": "/messaging/email", "comms/templates": "/messaging/templates", comms: "/messaging",
  // Integrations: the Integrations and Automations pages; app keys and where events come in are on Settings, System
  "integrations/n8n": "/automations", "integrations/monitoring": "/automations", "integrations/oauth": "/settings/system",
  "integrations/webhooks": "/settings/system", integrations: "/integrations",
  // Security and privacy: retention and privacy are Data and privacy, the audit log its own page, the rest System
  "security/retention": "/settings/data", "security/privacy": "/settings/data", "security/audit": "/audit-logs", security: "/settings/system",
  // Alerts: the rules are on Rules; the history is the alerts bell and Operations
  "alerts/history": "/operations", alerts: "/settings/rules",
  // Reports: the weekly report is on Rules; the platform numbers are on Overview (owner, 20 Dec 2026)
  "analytics/reporting": "/settings/rules", analytics: "/",
  // Legal is one section now: its old pages open it
  "legal/documents": "/settings/legal", "legal/versions": "/settings/legal", "legal/policy": "/settings/legal",
  developer: "/settings/system",
  profile: "/settings/account",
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
