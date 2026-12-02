// A price_catalog answer in the provisional shape web/src/admin/priceList.js reads (until the backend's contract,
// docs/admin/PRICING_BUILD.md on claude/pricing-catalog, lands). Numbers: the owner's price list v11 and add-ons v3, with
// the owner's decisions of 2 Dec 2026 (Apex $1,099 with 1,750 minutes, yearly $10,990; 44 automations). Test data only:
// used by web/tests/priceList.test.mjs and answered inside the browser by the screenshot script. No internal costs.

const each = (core, nova, apex, custom) => ({ core, nova, apex, custom });
const price = (amount_minor, per = "month") => ({ state: "price", amount_minor, per });
const INC = { state: "included" };
const inc = (note) => ({ state: "included", note });
const NO = { state: "not_available" };
const QUOTED = { state: "quoted" };
const same = (p) => each(p, p, p, QUOTED);

const pack = (key, name, names, core, nova, apex) => names.map((n, i) => ({ key: `${key}_${i + 1}`, name: n, pack: key, pack_name: name, plans: each(core, nova, apex, "included") }));

export const priceCatalog = {
  available: true,
  version: "v11",
  currency: "USD",
  plans: [
    { key: "core", name: "Core", custom: false, monthly_minor: 23900, yearly_minor: 239000, setup_fee_minor: 19900, included: { minutes: 200, texts: 400, emails: 1000 } },
    { key: "nova", name: "Nova", custom: false, monthly_minor: 49900, yearly_minor: 499000, setup_fee_minor: 34900, included: { minutes: 600, texts: 800, emails: 2500 } },
    { key: "apex", name: "Apex", custom: false, monthly_minor: 109900, yearly_minor: 1099000, setup_fee_minor: 79900, included: { minutes: 1750, texts: 1750, emails: 5000 } },
    { key: "custom", name: "Custom", custom: true, monthly_minor: 249900, yearly_minor: null, setup_fee_minor: 199900, included: { minutes: 4000, texts: 3500, emails: 10000 } },
  ],
  limits: [
    { key: "team_seats", values: each(2, 5, "unlimited", 10), enforced: true },
    { key: "locations", values: each(1, 1, 3, 5), enforced: false },
    { key: "phone_numbers", values: each(1, 1, 3, 5), enforced: true },
    { key: "concurrent_calls", values: each(2, 5, 10, 20), enforced: false },
    { key: "longest_call_minutes", values: each(10, 10, 10, 10), enforced: false },
    { key: "ai_voices", values: each(2, 6, 12, 13), enforced: false },
    { key: "crm_contacts", values: each(1000, 10000, 50000, 100000), enforced: false },
    { key: "custom_fields", values: each(0, 20, "unlimited", null), enforced: false },
    { key: "knowledge_words", values: each(5000, 20000, 50000, null), enforced: false },
    { key: "automation_runs", values: each(1000, 2500, 6000, null), enforced: false },
    { key: "texts_per_day", values: each(100, 300, 750, null), enforced: false },
    { key: "recording_days", values: each(0, 30, 90, 365), enforced: false },
    { key: "spend_cap_minor", values: each(10000, 30000, 60000, null), enforced: false },
  ],
  addons: [
    { key: "follow_up_plus", group: "automation", name: "Follow-up Plus pack (6 automations)", prices: each(price(1900), INC, INC, INC) },
    { key: "win_back", group: "automation", name: "Win-back and recall pack (7 automations)", prices: each(price(2900), INC, INC, INC) },
    { key: "membership", group: "automation", name: "Membership and package pack (6 automations)", prices: each(price(1900), INC, INC, INC) },
    { key: "industry_pack", group: "automation", name: "Extra industry pack", prices: each(price(1900), price(1900), INC, INC) },
    { key: "single_automation", group: "automation", name: "Single automation", prices: each(price(700), price(700), INC, INC) },
    { key: "custom_workflow", group: "automation", name: "Extra custom workflow", prices: each(NO, NO, price(4900), QUOTED) },
    { key: "recordings", group: "service", name: "Call recordings and transcripts", prices: each(price(1900), inc("30 days"), inc("90 days"), inc("1 year")) },
    { key: "recording_year", group: "service", name: "Longer recording storage (1 year)", prices: each(NO, price(1500), price(1500), INC) },
    { key: "call_intelligence", group: "service", name: "Call intelligence", prices: each(price(2500), price(2500), INC, QUOTED) },
    { key: "knowledge_refresh", group: "service", name: "Auto knowledge refresh", prices: each(price(1500), price(1500), INC, QUOTED) },
    { key: "brand_voice", group: "service", name: "Custom brand voice", prices: each(NO, price(3900), price(3900), INC) },
    { key: "call_line", group: "service", name: "Extra call line", prices: same(price(2500)) },
    { key: "spam_advanced", group: "service", name: "Advanced spam protection", prices: each(price(900), INC, INC, INC) },
    { key: "web_leads", group: "service", name: "Website and Google leads", prices: each(price(1900), INC, INC, QUOTED) },
    { key: "social_leads", group: "service", name: "Facebook and Instagram leads", prices: each(price(3900), price(3900), INC, QUOTED) },
    { key: "email_assistant", group: "service", name: "Inbound email assistant", prices: each(price(3900), price(3900), INC, QUOTED) },
    { key: "store", group: "service", name: "Online store connection", prices: each(price(2900), price(2900), INC, QUOTED) },
    { key: "phone_number", group: "service", name: "Extra phone number", prices: same(price(1500)) },
    { key: "toll_free", group: "service", name: "Toll free number", prices: same(price(1900)) },
    { key: "porting", group: "service", name: "Keep the existing number", prices: same(price(0, "once")) },
    { key: "location", group: "service", name: "Extra location", prices: each(NO, price(3900), price(3900), price(2000)) },
    { key: "user", group: "service", name: "Extra user", prices: each(price(1500), price(1500), INC, QUOTED) },
    { key: "calendar", group: "service", name: "Extra synced calendar", prices: each(price(900), price(900), INC, QUOTED) },
    { key: "contacts", group: "service", name: "Extra CRM contacts (10,000 more)", prices: same(price(2500)) },
    { key: "daily_summary", group: "service", name: "Daily owner summary", prices: each(price(1500), INC, INC, INC) },
    { key: "detailed_reports", group: "service", name: "Detailed reports", prices: each(price(2900), INC, INC, INC) },
    { key: "connector", group: "service", name: "Extra connector", prices: each(NO, price(4900), price(4900), QUOTED) },
    { key: "custom_integration", group: "service", name: "Custom integration", prices: each(NO, NO, price(14900), QUOTED) },
    ...[[100, 3000], [250, 7000], [500, 13000], [1000, 25000]].map(([n, c]) => ({ key: `minutes_${n}`, group: "usage_pack", name: `${n.toLocaleString("en-US")} minutes`, prices: same(price(c, "pack")) })),
    ...[[500, 1800], [1000, 3400], [2500, 8000], [5000, 15000]].map(([n, c]) => ({ key: `texts_${n}`, group: "usage_pack", name: `${n.toLocaleString("en-US")} texts`, prices: same(price(c, "pack")) })),
    ...[[10000, 1000], [25000, 2200], [50000, 4000]].map(([n, c]) => ({ key: `emails_${n}`, group: "usage_pack", name: `${n.toLocaleString("en-US")} emails`, prices: same(price(c, "pack")) })),
    { key: "runs_1000", group: "usage_pack", name: "1,000 automation runs", prices: same(price(3500, "pack")) },
    { key: "overage_minute", group: "overage", name: "Extra minute", prices: each(...[40000, 40000, 40000, 30000].map((m) => ({ state: "rate", amount_milli_minor: m, per: "minute" }))) },
    { key: "overage_text", group: "overage", name: "Extra text", prices: same({ state: "rate", amount_milli_minor: 5000, per: "text" }) },
    { key: "overage_email", group: "overage", name: "Extra email", prices: same({ state: "rate", amount_milli_minor: 300, per: "email" }) },
  ],
  automations: [
    ...pack("essentials", "Essentials", ["Appointment confirmation", "Appointment reminders", "After appointment follow up", "No show follow up", "Missed call recovery",
      "New inquiry", "Inquiry follow up", "Inquiry not answered", "Review request"], "included", "included", "included"),
    ...pack("follow_up_plus", "Follow-up Plus", ["Treatment follow up", "Aftercare check in", "Rebooking reminder", "Visit feedback request", "Replied inquiry follow up", "Request not handled"], "add_on", "included", "included"),
    ...pack("win_back", "Win-back and recall", ["Six month check in", "Long gap check in", "Patient recall", "Recall due contact", "Recall not booked", "Overdue recall", "Declined recall revisit"], "add_on", "included", "included"),
    ...pack("membership", "Membership and package", ["Membership welcome", "Membership renewal reminder", "Membership ended", "Membership paused check in", "Package expiry reminder", "Package used up"], "add_on", "included", "included"),
    ...pack("events", "Industry pack: Events", ["Event inquiry received", "Event quote chase", "Event confirmed", "Event reminder", "Event thank you"], "own_industry", "own_industry", "included"),
    ...pack("restaurants", "Industry pack: Restaurants and walk ins", ["Table ready", "Notified party not seated", "Walk in waiting too long", "Walk in did not return", "Waitlist update"], "own_industry", "own_industry", "included"),
    ...pack("education", "Industry pack: Education and tours", ["Enrollment welcome", "Start date reminder", "Tour booked", "Tour follow up", "Withdrawn follow up"], "own_industry", "own_industry", "included"),
    ...pack("ai_callback", "AI call back", ["New lead callback"], "not_available", "not_available", "included"),
  ],
};
