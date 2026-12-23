// Pure shaping for signup-check (tested in logic_test.ts): the price list rows the server reads become the plan and
// add-on list the sign-up screens show. Only what the screens need; nothing about any business.

export type PlanRow = { plan_code: string; tier: string; name: string; sort_order: number; priced_per_business: boolean;
  monthly_price_cents: number; yearly_price_cents: number | null; setup_fee_cents: number };
export type LimitRow = { plan_code: string; limit_key: string; value: number | null; unlimited: boolean };
export type AddonRow = { addon_code: string; kind: string; name: string; sort_order: number; price_cents: number; billing: string };
export type AddonPlanRow = { addon_code: string; plan_code: string; availability: string; price_cents: number | null };

// The bot check (Cloudflare Turnstile). A solved check proves only that somebody solved one for this widget, so the
// answer must also name one of our own addresses and what the token was made for (audit C1). The widget sends the same
// word: web/src/signup/SignupAccount.jsx.
export const CAPTCHA_ACTION = "signup_email";

// TURNSTILE_HOSTNAMES: the web app's exact hostnames, separated by commas. Anything else (a wildcard, a full address,
// localhost) is left out, so a mistake closes the check, never opens it.
export const allowedHostnames = (value: string | undefined): string[] =>
  (value ?? "").toLowerCase().split(",").map((h) => h.trim()).filter((h) => /^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9-]*[a-z0-9]$/.test(h));

export function captchaPassed(verdict: unknown, hostnames: string[]): boolean {
  const v = verdict as { success?: unknown; hostname?: unknown; action?: unknown } | null;
  return !!v && v.success === true && typeof v.hostname === "string" && hostnames.includes(v.hostname.toLowerCase()) && v.action === CAPTCHA_ACTION;
}

// the limits the plan cards show (the rest stay on the price list page)
export const SHOWN_LIMITS = ["minutes", "texts", "emails", "users", "phone_numbers_included", "locations_included",
  "concurrent_calls", "ai_voices", "crm_contacts", "recording_retention_days"] as const;

export function shapeCatalog(version: string, plans: PlanRow[], limits: LimitRow[], addons: AddonRow[], addonPlans: AddonPlanRow[]) {
  const ready = plans.filter((p) => !p.priced_per_business && ["core", "nova", "apex"].includes(p.tier))
    .sort((a, b) => a.sort_order - b.sort_order);
  const monthlyAddons = addons.filter((a) => a.kind === "service" || a.kind === "automation").sort((a, b) => a.sort_order - b.sort_order);
  return {
    version,
    plans: ready.map((p) => {
      const lim: Record<string, number | "unlimited"> = {};
      for (const l of limits) {
        if (l.plan_code !== p.plan_code || !(SHOWN_LIMITS as readonly string[]).includes(l.limit_key)) continue;
        lim[l.limit_key] = l.unlimited ? "unlimited" : Number(l.value);
      }
      const addonsFor = monthlyAddons.flatMap((a) => {
        const ap = addonPlans.find((x) => x.addon_code === a.addon_code && x.plan_code === p.plan_code);
        if (!ap || !["price", "included"].includes(ap.availability)) return [];
        return [{ code: a.addon_code, name: a.name, availability: ap.availability,
          price_cents: ap.availability === "price" ? Number(ap.price_cents ?? a.price_cents) : 0 }];
      });
      return { tier: p.tier, name: p.name, monthly_cents: Number(p.monthly_price_cents),
        yearly_cents: p.yearly_price_cents === null ? null : Number(p.yearly_price_cents),
        setup_cents: Number(p.setup_fee_cents), limits: lim, addons: addonsFor };
    }),
  };
}

// an email the server will look up: trimmed, lower case, one @, no spaces, at most 254 characters
export function cleanEmail(v: unknown): string | null {
  const e = typeof v === "string" ? v.trim().toLowerCase() : "";
  return e.length <= 254 && /^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(e) ? e : null;
}
