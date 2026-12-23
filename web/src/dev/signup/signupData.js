// Development only: the data behind the self sign-up mock-up (/dev/mockups/su-*). Plans, allowances, add-ons,
// industries and voice names are production's, read only on 20 Dec 2026 (pricing_plans, pricing_plan_limits and
// pricing_addons at price list v11, industries, platform_settings voice_tts_choices). Everything about the example
// business and the demo CRM is made up: no customer data, and none of it ever goes into production (BIZ-9).

// The customer's steps, in the order the owner approved on 20 Dec 2026 (D-324), the same on the app and the website.
// Step 0 (Welcome, see how it works) and the welcome after approval have no number.
export const STEPS = [
  { n: 1, key: "account", label: "Account" },
  { n: 2, key: "consent", label: "Your calls" },
  { n: 3, key: "business", label: "Business" },
  { n: 4, key: "teach", label: "Teach Ava" },
  { n: 5, key: "receptionist", label: "Receptionist" },
  { n: 6, key: "plan", label: "Plan" },
  { n: 7, key: "review", label: "Review" },
  { n: 8, key: "payment", label: "Payment" },
  { n: 9, key: "setup", label: "Setup" },
];

// Production's 28 industries; the six regulated ones are closed to self sign-up until their legal review (BIZ-8).
export const INDUSTRIES = [
  ["Automotive", false], ["Beauty & Salon", false], ["Childcare", true], ["Cleaning Services", false], ["Dental", true],
  ["Ecommerce", false], ["Education", false], ["Electrical", false], ["Financial Services", true], ["Fitness", false],
  ["Healthcare", true], ["Home Services", false], ["Hospitality", false], ["HVAC", false], ["Insurance", true],
  ["Landscaping & Lawn Care", false], ["Legal", true], ["Other", false], ["Pest Control", false],
  ["Pet Care & Veterinary", false], ["Photography & Events", false], ["Plumbing", false], ["Professional Services", false],
  ["Property Management", false], ["Real Estate", false], ["Restaurant", false], ["Spa & Wellness", false], ["Travel", false],
].map(([name, regulated]) => ({ name, regulated }));

// Production's voice names (platform_settings voice_tts_choices); how many a plan may use is its ai_voices limit.
export const VOICES = [
  ["Marissa", "Warm and calm"], ["Burt", "Friendly and clear"], ["Andrea", "Bright and upbeat"],
  ["Steve", "Steady and reassuring"], ["Sarah", "Soft and patient"], ["Ryan", "Quick and direct"],
];

// Price list v11 (production). Custom is the Enterprise card: no price, no "from" amount (owner, 20 Dec 2026).
export const PLANS = [
  {
    key: "core", name: "Core", monthly: 239, yearly: 2390, setup: 199, tint: "core",
    pitch: "One location getting started with an AI receptionist.",
    includes: ["200 AI call minutes a month", "400 texts and 1,000 emails a month", "1 phone number and 1 location",
      "2 team members", "2 voices to choose from", "1,000 CRM contacts", "Ready in about 3 business days"],
    lacks: ["Call recordings and transcripts (add on)", "Two way AI texting (add on, $19 a month)", "Custom fields", "Detailed reports (add on)"],
  },
  {
    key: "nova", name: "Nova", monthly: 499, yearly: 4990, setup: 349, tint: "nova", popular: true,
    pitch: "A busy business that wants more calls answered and followed up.",
    includes: ["600 AI call minutes a month", "800 texts and 2,500 emails a month", "1 phone number and 1 location",
      "5 team members", "6 voices to choose from", "10,000 CRM contacts and 20 custom fields",
      "Recordings kept 30 days", "Ready in about 5 business days"],
    lacks: ["Two way AI texting (add on, $19 a month)", "More than one location (add on)"],
  },
  {
    key: "apex", name: "Apex", monthly: 1099, yearly: 10990, setup: 799, tint: "apex",
    pitch: "Several locations and a team that lives in the CRM.",
    includes: ["1,750 AI call minutes a month", "1,750 texts and 5,000 emails a month", "3 phone numbers and 3 locations",
      "Unlimited team members", "12 voices to choose from", "50,000 CRM contacts and unlimited custom fields",
      "Two way AI texting included", "Recordings kept 90 days", "Ready in about 7 business days"],
    lacks: [],
  },
];

// A few of production's 40 add-ons (v11), the ones a new business is most likely to want.
export const ADDONS = [
  { key: "recordings", name: "Call recordings and transcripts", price: 19, per: "month", popular: true },
  { key: "texting", name: "Two way AI texting", price: 19, per: "month", note: "Included in Apex" },
  { key: "web-leads", name: "Website and Google leads", price: 19, per: "month", popular: true },
  { key: "social-leads", name: "Facebook and Instagram leads", price: 39, per: "month" },
  { key: "extra-number", name: "Extra phone number", price: 15, per: "month" },
  { key: "extra-user", name: "Extra user", price: 15, per: "month" },
  { key: "minutes", name: "100 minutes", price: 30, per: "pack" },
  { key: "followup", name: "Follow up Plus pack (6 automations)", price: 19, per: "month", popular: true },
];

export const money = (n) => `$${n.toLocaleString("en-US")}`;

// The example business that walks through every screen (made up).
export const EXAMPLE = {
  person: "Alex Rivera", email: "alex@example.com", business: "Example Pipe Pros", industry: "Plumbing",
  phone: "(512) 555 0142", city: "Austin, Texas", zone: "Central Time", website: "examplepipepros.com",
};
