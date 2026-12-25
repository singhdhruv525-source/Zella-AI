// Every email Zella Voice sends to a business (its owner, billing contacts and team), in one place: the catalogue and
// ONE shared layout (ARC-7). Plain JavaScript with no browser or React parts, so the admin preview and the server
// sender render exactly the same email from the same function.
//
// A catalogue entry is data only: tone, icon, label, subject, headline, summary, parts and a button. It never holds
// HTML, colors or an industry branch (BIZ-10). The layout below decides how every entry looks: the Zella Voice logo,
// the business's own logo (or an initials tile), a tinted band with a label chip, the headline and summary card, the
// parts, one button and up to two quiet links, and a footer that says who it was sent to and why, how to stop or
// change it, and how to reach support. The plain text copy is written from the same facts.
//
// Writing rules (docs/DESIGN_SYSTEM.md, Emails): plain words, the facts first, no dashes or hyphens, no emoji, no
// customer or caller data at all, card numbers only as the last 4 digits, dates already written on the business's
// (or the location's) clock in American style with the zone named ("Feb 1, 2027 at 9:00 AM, Chicago time", AA21,
// AA27), "Zella Voice" in full and never split across lines (BRD-1). Documents are links, never attachments (MA4).
// Billing emails follow docs/BILLING_EMAILS.md; the others are listed in docs/BUSINESS_EMAILS.md.
// Nothing here sends anything: sending goes through the platform outbox (sql/zella_platform_emails.sql), held while
// email_live is off.

// Colors copied from web/src/styles/tokens.css (email clients can't read CSS variables). tests/businessEmails.test.mjs
// checks they still match the tokens.
export const EMAIL_COLORS = {
  bg: "#F7F4EF", card: "#FFFFFF", subtle: "#F3EEE7", primary: "#70452F", primarySoft: "#F1E7DE", text: "#252321",
  text2: "#4A4540", faint: "#6C6660", border: "#E9E2D9", success: "#1F7A45", successBg: "#DDF4E5", info: "#2F5F96",
  infoBg: "#E3EEFA", warning: "#8A5A00", warningBg: "#FFF0D5", danger: "#B3362B", dangerBg: "#FCE6E3",
};
const C = EMAIL_COLORS;
// the five tones: text color, tint, border and the band's gradient end. Every chip has a word, so color never carries
// meaning alone (UX-14).
export const TONES = {
  good: { fg: C.success, bg: C.successBg, bd: "#BFE5CC", g: "#C6EAD3", word: "Good news" },
  info: { fg: C.info, bg: C.infoBg, bd: "#C3D8F0", g: "#CCDDF2", word: "For your information" },
  heads: { fg: C.warning, bg: C.warningBg, bd: "#F2D8A4", g: "#F8DFAE", word: "Heads up" },
  urgent: { fg: C.danger, bg: C.dangerBg, bd: "#F3C6BF", g: "#F6CEC8", word: "Action needed" },
  brand: { fg: C.primary, bg: C.primarySoft, bd: "#DCC6B4", g: "#E7D9CB", word: "Zella Voice" },
};
// the dark palette, used by the clients that read our dark styles (Apple Mail, Outlook.com); every other client starts
// from the light colors written inline (MA4: Gmail's own inversion is accepted as it is)
const DARK = {
  bg: "#171513", card: "#211E1B", sub: "#2A2622", line: "#3A342E", t: "#F3EEE8", t2: "#D9D1C8", f: "#ACA39A", link: "#E9C3A8", btnText: "#2A1A10",
  good: ["#14301F", "#1E4A30", "#86D9A6", "#2B5A3C"], info: ["#15263A", "#1F3A5A", "#9CC3F0", "#2C4A6E"],
  heads: ["#33270F", "#4A3815", "#F1C46B", "#5E4A1C"], urgent: ["#3A1A17", "#562621", "#FF9A8C", "#6B302A"], brand: ["#33251C", "#4A3426", "#E9C3A8", "#5A4031"],
};
// the official logo files in web/public/brand, served from the app's own domain (MA4); the white one in dark mode
// the company's legal name (owner decision AA30)
export const LEGAL_NAME = "Zella Voice LLC";
export const BRAND_LOGO = { light: "/brand/zella-voice-logo-sidebar.png", dark: "/brand/zella-voice-logo-sidebar-white.png", width: 140, height: 29 };
// icons: 48 px PNGs shown at half size from web/public/brand/email (made by web/scripts/email-icons.mjs), alt=""
export const ICONS = ["phone", "pin", "cal", "clock", "user", "people", "money", "receipt", "check", "pause", "x", "arrow", "shield", "info", "warn",
  "card", "doc", "bell", "store", "fwd", "move", "trash", "lock", "chart", "mail", "spark", "bolt", "key", "device", "refresh", "list", "star", "globe"];
export const BLOCK_TYPES = ["rows", "nowAfter", "receipt", "timeline", "stats", "meter", "alert", "checklist", "p"];
// CSS and HTML names are written in camel case and joined at run time, so the wording check (scripts/check-dashes.mjs)
// reads only words people see
const kebab = (k) => k.replace(/[A-Z]/g, (m) => "-" + m.toLowerCase());
const css = (o) => Object.entries(o).filter(([, v]) => v !== undefined && v !== null && v !== false && v !== "").map(([k, v]) => `${kebab(k)}:${v}`).join(";");
const FONT = [`${kebab("Apple")}`, `system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,${kebab("sansSerif")}`].join("-");

export const GROUPS = [
  ["notices", "Notifications"], ["setup", "Account and setup"], ["security", "Sign in and access"], ["summaries", "Summaries"], ["alerts", "Alerts"],
  ["usage", "Texts and emails used"], ["service", "Service and privacy"], ["must", "Service, access and safety"], ["locations", "Locations and numbers"],
  ["billing_a", "Billing: sign up and trial"], ["billing_b", "Billing: before each renewal"], ["billing_c", "Billing: invoices and payments"],
  ["billing_d", "Billing: failed payments"], ["billing_e", "Billing: plan changes and cancelling"], ["billing_f", "Billing: minutes, packs and auto reload"],
  ["billing_g", "Billing: refunds, credits and disputes"], ["billing_h", "Billing: settings changed"], ["billing_i", "Billing: statements"],
];

// Sample values for the preview. Made up: no real business, person or card (SEC-4). The story is the approved mock-up's:
// Harbor Hair Studio in Chicago, on Apex, adding Bayview as a fourth location.
const CT = ", Chicago time";
export const SAMPLE = {
  appUrl: "https://app.example.com", supportEmail: "support@example.com",
  exportLink: "https://app.example.com/export#j=00000000-0000-4000-8000-000000000000&t=sample",
  business: "Harbor Hair Studio", owner: "Morgan", person: "Jordan Lee", role: "owner", recipientName: "Morgan Hale",
  plan: "Apex", period: "Jan 1 to Jan 31, 2027", amount: "$1,079.00", total: "$1,134.40", setupFee: "$599.00", card: "4242",
  date: "Jan 1, 2027", dueDate: "Jan 4, 2027", renewDate: "Feb 1, 2027", trialEnd: "Dec 7, 2026", pauseDate: "Jan 5, 2027",
  invoice: "ZV 2027 0003", minutesUsed: 1600, minutesIncluded: 2000, daysLeft: 9, rate: "$0.40", limit: "$600.00", limitLeft: "$511.00",
  packMinutes: 250, packPrice: "$89.00", texts: "1,000", emails: "10,000", reason: "Your bank said there was not enough money available.",
  attempt: 2, oldValue: "$400.00", newValue: "$600.00", changedBy: "Morgan Hale, owner", device: "Chrome on Windows, near Chicago, Illinois",
  time: "Dec 2, 2026 at 9:12 AM" + CT, phone: "(312) 555 0188", fallbackPhone: "(312) 555 0100", calls: 87, booked: 23, newLeads: 12, missed: 3,
  answeredRate: "97%", incident: "Some calls took longer to connect", started: "Dec 2, 2026 at 10:05 AM" + CT, resolved: "Dec 2, 2026 at 10:40 AM" + CT,
  refund: "$49.00", credit: "$12.60", deletionDate: "Jan 21, 2027", dataDays: 30, questions: 4, onCallFrom: "Saturday at 6:00 PM",
  severity: "warning", kind: "callback_review", pagePath: "/app/callbacks",
  newRole: "admin", busiestDay: "Tuesday", connection: "Website forms", spamCalls: 14, spamMessages: 6,
  maintenanceDay: "Dec 12", maintenanceWindow: "2:00 AM and 2:30 AM", termsDate: "Jan 15, 2027", answerBy: "Dec 14, 2026",
  priceDate: "Feb 1, 2027", retryDate: "Jan 2, 2027", proratedToday: "$42.10", newPlan: "Nova", newPlanMinutes: 1000,
  newInterval: "Yearly", intervalAmount: "$10,790.00", unusedCredit: "$74.50", nextRenewal: "Jan 1, 2028",
  paygMinutes: 41, paygAmount: "$16.40", packLeft: 120, rolledOver: 120, correctedCalls: 3, year: 2026, month: "December",
  cardBrand: "Visa", hasCard: true, hasFallback: true, autoPayOn: true, overageMode: "pay_as_you_go", fallbackChoice: "take_message", packQuantity: "250", packUnit: "minutes",
  addedBy: "you", percent: "15%", allowanceBefore: "1,000 minutes, 500 texts, 500 emails", allowanceAfter: "2,000 minutes, 1,000 texts, 1,000 emails",
  what: "Extra location: Bayview", amountToday: "$27.68", monthly: "$39.00", confirmBy: "Dec 11, 2026 at 7:55 AM" + CT, newTotal: "$1,133.00", endDate: "Dec 31, 2026",
  invoiced: "$1,134.40", paid: "$1,134.40", credits: "$0.00", balance: "$0.00",
  mfaOn: true, billingAccessGranted: true, accountPaused: true, disputeWon: true,
  location: "Bayview", locationAddress: "48 E Bay Avenue, Chicago, IL 60617", nextStep: "add its hours and services, then make a test call",
  price: "$39.00 a month", hours: "Mon to Fri 9:00 AM to 6:00 PM", firstCall: "Dec 10, 2026 at 8:00 AM" + CT,
  resumeDate: "Dec 21, 2026 at 8:00 AM" + CT, moved: 12, cancelled: 2, holdUntil: "Jan 30, 2027", outcome: "kept", target: "Riverside",
  newMain: "Bayview", oldMain: "Riverside", direction: "in", locations: "Riverside and Bayview",
  lines: [["Apex plan, Jan 1 to Jan 31", "$1,079.00"], ["Extra location, Bayview", "$39.00"], ["Pay as you go minutes (41 at $0.40)", "$16.40"], ["Tax", "$0.00"]],
  // the Must emails (sql/zella_email_must.sql)
  cause: "Your calendar connection returned errors, so new bookings could have clashed.", since: "Dec 2, 2026 at 11:40 AM" + CT, until: "Dec 2, 2026 at 12:00 PM" + CT, readOnlyAt: "Jan 4, 2027", pauseAt: "Jan 5, 2027 at 6:00 AM" + CT,
  ticket: "ZV T 10422", areas: "Customer contact details and call transcripts", minutes: 15, cameIn: "Dec 6, 2026 at 2:14 AM" + CT, reportedAt: "Dec 6, 2026 at 2:14 AM" + CT, callPath: "/app/calls",
  moveAt: "Nov 12, 2026 at 3:02 PM" + CT, consentBy: "Alex Kim, owner", consentAt: "Nov 10, 2026 at 3:02 PM" + CT, stage: "requested",
  newOwner: "jo***@example.com", newOwnerName: "Jordan Lee", numbers: 4, carrierSaid: "The business name doesn't match the name on your tax record.",
  fixBy: "Dec 16, 2026", requestKind: "A request to delete their data", receivedOn: "Nov 20, 2026", dueOn: "Dec 20, 2026", daysToGo: 9,
  resource: "texts", used: "1,050", included: "1,000", setting: "Languages", before: "English", after: "English and Spanish",
  expiredOn: "Dec 9, 2026 at 9:12 AM" + CT, scope: "Every record of the business, as files you can download",
  acceptBy: "Mar 1, 2027", autoApply: "Mar 1, 2027", change: "Callers asking about prices hear your price list, then get a callback offer",
  linkExpires: "Dec 11, 2026", ownerInvited: false, linkPath: "/app/settings/messages/business-email#mailbox_link=sample",
};

const M = true, O = false;
const e = (code, group, name, when, mandatory, build) => ({ code, group, name, when, mandatory, build });
// a retired email: kept so earlier ones can still be previewed, never queued or sent, never "Always sent" (CodeAnt on #699)
const retired = (x) => ({ ...x, retired: true });   // its preview renders as it was; the type says retired
// A link into the business app or the setup journey names the email's business (?business=<id>, when the email knows a
// well formed one), so an owner or member of several businesses opens this one (BusinessApp.jsx and OwnerOnboarding.jsx
// pick the workspace from it; an id the reader doesn't belong to is ignored there). A path that names it already keeps it.
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const IN_APP = /^\/app(\/|$|[?#])|^\/welcome\/setup(\/|$|[?#])/;
const L = (d, path) => {
  const id = String(d.businessId ?? "");
  if (!UUID_RE.test(id) || !IN_APP.test(path) || /[?&]business=/.test(path)) return `${d.appUrl}${path}`;
  const hash = path.indexOf("#"), head = hash < 0 ? path : path.slice(0, hash), tail = hash < 0 ? "" : path.slice(hash);
  return `${d.appUrl}${head}${head.includes("?") ? "&" : "?"}business=${id.toLowerCase()}${tail}`;
};
// the saved card in words, only when the database knows one (hasCard); never a made up card
const cardText = (d) => `${d.cardBrand} ending ${d.card}`;
// the stop, only when the database says it is enforced (stopped: true); otherwise nothing is claimed (NN-11). Calls
// go to the fallback number only when the database says the call gate forwards them (callsForwarded: true, G-37)
const stoppedWords = (d, until = "it is paid") => !(has(d, "stopped") && d.stopped === true) ? "" : has(d, "callsForwarded") && d.callsForwarded === true && has(d, "fallbackPhone")
  ? ` Your AI receptionist has stopped answering and calls go to ${d.fallbackPhone} until ${until}.`
  : ` Your AI receptionist has stopped answering until ${until}.`
// a card retry is promised only when the database says automatic payment is on (D-136): a missing fact (an older
// queued email) or false promises nothing (CodeAnt on #699)
const autoPay = (d) => has(d, "autoPayOn") && d.autoPayOn === true
// facts a trigger sends only sometimes: read with "in", so strict mode never holds an email for them
const has = (d, k) => k in d && d[k] !== null && d[k] !== undefined && d[k] !== "";
// automatic payment not known: Stripe applied an update that recorded no mode (zella_billing_email_common, CodeAnt on #687)
const autoPayUnknown = (d) => has(d, "autoPayUnknown") && d.autoPayUnknown === true;
const rows = (title, list, tone) => ({ t: "rows", title, rows: list, ...(tone ? { tone } : {}) });
const alert = (title, text, icon = "info", tone) => ({ t: "alert", title, text, icon, ...(tone ? { tone } : {}) });
const up = (s) => s[0].toUpperCase() + s.slice(1);
// a count as people read it: 1,600 (a number written by the database already arrives as words)
const num = (v) => (typeof v === "number" ? v.toLocaleString("en-US") : String(v));
const BILLING = "/app/settings/billing/plan";
// receipts, invoices, their PDFs, billing history and the payment card live on "Invoices and payments"
const INVOICES = "/app/settings/billing/invoices";

// The shared footers (approved with the mock-up, MA4): why this person got it, and how to stop or change it. A mandatory
// email always says "always sent"; an optional one always says how to turn it off.
const LOC_FOOT = { why: "you're on this business's team, and this email is about its locations and numbers.", stop: "emails about changes to how your calls are answered are always sent. To send a copy to someone else too, go to Settings > Notifications." };
const BILL_FOOT = { why: "you're on the billing list for this account.", stop: "billing emails are always sent because money moved or will move. To change the billing email or add a copy, go to Settings > Billing." };
const BILL_FOOT_OPT = { why: "you're on the billing list for this account.", stop: "You can turn this email off in Settings > Notifications." };
const SEC_FOOT = { why: "this is about who can use this account.", stop: "security and access emails are always sent and can't be turned off." };
const SVC_FOOT = { why: "this affects your calls or your account.", stop: "service notices are always sent. To send a copy to someone else too, go to Settings > Notifications." };
// Pay now (owner, 27 Nov 2026): the invoice's own Zella Voice page (/pay/invoice/<our invoice id>, sign in first; the id
// alone grants nothing), else the business's Payments page, where Update card is too. Both ids are optional facts.
const PAYMENTS = (d) => L(d, UUID_RE.test(String(d.businessId ?? "")) ? `/pay?business=${d.businessId}` : "/pay");
// the business goes with the invoice link too, so an owner of several opens it in the right workspace (review)
const PAY = (d) => (UUID_RE.test(String(d.invoiceId ?? ""))
  ? L(d, `/pay/invoice/${d.invoiceId}${UUID_RE.test(String(d.businessId ?? "")) ? `?business=${d.businessId}` : ""}`) : PAYMENTS(d));

// N1 in neutral words: the kind of notification only, never its title or text, which can hold a customer's name or
// words (COM-5, PRV-3). One wording for every industry (MA4).
const NOTICE = {
  daily_summary: ["info", "chart", "Daily summary", "Your daily summary is ready"], weekly_review: ["brand", "star", "Your week", "Your weekly review is ready"],
  emergency_call: ["urgent", "warn", "Urgent", "A caller needs a person now"], transfer_failures: ["urgent", "phone", "Urgent", "A caller needs a person now"],
  customer_reply: ["info", "mail", "New message", "A new message is waiting for you"], callback_review: ["heads", "phone", "Needs you", "A caller needs you"],
  task_overdue: ["heads", "clock", "Overdue", "A task is overdue"], customer_request: ["heads", "shield", "Request", "A request needs an answer"],
  usage_threshold: ["heads", "chart", "Usage", "Your usage needs a look"], on_call_gap: ["heads", "people", "On call", "Your on call cover has gaps"], payment_failed: ["urgent", "card", "Billing", "A payment needs your attention"],
};
export function noticeWords(kind, severity) {
  const k = Object.prototype.hasOwnProperty.call(NOTICE, String(kind ?? "")) ? NOTICE[kind] : null;
  if (k) return { tone: k[0], icon: k[1], label: k[2], subject: k[3] };
  if (severity === "urgent") return { tone: "urgent", icon: "bell", label: "Urgent", subject: "Something needs you now" };
  if (severity === "warning") return { tone: "heads", icon: "bell", label: "Needs you", subject: "Something needs a look" };
  return { tone: "info", icon: "bell", label: "Notification", subject: "You have a new notification" };
}

// ---------------------------------------------------------------------------------------------------------------
// The catalogue: data only
// ---------------------------------------------------------------------------------------------------------------
// the words for an email's type, one place for the admin page (BRD-4): retired ones are never "Always sent"
export const emailType = (x) => (x?.retired ? "Retired, never sent" : x?.mandatory ? "Always sent" : "Can be switched off");

export const EMAILS = [
  // ---- notifications: the bell, emailed (daily summary, weekly review, warnings and urgent alerts), sent by
  // platform-emails for the notifications a person gets by email (zella_claim_notification_emails)
  e("N1", "notices", "Notification", "a notification someone gets by email (summaries, warnings, urgent alerts)", O, (d) => {
    const n = noticeWords(d.kind, d.severity);
    return {
      tone: n.tone, icon: n.icon, label: n.label, subject: n.subject, preheader: "Open Zella Voice to see the details.",
      headline: n.subject, summary: { text: "Open Zella Voice to see the details." },
      blocks: [alert("Details stay in the app", "Names, numbers and messages are never in email, for every business.", "lock", "info")],
      button: /^https:\/\//.test(String(d.appUrl ?? "")) ? ["Open in Zella Voice", L(d, d.pagePath || "/app")] : null,
      footer: { why: "you get notifications by email." } };
  }),

  // An emergency on a call (owner decisions, 4 Dec 2026): always sent to the owners and admins, nobody can turn it off.
  // When it was reported, on the business's clock, and a link to the call; never the caller's name, number or words
  // (PRV-3, COM-5). Queued by platform-emails from zella_claim_notification_emails (call_id, reported_at).
  e("N2", "notices", "Emergency reported", "an emergency is reported on a call (sent to owners and admins)", M, (d) => ({
    tone: "urgent", icon: "warn", label: "Emergency", subject: "Emergency reported on a call", preheader: `Reported ${d.reportedAt}. Open the CRM to see it.`,
    headline: "Emergency reported on a call", sub: `Reported ${d.reportedAt}`,
    summary: { text: `Emergency reported on a call at ${d.reportedAt}. Open the CRM to see it.` },
    blocks: [alert("Details stay in the app", "Names, numbers and messages are never in email, for every business.", "lock", "info")],
    button: /^https:\/\//.test(String(d.appUrl ?? "")) ? ["Open the call", L(d, d.callPath)] : null,
    footer: { why: "you're an owner or admin of this business.", stop: "emergency emails are always sent to owners and admins." } })),

  // ---- account and setup
  e("S1", "setup", "Welcome to Zella Voice", "the business account is created", M, (d) => ({
    tone: "brand", icon: "spark", label: "Welcome", subject: `Welcome to Zella Voice, ${d.business}`, preheader: "A few steps and your AI receptionist starts answering calls.",
    headline: `Welcome aboard, ${d.owner}`, sub: `Your Zella Voice account for ${d.business} is ready.`,
    summary: { text: "Set your password to sign in. Then we finish setting up your AI receptionist together, and nothing goes live until you say so." },
    blocks: [{ t: "checklist", title: "Your setup", items: [[true, "Account created"], [false, "Add your hours and services", "Your receptionist only says what you add here"],
      [false, "Choose a number", "A new Zella Voice number, or forward the one you have"], [false, "Make a test call"], [false, "Go live"]] }],
    button: ["Set your password", L(d, "/welcome")], footer: { why: "your Zella Voice account was created." } })),
  e("S2", "setup", "Team invitation", "someone is invited to join a business", M, (d) => ({
    tone: "brand", icon: "people", label: "Invitation", subject: `${d.owner} invited you to ${d.business} on Zella Voice`, preheader: "This invitation works for 7 days.",
    headline: `Join ${d.business}`, sub: `${d.owner} invited you to the team on Zella Voice.`,
    summary: { text: "Accept to see the calls, callbacks and calendar your role allows." },
    blocks: [alert("Not expecting this?", "Ignore it. The invitation only works when you sign in with this email address, and it expires after 7 days.", "shield", "info")],
    button: ["Accept the invitation", L(d, "/welcome")], footer: { why: `${d.owner} invited this address.` } })),
  e("S3", "setup", "Finish setting up", "setup is unfinished 3 days after the account was created", O, (d) => ({
    tone: "info", icon: "list", label: "Setup", subject: "A few steps left before your AI receptionist goes live", headline: "You're nearly there",
    summary: { text: "A few setup steps are still open. You can pick up exactly where you left off." },
    blocks: [rows("Still to do", [["list", "Steps", "Opening hours, services, call forwarding"]])], button: ["Continue setup", L(d, "/welcome/setup")] })),
  e("S4", "setup", "Documents needed", "verification documents are missing or were not accepted", M, (d) => ({
    tone: "heads", icon: "doc", label: "Verification", subject: "We need one more document to verify your business", headline: "One more document, please",
    summary: { text: `To verify ${d.business}, we still need a document that shows the business name and address, such as a utility bill or a business license.` },
    blocks: [alert("Kept private", "Documents are stored privately and seen only by our verification team.", "lock", "info")],
    button: ["Upload the document", L(d, "/welcome/setup")] })),
  e("S5", "setup", "Business verified", "verification is approved", M, (d) => ({
    tone: "good", icon: "check", label: "Verified", subject: `${d.business} is verified`, headline: "You're verified",
    summary: { text: "Thanks for your patience. Your business is verified, so phone numbers and texting can be switched on." }, button: ["Open Zella Voice", L(d, "/app")] })),
  e("S6", "setup", "Your AI receptionist is live", "the AI receptionist starts answering real calls", M, (d) => ({
    tone: "good", icon: "bolt", label: "Live", subject: "Your AI receptionist is now answering calls", headline: "You're live",
    summary: { text: `From now on, calls to ${d.phone} are answered by your AI receptionist, day and night. Calls that need a person go to your team, as you set them up.` },
    blocks: [rows("Your numbers", [["phone", "Your number", d.phone], ["shield", "If something goes wrong, calls go to", d.fallbackPhone]])],
    button: ["See today's calls", L(d, "/app/calls")], footer: SVC_FOOT })),
  e("S7", "setup", "Phone number connected", "a phone number is connected or moved", M, (d) => ({
    tone: "info", icon: "phone", label: "Number connected", where: has(d, "location") ? `Location: ${d.location}` : null, subject: `${d.phone} is connected`,
    preheader: "Make a test call to hear your AI receptionist.", headline: `${d.phone} is connected`,
    summary: { text: `${d.phone} now rings through to Zella Voice. Make a test call to hear your AI receptionist.`,
      tiles: [["Number", d.phone], ...(has(d, "location") ? [["Rings at", d.location]] : []), ["Cost", "Included", null, true]] },
    blocks: [{ t: "checklist", title: "Before callers use it", items: [[true, "Number connected"], [false, "Make a test call", `Call ${d.phone} from your mobile`], [false, "Put it on your website and online listings"]] }],
    button: ["Phone settings", L(d, "/app/settings/phone/numbers")], footer: LOC_FOOT })),

  // ---- locations and numbers (sql/zella_location_emails.sql queues them; wording approved with the design, AA28).
  // Dates and times arrive already on the location's own clock (AA21).
  e("P1", "locations", "Location added", "a new location is added and is setting up", M, (d) => ({
    tone: "info", icon: "store", label: "Setting up", where: `New location: ${d.location}`, subject: `${d.location} is added and setting up`,
    preheader: "It isn't taking calls yet.", headline: `${d.location} is added and setting up`,
    summary: { text: `We added ${d.location} to ${d.business}. It isn't taking calls yet.`, tiles: [["Status", "Setting up"], ["Cost today", "$0.00", null, true]] },
    blocks: [rows("What changed", [["store", "Location", d.location], ["pin", "Address", d.locationAddress]]),
      { t: "timeline", title: "What happens next", steps: [["done", "check", "Location added", "Today", ["Done"]], ["now", "clock", `Next, ${d.nextStep}`, "You can do it now", ["Next"]],
        ["later", "bolt", "Go live", "After its test call"]] }],
    button: [`Finish setting up ${d.location}`, L(d, "/settings/locations")], footer: LOC_FOOT })),
  e("P2", "locations", "Extra location requested", "a paid extra location is asked for", M, (d) => ({
    tone: "brand", icon: "store", label: "Request sent", where: `New location: ${d.location}`, subject: `Your request for ${d.location} was sent`,
    preheader: "The Zella Voice team will review it and email you either way.", headline: `Your request for ${d.location} was sent`,
    summary: { text: `You asked for ${d.location}, an extra location for ${d.business}. The Zella Voice team will review it and email you either way.`,
      tiles: [["If approved", d.price, null, true], ["Charged now", "$0.00"]] },
    blocks: [{ t: "timeline", title: "What happens next", steps: [["done", "check", "Request sent", "Today", ["Done"]], ["now", "people", "The Zella Voice team reviews it", "We email you either way", ["Now"]],
      ["later", "card", "You confirm the exact charge", "Only the days left in that month"], ["later", "bolt", `${d.location} goes live`, "After its test call"]] },
      alert("Nothing is charged yet", "Nothing is charged unless it is approved and goes live.", "money", "info")],
    button: ["See the request", L(d, "/app/settings/billing/plan")], footer: LOC_FOOT })),
  e("P3", "locations", "Extra location not approved", "a paid extra location request is declined", M, (d) => ({
    tone: "info", icon: "info", label: "Not approved", where: `New location: ${d.location}`, subject: `About your request for ${d.location}`,
    preheader: "Nothing was added and nothing will be charged.", headline: `About your request for ${d.location}`,
    summary: { text: `We weren't able to approve ${d.location} as an extra location. Nothing was added and nothing will be charged.`, tiles: [["Added", "Nothing"], ["Charged", "$0.00", null, true]] },
    blocks: [rows("What you can do", [["refresh", "Talk it through", "Reply to this email and we'll explain."]])],
    button: ["See your locations", L(d, "/settings/locations")], footer: LOC_FOOT })),
  e("P4", "locations", "Location is live", "a location passes its go live checks and starts taking calls", M, (d) => ({
    tone: "good", icon: "bolt", label: "Live", where: `Location: ${d.location}`, subject: `${d.location} is now answering calls`,
    preheader: `Calls to ${d.phone} are answered for ${d.location}.`, headline: `${d.location} is now answering calls`, sub: `First call it can take: ${d.firstCall}`,
    summary: { text: `From now on, calls to ${d.phone} are answered for ${d.location}.`, tiles: [["Answering on", d.phone, null, true], ["Hours", d.hours]] },
    blocks: [{ t: "timeline", title: "What happens next", steps: [["done", "bolt", `${d.location} went live`, d.firstCall, ["Done"]], ["now", "phone", "Answering calls", "During its hours", ["Now"]],
      ["later", "chart", `First daily summary with ${d.location}`, "Tomorrow morning"]] }],
    button: [`Open ${d.location}`, L(d, "/app/calls")], footer: LOC_FOOT })),
  e("P5", "locations", "Location paused", "a location is paused", M, (d) => ({
    tone: "heads", icon: "pause", label: "Paused", where: `Location: ${d.location}`, subject: `${d.location} is paused`,
    preheader: "Calls are still answered. Callers hear it's closed for now and can leave a message.", headline: `${d.location} is paused`,
    summary: { text: `Calls to ${d.location} are still answered. Callers hear it is closed for now and can leave a message, and no new bookings are taken there.`,
      tiles: [["Paused by", d.changedBy], ["Resumes", has(d, "resumeDate") ? d.resumeDate : "When you resume it", null, true]] },
    blocks: [{ t: "nowAfter", done: true, title: "What changed", items: [[`Calls to ${d.location}`, "Answered and booked", "Answered as closed", "Messages are taken"], ["New bookings", "On", "Off"]] },
      rows("Still the same", [["cal", "Bookings already made", "Kept. Their reminders still go out."]])],
    button: [`Resume ${d.location} now`, L(d, "/settings/locations")], footer: LOC_FOOT })),
  e("P6", "locations", "Location resumed", "a paused location is resumed", M, (d) => ({
    tone: "good", icon: "refresh", label: "Open again", where: `Location: ${d.location}`, subject: `${d.location} is open again`,
    preheader: `Taking calls and bookings as usual since ${d.time}.`, headline: `${d.location} is open again`, sub: d.time,
    summary: { text: `${d.location} is taking calls and bookings as usual again.` },
    blocks: [{ t: "nowAfter", done: true, title: "What changed", items: [[`Calls to ${d.location}`, "Answered as closed", "Answered and booked"]] }],
    button: ["See today's calls", L(d, "/app/calls")], footer: LOC_FOOT })),
  e("P7", "locations", "Location closed", "a location is closed", M, (d) => ({
    tone: "heads", icon: "store", label: "Closed", where: `Location: ${d.location}`, subject: `${d.location} is closed`,
    preheader: has(d, "phone") ? `Its number is held for you until ${d.holdUntil}.` : "Its history stays in Zella Voice.", headline: `${d.location} is closed`,
    summary: { text: `${d.location} is closed. Its history stays in Zella Voice.`,
      tiles: [["Bookings moved", String(d.moved)], ["Bookings canceled", String(d.cancelled)], ...(has(d, "phone") ? [["Number held until", d.holdUntil, d.phone, true]] : [])] },
    blocks: has(d, "phone") ? [rows("Its number", [["phone", "Held for you", `${d.phone} is held until ${d.holdUntil}. Callers hear this location has closed.`, ["Held"]]]),
      { t: "timeline", title: "What happens next", steps: [["done", "check", `${d.location} closed`, "Today", ["Done"]], ["now", "clock", "Number held for you", `Until ${d.holdUntil}`, ["Now"]],
        ["later", "bell", "We remind you to choose", "7 days before"], ["later", "trash", "Released if you don't choose", `${d.holdUntil}. It can't be recovered after that.`]] }] : [],
    button: [has(d, "phone") ? "Choose what happens to the number" : "Open Locations", L(d, "/settings/locations")],
    secondary: has(d, "documentUrl") ? [["View the confirmation (PDF)", d.documentUrl]] : [], footer: LOC_FOOT })),
  e("P8", "locations", "Held number needs a choice", "7 days before a closed location's number hold ends", M, (d) => ({
    tone: "heads", icon: "phone", label: "Choose soon", where: `Location: ${d.location}, closed`, subject: `Choose what happens to ${d.phone} by ${d.holdUntil}`,
    preheader: "Keep it for another location or let it go. If you don't choose, it's released.", headline: `Choose what happens to ${d.phone}`,
    summary: { text: `${d.location} is closed, and its number is held for you until ${d.holdUntil}.`, tiles: [["Number", d.phone], ["Choose by", d.holdUntil, null, true]] },
    blocks: [rows("Your choices", [["move", "Keep it for another location", "It becomes an extra number. You confirm the first amount."], ["trash", "Let it go", "Free. It goes back to the phone company."],
      ["clock", "Do nothing", `Released on ${d.holdUntil}. It can't be recovered.`]])],
    button: ["Choose now", L(d, "/settings/locations")], footer: LOC_FOOT })),
  e("P9", "locations", "Held number decided", "the owner keeps, moves or releases a closed location's number", M, (d) => {
    const kept = d.outcome === "kept", moved = d.outcome === "moved";
    const subject = kept || moved ? `${d.phone} now answers for ${d.target}` : `${d.phone} will be released`;
    return { tone: "info", icon: "move", label: kept ? "Number kept" : moved ? "Number moved" : "Number released", subject, headline: subject,
      summary: { text: kept ? `${d.phone} stays with ${d.business} and now answers for ${d.target}.` : moved ? `${d.phone} now answers for ${d.target}.` : `${d.phone} will be released. We'll confirm when that is done.` },
      blocks: kept || moved ? [{ t: "nowAfter", done: true, title: "What changed", items: [[d.phone, "Held", `Answers for ${d.target}`]] }] : [],
      button: ["See your numbers", L(d, "/app/settings/phone/numbers")], footer: LOC_FOOT };
  }),
  e("P10", "locations", "Main location changed", "a different location becomes the main one", M, (d) => ({
    tone: "info", icon: "store", label: "Main location", where: "Locations", subject: "Your main location changed",
    preheader: `${d.newMain} is now the main location of ${d.business}. Before, it was ${d.oldMain}.`, headline: "Your main location changed", sub: d.time,
    summary: { text: `${d.newMain} is now the main location of ${d.business}. Before, it was ${d.oldMain}.`, tiles: [["Changed by", d.changedBy], ["Main location", d.newMain, null, true]] },
    blocks: [{ t: "nowAfter", done: true, title: "What changed", items: [["Main location", d.oldMain, d.newMain]] }],
    button: ["See your locations", L(d, "/settings/locations")], footer: LOC_FOOT })),
  e("P11", "locations", "New number ordered", "a new number is ordered for a location", M, (d) => ({
    tone: "info", icon: "phone", label: "Number ordered", where: `Location: ${d.location}`, subject: `A new number for ${d.location} is ordered`,
    preheader: "Zella Voice approves every number order first. We'll email you when it's connected.", headline: `A new number for ${d.location} is ordered`,
    summary: { text: `We've asked for ${d.phone} for ${d.location}. Every number order is approved by Zella Voice first, and we'll email you when it's connected.`,
      tiles: [["Number", d.phone], ["Cost", "Included", null, true]] },
    blocks: [{ t: "timeline", title: "What happens next", steps: [["done", "check", "Number ordered", "Today", ["Done"]], ["now", "people", "Zella Voice approves the order", "Usually within one working day", ["Now"]],
      ["later", "phone", "Connected", "You get an email"]] },
      alert("If it can't go ahead", "We'll email you too, nothing is charged, and you can ask for another number or forward one you have.")],
    button: ["See the order", L(d, "/app/settings/phone/numbers")], footer: LOC_FOOT })),
  e("P16", "locations", "Number order declined", "a new number ordered for the business is declined or canceled", M, (d) => ({
    tone: "info", icon: "phone", label: "Not ordered", where: `Location: ${d.location}`, subject: `About the number for ${d.location}`,
    preheader: "Nothing was bought and nothing is charged.", headline: `About the number for ${d.location}`,
    summary: { text: `The order for ${d.phone} for ${d.location} did not go ahead, so nothing was bought and nothing is charged for it.`, tiles: [["Number", d.phone], ["Charged", "$0.00", null, true]] },
    blocks: [rows("What you can do", [["refresh", "Ask for another number", "Choose a new number in Phone settings"], ["fwd", "Forward one you have", "Keep your own number and forward it to Zella Voice"]])],
    button: ["Phone settings", L(d, "/app/settings/phone/numbers")], footer: LOC_FOOT })),
  e("P12", "locations", "Forwarding verified", "the setup test call to a forwarded location number passes", M, (d) => ({
    tone: "good", icon: "fwd", label: "Verified", where: `Location: ${d.location}`, subject: `Forwarding for ${d.location} is verified`,
    preheader: `Our test call on ${d.time} came through.`, headline: `Forwarding for ${d.location} is verified`, sub: d.time,
    summary: { text: `Our test call reached ${d.location}, so calls forwarded from ${d.phone} come through to Zella Voice.`, tiles: [["Your number", d.phone], ["Test call", "Passed", null, true]] },
    blocks: [alert("What it costs", "Nothing extra from Zella Voice. Your phone company may charge for call forwarding. Check your plan with them.", "info", "heads")],
    button: ["See today's calls", L(d, "/app/calls")], footer: LOC_FOOT })),
  e("P13", "locations", "Number moved", "a number moves to or from this business", M, (d) => {
    const into = d.direction === "in";
    const subject = into ? `${d.phone} now belongs to ${d.business}` : `${d.phone} no longer belongs to ${d.business}`;
    return { tone: "info", icon: "move", label: "Number moved", subject, headline: subject, sub: d.time,
      summary: { text: into ? `${d.phone} is now one of ${d.business}'s numbers and answers for ${d.location}.` : `${d.phone} is no longer one of ${d.business}'s numbers. Calls to it don't reach your AI receptionist any more.` },
      blocks: [alert("Kept private", "Neither side of a move is ever told the other business's name.", "lock", "info")],
      button: ["See your numbers", L(d, "/app/settings/phone/numbers")], footer: LOC_FOOT };
  }),
  e("P14", "locations", "Number released", "a number is released", M, (d) => ({
    tone: "urgent", icon: "trash", label: "Released", where: "Numbers", subject: `${d.phone} was released`, preheader: "Calls to it no longer reach you.",
    headline: `${d.phone} was released`, sub: d.time,
    summary: { text: `${d.phone} was released and no longer belongs to ${d.business}.`, tiles: [["Calls to it", "Stopped", null, true]] },
    blocks: [{ t: "nowAfter", done: true, title: "What changed", items: [[d.phone, `One of ${d.business}'s numbers`, "Not yours", "It can't be recovered"]] }],
    button: ["See your numbers", L(d, "/app/settings/phone/numbers")], footer: LOC_FOOT })),
  e("P15", "locations", "Your locations changed", "where a team member works changes (sent only to that person)", M, (d) => ({
    tone: "brand", icon: "pin", label: "Your locations", where: "Your team", subject: "Where you work changed", preheader: `${d.changedBy} changed where you work at ${d.business}.`,
    headline: "Where you work changed", summary: { text: `${d.changedBy} changed where you work at ${d.business}.` },
    blocks: [rows("Now", [["pin", "Your locations", d.locations]])],
    button: ["Open Zella Voice", L(d, "/app")], footer: { why: `where you work at ${d.business} changed.`, stop: "this email goes only to you, and only when your locations change. It is always sent." } })),
  // A Zella Voice admin sends the owner a one time link during Create Business (owner, 27 Nov 2026; ARCHITECTURE §14.4).
  // Sent by the business-email function (action mailbox_link_send). linkPath carries the one time token (in the address
  // fragment); the link works once, for 7 days, only for the owner signed in to Zella Voice.
  e("S8", "setup", "Connect your mailbox", "a Zella Voice admin sends the owner a link to connect Gmail or Outlook", M, (d) => ({
    tone: "brand", icon: "mail", label: "Business email", subject: `Send ${d.business}'s customer emails from your own address`, headline: "Connect your mailbox",
    summary: { text: "Reminders and confirmations to your customers can come from your own Gmail or Outlook address.",
      tiles: [["Link works until", d.linkExpires, null, true], ["Works for", "You only, once"]] },
    blocks: [{ t: "p", text: d.ownerInvited ? "First accept your invitation to Zella Voice, which came in its own email. Then open this link, sign in, and choose Gmail or Outlook. You sign in with Google or Microsoft on their own page and allow sending."
        : "Open this link and sign in to Zella Voice, then choose Gmail or Outlook. You sign in with Google or Microsoft on their own page and allow sending." },
      alert("Your password stays yours", "Zella Voice never sees your password and never reads your mailbox. It only sends your reminders, confirmations and other emails to your customers.", "lock", "info"),
      { t: "p", text: "If you'd rather not, there is nothing to do. Customer emails keep coming from Zella Voice's address with your business name, and you can connect your mailbox later in Settings." }],
    button: ["Connect your mailbox", L(d, d.linkPath)] })),

  // ---- sign in and access
  e("K1", "security", "New sign in", "someone signs in from a new device", M, (d) => ({
    tone: "info", icon: "shield", label: "Security", subject: "New sign in to your Zella Voice account", preheader: `${d.device}, ${d.time}.`, headline: "Was this you?", sub: d.time,
    summary: { text: "Your account just signed in on a device we haven't seen before. If it was you, you don't need to do anything." },
    blocks: [rows("The sign in", [["device", "Device", d.device], ["clock", "When", d.time]]),
      alert("Wasn't you?", "Change your password now and tell your account owner.", "lock", "urgent")],
    button: ["Review your security", L(d, "/app/settings/security/account")], footer: SEC_FOOT })),
  e("K2", "security", "Two step sign in changed", "two step sign in is turned on or off", M, (d) => ({
    tone: d.mfaOn ? "info" : "heads", icon: "shield", label: "Security", subject: d.mfaOn ? "Two step sign in was turned on" : "Two step sign in was turned off",
    headline: "Your sign in settings changed", sub: d.time,
    summary: { text: d.mfaOn ? "Two step sign in was turned on for your account." : "Two step sign in was turned off for your account. If you didn't expect this, turn it back on and tell your account owner." },
    blocks: [rows("The change", [["user", "Changed by", d.changedBy], ["clock", "When", d.time]])], button: ["Review your security", L(d, "/app/settings/security/account")], footer: SEC_FOOT })),
  e("K3", "security", "Password changed", "the password is changed or reset", M, (d) => ({
    tone: "info", icon: "key", label: "Security", subject: "Your Zella Voice password was changed", headline: "Password changed", sub: d.time,
    summary: { text: "Your password was just changed. If you didn't do this, reset it now and contact us." }, button: ["Reset your password", L(d, "/app/settings/me/security")], footer: SEC_FOOT })),
  e("K4", "security", "Your access changed", "a person's role in the business changes or is removed", M, (d) => ({
    tone: "info", icon: "user", label: "Your access", subject: `Your access to ${d.business} changed`, headline: "Your access changed",
    summary: { text: `${d.changedBy} changed your role in ${d.business}. What you can see and do in Zella Voice now follows the new role.` },
    blocks: [rows("Now", [["user", "New role", up(String(d.newRole))]])], button: ["Open Zella Voice", L(d, "/app")], footer: SEC_FOOT })),

  // ---- summaries (may be playful, one light line)
  e("R1", "summaries", "Daily summary", "each morning, when there is something to report", O, (d) => ({
    tone: "info", icon: "chart", label: "Daily summary", subject: `Yesterday at ${d.business}: ${d.calls} calls, ${d.booked} booked`,
    preheader: `${d.missed} callers are waiting for a call back.`, headline: `${d.calls} calls, ${d.booked} booked`,
    summary: { text: `Your receptionist answered ${d.answeredRate} of calls yesterday.`, tiles: [["Calls", String(d.calls)], ["Booked", String(d.booked), null, true], ["New leads", String(d.newLeads)], ["Call back", String(d.missed)]] },
    button: ["Open Today", L(d, "/app")] })),
  e("R2", "summaries", "Weekly review", "Monday morning", O, (d) => ({
    tone: "brand", icon: "star", label: "Your week", subject: `Your week at ${d.business}`, preheader: `${d.calls} calls answered and ${d.booked} bookings.`,
    headline: `Busy week: ${d.booked} bookings`,
    summary: { text: `Your AI receptionist answered ${d.calls} calls and booked ${d.booked} appointments this week. ${d.busiestDay} was your busiest day.`,
      tiles: [["Calls answered", String(d.calls)], ["Bookings", String(d.booked), null, true], ["New leads", String(d.newLeads)]] },
    blocks: [rows("Worth a look", [["info", "Questions it couldn't answer", String(d.questions)]])], button: ["See the full week", L(d, "/app/reports")] })),
  e("R3", "summaries", "Monthly report", "the first of each month", O, (d) => ({
    tone: "brand", icon: "chart", label: "Your month", subject: `${d.business}: your month with Zella Voice`, headline: "Your month in numbers",
    summary: { text: `Here is ${d.month} at ${d.business}.`, tiles: [["Calls answered", String(d.calls)], ["Booked", String(d.booked), null, true], ["Minutes used", `${num(d.minutesUsed)} of ${num(d.minutesIncluded)}`]] },
    button: ["Open reports", L(d, "/app/reports")] })),

  // ---- alerts (no caller or customer details, ever)
  e("L1", "alerts", "Urgent: a person is needed", "an emergency or urgent call needs someone now", M, (d) => ({
    tone: "urgent", icon: "warn", label: "Urgent", subject: "Urgent: a caller needs a person now", headline: "A caller needs a person now",
    summary: { text: "Your AI receptionist marked a call as urgent and could not reach anyone on your team. Please call back as soon as you can." },
    blocks: [alert("Caller details are in the app only", "We never put a caller's name, number or words in email. Open the call to see them.", "lock", "info")],
    button: ["Open the call", L(d, "/app/calls")], footer: SVC_FOOT })),
  e("L2", "alerts", "Callbacks waiting", "callbacks are overdue", O, (d) => ({
    tone: "heads", icon: "phone", label: "Callbacks", subject: `${d.missed} callers are still waiting to hear from you`, headline: "Callbacks are waiting",
    summary: { text: `${d.missed} callers asked for a call back and haven't heard from anyone yet.`, tiles: [["Waiting", String(d.missed), null, true]] }, button: ["See callbacks", L(d, "/app/callbacks")] })),
  e("L3", "alerts", "Calendar disconnected", "the connected calendar stops syncing", M, (d) => ({
    tone: "heads", icon: "cal", label: "Calendar", subject: "Your calendar stopped syncing", headline: "Let's reconnect your calendar",
    summary: { text: "Your AI receptionist can't see your calendar right now, so it is offering only times it is sure about. Reconnect it to offer every free time again." },
    button: ["Reconnect", L(d, "/app/settings/calendar/connections")], footer: SVC_FOOT })),
  e("L4", "alerts", "A connection stopped working", "an integration fails repeatedly", M, (d) => ({
    tone: "heads", icon: "refresh", label: "Connection", subject: "A connection to Zella Voice stopped working", headline: "A connection needs you",
    summary: { text: "One of your connected apps stopped answering. Nothing is lost; new items will catch up once it is reconnected." },
    blocks: [rows("Which one", [["globe", "Connection", d.connection]])], button: ["Open integrations", L(d, "/app/settings/integrations/available")], footer: SVC_FOOT })),
  e("L5", "alerts", "Google reviews disconnected", "review syncing stops", O, (d) => ({
    tone: "heads", icon: "star", label: "Reviews", subject: "Google reviews stopped syncing", headline: "Reconnect your reviews",
    summary: { text: "New Google reviews aren't coming into Zella Voice. Reconnect to keep seeing them and drafting replies." }, button: ["Reconnect", L(d, "/app/reviews")] })),
  e("L6", "alerts", "Weekend on call cover", "Thursday or Friday, when part of the weekend has nobody on call", O, (d) => ({
    tone: "heads", icon: "people", label: "On call", subject: "Gaps in this weekend's on call cover", headline: "Who's on call this weekend?",
    summary: { text: `Nobody is on call from ${d.onCallFrom}. Calls that need a person will go to voicemail then.` }, button: ["Open the on call schedule", L(d, "/app/team")] })),
  e("L7", "alerts", "Weekly spam report", "Monday, when spam was stopped", O, (d) => ({
    tone: "info", icon: "shield", label: "Spam stopped", subject: "Spam your AI receptionist stopped this week", headline: "Spam kept out of your day",
    summary: { text: "Your AI receptionist kept these away from your team.", tiles: [["Spam calls", String(d.spamCalls), null, true], ["Spam messages", String(d.spamMessages)]] },
    button: ["Spam protection", L(d, "/app/spam")] })),
  e("L8", "alerts", "Texts not delivered", "several texts to customers fail", O, (d) => ({
    tone: "heads", icon: "mail", label: "Texts", subject: "Some texts weren't delivered", headline: "Some texts didn't arrive",
    summary: { text: "A few texts to your customers were not delivered. Usually the number is wrong or can't receive texts." }, button: ["See which ones", L(d, "/app/messages")] })),
  e("L9", "alerts", "Questions your AI receptionist couldn't answer", "weekly, when callers asked something it didn't know", O, (d) => ({
    tone: "info", icon: "info", label: "Knowledge", subject: `${d.questions} questions your AI receptionist couldn't answer`, headline: "Teach your AI receptionist something new",
    summary: { text: `Callers asked ${d.questions} questions this week that your AI receptionist didn't have an answer for. Add the answers and it will know next time.` },
    button: ["Add answers", L(d, "/app/knowledge")] })),

  // ---- texts and emails used: 80% and 100% (BIL-5, REQ-BIL-21); the 105% stop is M21
  ...[["U1", "texts", 80], ["U2", "texts", 100], ["U3", "emails", 80], ["U4", "emails", 100]].map(([code, what, pct]) =>
    e(code, "usage", pct === 80 ? `80% of ${what} used` : `${up(what)} used up`, `${what} reach ${pct}% of the plan`, pct === 100 ? M : O, (d) => ({
      tone: pct === 100 ? "urgent" : "heads", icon: "mail", label: up(what),
      subject: pct === 100 ? `This month's ${what} are used up` : `You've used 80% of this month's ${what}`,
      headline: pct === 100 ? `This month's ${what} are used up` : `You've used 80% of your ${what}`,
      summary: { text: pct === 100 ? `Appointment confirmations and reminders still go out from a small reserve. Other ${what} wait until your plan renews or you add a pack.`
        : `At 100%, other ${what} pause until your plan renews or you add a pack. Appointment ${what === "texts" ? "reminders" : "emails"} keep going out from a small reserve until that runs out too.`,
        tiles: [["Used", String(d.used), `of ${d.included}`, true], ["Renews", d.renewDate]] },
      blocks: [{ t: "meter", label: `${up(what)} used this month`, pct, marks: [`${d.used} used`, `${d.included} in your plan`] }],
      button: [`Add a ${what} pack`, L(d, BILLING)], footer: pct === 100 ? BILL_FOOT : { why: "you're on the billing list for this account.", stop: "You can turn this email off in Settings > Notifications. The email at 100% is always sent." } }))),

  // ---- service and privacy
  e("V1", "service", "Service incident", "a problem affects calls or messages", M, (d) => ({
    tone: "heads", icon: "warn", label: "Service notice", subject: `We're working on it: ${d.incident.toLowerCase()}`, headline: d.incident, sub: `Started ${d.started}`,
    summary: { text: "Our team is working on it now, and we'll email you when it's resolved. The status page shows what's affected." },
    blocks: [{ t: "timeline", title: "Where we are", steps: [["done", "warn", "We spotted the problem", d.started, ["Found"]], ["now", "refresh", "We're fixing it", "Now", ["Now"]], ["later", "mail", "We email you when it's fixed", "As soon as it is"]] }],
    button: ["Open the status page", L(d, "/status")], footer: SVC_FOOT })),
  e("V2", "service", "Incident resolved", "the incident is fixed", M, (d) => ({
    tone: "good", icon: "check", label: "Resolved", subject: "Resolved: everything is running normally", headline: "Everything is running normally", sub: `Fixed ${d.resolved}`,
    summary: { text: "The problem is fixed. Thank you for your patience." }, footer: SVC_FOOT })),
  e("V3", "service", "Scheduled maintenance", "7 days before planned maintenance", M, (d) => ({
    tone: "info", icon: "clock", label: "Maintenance", subject: `Planned maintenance on ${d.maintenanceDay}`, headline: "A short planned update",
    summary: { text: `On ${d.maintenanceDay} between ${d.maintenanceWindow} your time, the app may be slow. Your AI receptionist keeps answering calls throughout.` }, footer: SVC_FOOT })),
  e("V4", "service", "Terms updated", "30 days before the terms or privacy policy change", M, (d) => ({
    tone: "info", icon: "doc", label: "Terms", subject: "We're updating our terms", headline: "Our terms are changing",
    summary: { text: `Our terms of service change on ${d.termsDate}. Here is what is different, in plain words.` }, button: ["Read the changes", L(d, "/terms")], footer: SVC_FOOT })),
  e("V5", "service", "Privacy request received", "a customer asks to see or delete their data", M, (d) => ({
    tone: "heads", icon: "shield", label: "Privacy request", subject: "A privacy request needs an answer", headline: "A privacy request came in",
    summary: { text: "Someone asked to see or delete the information you hold about them. The law gives you a deadline to answer, and Zella Voice tracks it for you.", tiles: [["Answer by", d.answerBy, null, true]] },
    button: ["Open the request", L(d, "/app/settings/security/privacy")], footer: SVC_FOOT })),
  e("V6", "service", "Data export ready", "an export the owner asked for is ready", M, (d) => ({
    tone: "good", icon: "doc", label: "Export", subject: "Your data export is ready", headline: "Your export is ready",
    summary: { text: "The export you asked for is ready. The button opens a Zella Voice page where you download it. The link works for up to 24 hours, only for this export. After that, sign in to Zella Voice and ask for a new export. Please don't forward this email." },
    // D-92: the stored copy carries EXPORT_LINK_PLACEHOLDER; the sender puts the real link in as it sends (D-84); it works for 24 hours, any number of times (D-368)
    button: ["Download your export", d.exportLink || L(d, "/app/settings/security/data")], footer: SVC_FOOT })),

  // ---- the Must emails of the email review (2 Dec 2026). Each is queued in the same transaction as its event
  // (sql/zella_email_must.sql), one key per event. "Waiting" in the name: the event's own function doesn't exist yet,
  // so the template and its call point (zella_business_email) are ready and nothing calls them yet.
  e("M1", "must", "Account read only (waiting)", "an invoice is 3 days unpaid and the account becomes read only", M, (d) => ({
    tone: "urgent", icon: "lock", label: "Read only", subject: `Your account is read only until ${d.amount} is paid`, headline: "Your account is read only", sub: `Since ${d.readOnlyAt}`,
    summary: { text: `Invoice ${d.invoice} for ${d.amount} is still unpaid. Your AI receptionist still answers every call.`, tiles: [["Amount due", d.amount, null, true], ["Service pauses", d.pauseAt]] },
    blocks: [rows("What still works", [["phone", "Answering every call", "As usual", ["Works", "good"]]], "good"), rows("What's read only", [["lock", "Settings and changes", "You can look, not change", ["Read only"]]])],
    button: ["Pay now", PAY(d)], footer: BILL_FOOT })),
  e("M2", "must", "Message only", "Zella Voice switches the receptionist to taking messages only", M, (d) => ({
    tone: "urgent", icon: "mail", label: "Message only", subject: "Your AI receptionist is taking messages only",
    preheader: "Every call is still answered. Bookings and outgoing texts are paused while we fix a problem.", headline: "Your AI receptionist is taking messages only", sub: `Since ${d.since}`,
    summary: { text: "Zella Voice switched your receptionist to taking messages while we fix a problem. Every call is still answered.", tiles: [["Calls answered", "Yes", null, true], ["Bookings", "Paused"]] },
    blocks: [rows("What still works", [["phone", "Answering every call", "As usual", ["Works", "good"]], ["warn", "Emergencies and transfers to your team", "As usual", ["Works", "good"]]], "good"),
      rows("What's paused", [["cal", "New bookings", "Callers leave a message instead", ["Paused"]], ["mail", "Outgoing texts and emails", "Kept in the queue, not lost", ["Paused"]],
        ["refresh", "Automatic callbacks", "Kept in the queue", ["Paused"]]]),
      alert("Why", d.cause)],
    button: ["See what's waiting", L(d, "/app")], footer: SVC_FOOT })),
  e("M3", "must", "Back to full service", "message only ends", M, (d) => ({
    tone: "good", icon: "check", label: "Back to normal", subject: "Your AI receptionist is back to full service", preheader: `Bookings, texts, emails and callbacks restarted ${d.time}.`,
    headline: "Your AI receptionist is back to full service", sub: d.time,
    summary: { text: "Bookings, outgoing texts, emails and automatic callbacks are back on." },
    blocks: [{ t: "timeline", title: "What happened", steps: [["done", "mail", "Message only", `From ${d.since}`, ["Done"]], ["now", "check", "Full service", d.time, ["Now"]]] },
      alert("What goes out now", "Texts and callbacks that waited are each checked again against your rules and contact hours before they're sent.")],
    button: ["Open Today", L(d, "/app")], footer: SVC_FOOT })),
  e("M4", "must", "Account suspended", "Zella Voice suspends the business (policy, a disputed payment, misuse)", M, (d) => ({
    tone: "urgent", icon: "lock", label: "Suspended", subject: "Your Zella Voice account is suspended", preheader: "Your data is kept. Here's how to resolve it.",
    headline: "Your Zella Voice account is suspended", sub: `Since ${d.since}`,
    summary: { text: "We suspended your account. Your data is kept and nothing is deleted.",
      tiles: [["Calls go to", d.hasFallback ? d.fallbackPhone : "A short message", d.hasFallback ? "Your fallback" : null, true], ["Your data", "Kept"]] },
    blocks: [rows("Details", [["info", "Reason", d.cause], ["phone", "Calls now", d.hasFallback ? `Forwarded to ${d.fallbackPhone}. Your receptionist doesn't answer.` : "Callers hear a short message that the business can't take their call right now."],
      ["pause", "Texts, emails and automations", "Stopped"]]),
      { t: "checklist", title: "To resolve it", items: [[false, "Reply to this email or contact support", "We'll tell you exactly what we need"]] }],
    button: ["Contact support", has(d, "supportEmail") ? `mailto:${d.supportEmail}` : L(d, "/app/settings/help/tickets")], footer: SVC_FOOT })),
  e("M5", "must", "Suspension lifted", "a suspension by Zella Voice is lifted", M, (d) => ({
    tone: "good", icon: "bolt", label: "Active again", subject: "Your Zella Voice account is active again", preheader: `Your AI receptionist answers calls again from ${d.time}.`,
    headline: "Your Zella Voice account is active again", sub: d.time,
    summary: { text: "Your AI receptionist answers your calls again, and your texts and automations restarted.", tiles: [["Calls", "Answered", null, true], ["Data", "All kept"]] },
    blocks: [{ t: "nowAfter", done: true, title: "What changed", items: [["Calls to your numbers", "Not answered by your receptionist", "Your AI receptionist"]] }],
    button: ["Open Today", L(d, "/app")], footer: SVC_FOOT })),
  e("M6", "must", "Emergency not acknowledged (waiting)", "an emergency call is not acknowledged for 15 minutes", M, (d) => ({
    tone: "urgent", icon: "warn", label: "Emergency", subject: "An emergency call still needs a person", preheader: `It came in ${d.cameIn}, and no one has acknowledged it.`,
    headline: "An emergency call still needs a person", sub: `Came in ${d.cameIn}`,
    summary: { text: `No one has acknowledged it for ${d.minutes} minutes. Open it, then call back or mark it handled.`, tiles: [["Waiting", `${d.minutes} min`, null, true]] },
    blocks: [alert("Details are in the app only", "No caller name, number or words in email, for every business.", "lock", "info")],
    button: ["Open the call", L(d, "/app/calls")], footer: { why: "you're on call, or you're an owner and the person on call hasn't answered.", stop: "emergency emails are always sent to whoever is on call. Change the on call rota in Settings > On call." } })),
  e("M8", "must", "Number move notice (waiting)", "a move of the business's number to another account is approved", M, (d) => ({
    tone: "heads", icon: "move", label: "Number moving", subject: `A move of ${d.phone} was approved: it moves on ${d.moveAt}`, preheader: "If you didn't agree to this, reply now or call us.",
    headline: `${d.phone} moves on ${d.moveAt}`,
    summary: { text: "A move of this number to another Zella Voice account was approved with your consent. It stays yours until then.", tiles: [["Number", d.phone], ["Moves", d.moveAt, null, true]] },
    blocks: [rows("Consent we recorded", [["user", "Agreed by", d.consentBy], ["clock", "When", d.consentAt]]),
      alert("Didn't agree to this?", `Reply to this email or call us before ${d.moveAt}. We stop the move.`, "shield", "urgent")],
    button: ["Stop the move", L(d, "/app/settings/phone/numbers")], footer: LOC_FOOT })),
  e("M9", "must", "Texting approved (waiting)", "the carriers approve the business's texting registration", M, (d) => ({
    tone: "good", icon: "check", label: "Texting approved", subject: `Texting is approved for ${d.business}`, preheader: "Your receptionist can now text your customers, within your rules.",
    headline: "Texting is approved", sub: `Approved ${d.date}`,
    summary: { text: "The phone carriers approved your texting registration. Until now, texts went only to you. From now on, your receptionist can text your customers, within your rules.",
      tiles: [["Numbers covered", String(d.numbers), null, true]] },
    button: ["Check your texting rules", L(d, "/app/settings/messages/config")], footer: SVC_FOOT })),
  e("M10", "must", "Texting needs a change (waiting)", "the carriers reject the texting registration or ask for changes", M, (d) => ({
    // no fix-by date: the carriers give none (owner decision AA33)
    tone: "heads", icon: "doc", label: "Needs a change", subject: "Your texting registration needs a change", preheader: "Texts still go only to you until it's fixed.",
    headline: "Your texting registration needs a change", summary: { text: "The phone carriers didn't approve it yet. Texts still go only to you until it's fixed.", tiles: [["Texts to customers", "Not yet", null, true], ["Calls", "Not affected"]] },
    blocks: [alert("What the carriers said", d.carrierSaid, "info", "heads")], button: ["Fix the registration", L(d, "/app/settings/messages/config")], footer: SVC_FOOT })),
  e("M11", "must", "Texts paused (waiting)", "outbound texts are paused for carrier spam flags or complaints", M, (d) => ({
    tone: "urgent", icon: "pause", label: "Texts paused", subject: `Texts from ${d.business} are paused`, headline: `Texts from ${d.business} are paused`, sub: `Since ${d.since}`,
    summary: { text: "We paused outgoing texts while we look into it with the phone carriers. Calls are not affected." },
    blocks: [alert("Why", d.cause)], button: ["See your texting", L(d, "/app/settings/messages/config")], footer: SVC_FOOT })),
  // M12 stages (sql/zella_ownership_transfer.sql, owner decision AA31): code (to the owner who asked), requested (the
  // code was entered; waiting for the new owner), accepted (the 48 hour wait), cancelled, completed. The code, accepted
  // and cancelled stages and the requested wording are new, for the owner's review before email_live (COM-9).
  e("M12", "must", "Ownership transfer (waiting)", "a transfer of ownership is requested, and when it completes", M, (d) => {
    const stage = has(d, "stage") ? d.stage : "requested";
    if (stage === "completed") return {
      tone: "good", icon: "key", label: "Ownership", subject: `Ownership of ${d.business} was transferred`, headline: `${d.newOwnerName} is now the owner`, sub: `Completed ${d.time}`,
      summary: { text: "The 48 hour wait ended with no cancellation, so ownership moved. The previous owner stays on the team as an admin. Both of you get this email." },
      blocks: [{ t: "nowAfter", done: true, title: "What changed", items: [["Owner", d.changedBy, d.newOwnerName, "Billing, ownership and deletion"]] }],
      button: ["Open Zella Voice", L(d, "/app")], secondary: has(d, "documentUrl") ? [["Download the transfer record (PDF)", d.documentUrl]] : [], footer: SEC_FOOT };
    if (stage === "code") return {
      tone: "heads", icon: "key", label: "Ownership", subject: `Your code to transfer ownership of ${d.business}`, preheader: `It works until ${d.until}.`,
      headline: "Your confirmation code", sub: `Works until ${d.until}`,
      summary: { text: `Enter this code in Zella Voice to confirm that ownership of ${d.business} should move to ${d.newOwner}. If you didn't ask for this, don't share the code and contact us.`,
        tiles: [["Code", d.code, null, true], ["Works until", d.until]] },
      button: ["Open Zella Voice", L(d, "/app/settings/team/members")], footer: SEC_FOOT };
    if (stage === "accepted") return {
      tone: "heads", icon: "key", label: "Ownership", subject: `Ownership of ${d.business} moves on ${d.until}`, preheader: `It completes ${d.until} unless it's canceled.`,
      headline: `${d.newOwnerName} accepted`, sub: `Accepted ${d.time}`,
      summary: { text: `Ownership of ${d.business} moves after a 48 hour wait. Until then, the current owner or Zella Voice can cancel it.`, tiles: [["Completes", d.until, null, true], ["Wait", "48 hours"]] },
      blocks: [rows("The request", [["user", "Asked by", d.changedBy], ["mail", "New owner's email", d.newOwner]])],
      button: ["See the transfer", L(d, "/app/settings/team/members")], footer: SEC_FOOT };
    if (stage === "expired") return {
      tone: "info", icon: "key", label: "Ownership", subject: `The request to transfer ownership of ${d.business} expired`, headline: "The request to transfer ownership expired", sub: `Expired ${d.time}`,
      summary: { text: "The new owner didn't accept it within 7 days, so nothing changed. The owner stays the same. To try again, the owner can make a new request." },
      button: ["See your team", L(d, "/app/settings/team/members")], footer: SEC_FOOT };
    if (stage === "cancelled") return {
      tone: "info", icon: "key", label: "Ownership", subject: `The transfer of ownership of ${d.business} was canceled`, headline: "The transfer of ownership was canceled", sub: `Canceled ${d.time}`,
      summary: { text: "Nothing changed. The owner stays the same." },
      blocks: [rows("Canceled", [["user", "Canceled by", d.cancelledBy], ["clock", "When", d.time]])],
      button: ["See your team", L(d, "/app/settings/team/members")], footer: SEC_FOOT };
    return {
      tone: "heads", icon: "key", label: "Ownership", subject: `A request to transfer ownership of ${d.business}`, preheader: "Nothing changes until the new owner accepts.",
      headline: "A request to transfer ownership", sub: `Requested ${d.time}`,
      summary: { text: `${d.changedBy} asked to transfer ownership of ${d.business}. Nothing changes until the new owner accepts. Then there's a 48 hour wait, and the current owner or Zella Voice can cancel it until it completes.`,
        tiles: [["Waiting for", "The new owner to accept", null, true], ["Then", "48 hour wait"]] },
      blocks: [rows("The request", [["user", "Asked by", d.changedBy], ["mail", "New owner's email", d.newOwner]])],
      button: ["See the transfer", L(d, "/app/settings/team/members")], footer: SEC_FOOT };
  }),
  e("M13", "must", "Support access opened (waiting)", "Zella Voice support opens part of the account for a ticket", M, (d) => ({
    tone: "info", icon: "people", label: "Support access", subject: "Zella Voice support opened your account", preheader: `For ticket ${d.ticket}, until ${d.until}.`,
    headline: "Zella Voice support opened your account", sub: `From ${d.time} until ${d.until}`,
    summary: { text: "A support specialist can see parts of your account to work on your ticket. Everything they open is recorded.", tiles: [["Ticket", d.ticket], ["Access ends", d.until, null, true]] },
    blocks: [rows("What they can see", [["doc", "Areas", d.areas], ["info", "Reason", d.cause]]), alert("Didn't ask for help?", "Reply to this email and we'll close the access at once.", "shield", "urgent")],
    button: ["See support access", L(d, "/app/settings/security/audit")], footer: SEC_FOOT })),
  e("M14", "must", "Impersonation (waiting)", "Zella Voice support starts or ends acting as a team member", M, (d) => ({
    tone: "heads", icon: "user", label: "Support access", subject: `Zella Voice support is acting as ${d.person}`, preheader: `Started ${d.time}, ends by ${d.until}. You can end it now.`,
    headline: `Zella Voice support is acting as ${d.person}`, sub: `Started ${d.time}`,
    summary: { text: `A support specialist sees ${d.business} as ${d.person} sees it, for ticket ${d.ticket}. It ends by itself.`, tiles: [["Ends by", d.until, null, true], ["Ticket", d.ticket]] },
    blocks: [rows("While it's on", [["info", "Banner", `Everyone at ${d.business} sees that support is acting as ${d.person}`], ["doc", "Record", "Every page and action is in your audit log"]])],
    button: ["End it now", L(d, "/app/settings/security/audit")], footer: SEC_FOOT })),
  e("M15", "must", "New owner or admin", "someone is made an owner or admin of the business", M, (d) => {
    const a = d.newRole === "owner" ? "an owner" : "an admin";
    return { tone: "info", icon: "user", label: "Access", subject: `${d.person} is now ${a} of ${d.business}`, headline: `${d.person} is now ${a}`, sub: d.time,
      summary: { text: `${d.person} can now ${d.newRole === "owner" ? "manage billing, ownership and everything else" : "change settings, the team and automations"} at ${d.business}.` },
      blocks: [rows("The change", [["user", "Changed by", d.changedBy], ["clock", "When", d.time]]), alert("Not expected?", "If you didn't expect this, reply to this email or contact us at once.", "shield", "urgent")],
      button: ["See your team", L(d, "/app/settings/team/members")], footer: SEC_FOOT };
  }),
  e("M16", "must", "Data export started", "an export of the business's data starts", M, (d) => ({
    tone: "info", icon: "doc", label: "Export", subject: `An export of ${d.business}'s data was started`, headline: "An export of your data was started", sub: d.time,
    summary: { text: "We're preparing a copy of your business's data. You get an email when it's ready." },
    blocks: [rows("The export", [["user", "Asked by", d.changedBy], ["list", "What it covers", d.scope]]), alert("Not expected?", "Reply to this email or contact us and we'll stop it.", "shield", "urgent")],
    button: ["See your exports", L(d, "/app/settings/security/data")], footer: SEC_FOOT })),
  e("M17", "must", "Privacy request due", "a privacy request is 21 days old, 28 days old, and when it's overdue", M, (d) => {
    const late = d.stage === "overdue";
    return { tone: late ? "urgent" : "heads", icon: "shield", label: "Privacy request",
      subject: late ? "A privacy request is overdue" : `A privacy request is due on ${d.dueOn}`, headline: late ? "A privacy request is overdue" : `A privacy request is due on ${d.dueOn}`,
      summary: { text: late ? "Its deadline has passed. Please answer it now." : "The law gives you a deadline to answer, and Zella Voice tracks it for you.",
        tiles: [["Received", d.receivedOn], ["Due", d.dueOn, null, true], ...(late ? [] : [["Days left", String(d.daysToGo)]])] },
      blocks: [rows("The request", [["doc", "Kind", d.requestKind]])],
      button: ["Open the request", L(d, "/app/settings/security/privacy")], footer: SVC_FOOT };
  }),
  e("M18", "must", "Data being deleted", "just before an ended business's data is deleted (the purge's own job, owner decision AA29)", M, (d) => ({
    tone: "info", icon: "trash", label: "Deleting", subject: `${d.business}'s data is being deleted`, preheader: "This is final: it can't be undone.",
    headline: `${d.business}'s data is being deleted`, sub: d.date,
    summary: { text: "As planned after your cancellation, we are deleting your business's data now. This is final: it can't be undone or recovered." },
    blocks: [rows("What is deleted", [["trash", "Everything in your account", "Calls, messages, customers, bookings, settings, files and your team's access"]]),
      rows("What is kept", [["shield", "Only the audit record", "That the account existed and was deleted, and when. Not this email address, and nothing else."]])],
    footer: { why: `you were the owner of ${d.business}.`, stop: "this is the last email about this account. It is always sent, and we don't keep your address afterwards." } })),
  e("M21", "must", "All texts or emails stopped", "texts or emails reach 105%: the reserve is used too", M, (d) => {
    const w = d.resource === "emails" ? "emails" : "texts";
    return { tone: "urgent", icon: "pause", label: `${up(w)} stopped`, subject: `All ${w} have stopped, including reminders`, headline: `All ${w} have stopped, including reminders`,
      summary: { text: `This month's ${w} and the small reserve for reminders are used up, so no ${w} go out until your plan renews or you add a pack. Calls are still answered.`,
        tiles: [["Used", String(d.used), `of ${d.included}`, true], ["Renews", d.renewDate]] },
      blocks: [{ t: "meter", label: `${up(w)} used this month`, pct: 100, marks: [`${d.used} used`, `${d.included} in your plan`] }],
      button: [`Add a ${w} pack`, L(d, BILLING)], footer: BILL_FOOT };
  }),
  // stage "applied" (sql/zella_email_industry_updates.sql): the 90 days ended and the update applied by itself (I3); the
  // owner can undo it for 30 days. New wording, for the owner's review with the others before email_live (COM-9).
  e("M22", "must", "Industry update (waiting)", "an update to the business's industry setup is available, and its reminders", M, (d) => (has(d, "stage") && d.stage === "applied" ? {
    tone: "info", icon: "refresh", label: "Update", subject: "An update to how your AI receptionist works was applied", headline: "The update to your AI receptionist was applied", sub: `Applied ${d.time}`,
    summary: { text: "The time to review it ended, so it applied by itself. Your own changes are kept.", tiles: [["Applied", d.time, null, true], ["You can undo it until", d.undoUntil]] },
    blocks: [rows("What changed", [["info", "Change", d.change]])], button: ["Review the update", L(d, "/app/settings/receptionist/overview")], footer: SVC_FOOT } : {
    tone: "info", icon: "refresh", label: "Update", subject: "An update to how your AI receptionist works", headline: "An update to how your AI receptionist works",
    summary: { text: "Your own changes are kept. Review the update and accept it, or it applies by itself on the date below.", tiles: [["Accept by", d.acceptBy, null, true], ["Applies by itself", d.autoApply]] },
    blocks: [rows("What changes", [["info", "Change", d.change]])], button: ["Review the update", L(d, "/app/settings/receptionist/overview")], footer: SVC_FOOT })),
  e("M23", "must", "Safety wording updated (waiting)", "Zella Voice changes a safety line for every business", M, (d) => ({
    tone: "heads", icon: "shield", label: "Safety", subject: "We updated your AI receptionist's safety wording", headline: "We updated your AI receptionist's safety wording", sub: d.time,
    summary: { text: "This change applies to every business on Zella Voice, so your receptionist always handles safety the same careful way." },
    blocks: [rows("What changed", [["info", "Change", d.change]])], button: ["See your receptionist", L(d, "/app/settings/receptionist/overview")], footer: SVC_FOOT })),
  e("M24", "must", "Your receptionist's settings changed", "Zella Voice changes the receptionist's languages or greeting; anyone changes its voice, or a new default voice reaches it", M, (d) => ({
    tone: "info", icon: "spark", label: "Your receptionist", subject: `Your AI receptionist's ${d.setting.toLowerCase()} changed`, headline: `Your AI receptionist's ${d.setting.toLowerCase()} changed`, sub: d.time,
    summary: { text: d.changedBy === "Zella Voice" ? "Zella Voice changed this setting for you. Everything else stays as it was." : `${d.changedBy} changed this setting. Everything else stays as it was.` },
    blocks: [{ t: "nowAfter", done: true, title: "What changed", items: [[d.setting, d.before, d.after]] }, rows("Who and when", [["user", "Changed by", d.changedBy], ["clock", "When", d.time]])],
    button: ["See your receptionist", L(d, "/app/settings/receptionist/overview")], footer: SVC_FOOT })),
  e("M25", "must", "Where calls go changed", "the transfer or fallback number changes", M, (d) => ({
    tone: "info", icon: "fwd", label: "Your calls", subject: "Where your calls go changed", headline: "Where your calls go changed", sub: d.time,
    summary: { text: `${d.setting} changed.` },
    blocks: [{ t: "nowAfter", done: true, title: "What changed", items: [[d.setting, d.before, d.after]] }, rows("Who and when", [["user", "Changed by", d.changedBy], ["clock", "When", d.time]]),
      alert("Not expected?", "If you didn't expect this, reply to this email or contact us at once.", "shield", "urgent")],
    button: ["See where calls go", L(d, "/app/settings/receptionist/overview")], footer: SVC_FOOT })),
  e("M27", "must", "Invitation expired", "an owner's invitation expires before it's accepted", M, (d) => ({
    tone: "info", icon: "mail", label: "Invitation", subject: `Your invitation to ${d.business} expired`, headline: `Your invitation to ${d.business} expired`, sub: `Expired ${d.expiredOn}`,
    summary: { text: "For your security, invitations work for a limited time. Reply to this email and we'll send you a new one." },
    footer: { why: `you were invited to ${d.business} on Zella Voice.`, stop: "we don't email you about this invitation again. It is always sent." } })),

  // ---- billing (docs/BILLING_EMAILS.md): plain words, every amount with its period and currency
  e("A1", "billing_a", "Welcome, payment received", "the first invoice is paid", M, (d) => ({
    tone: "good", icon: "receipt", label: "Paid", subject: `Welcome to Zella Voice: payment of ${d.amount} received`, headline: "Payment received. Welcome aboard",
    summary: { text: "Thank you. Your plan is active.", tiles: [["Paid", d.amount, null, true], ["Plan", d.plan]] },
    blocks: [{ t: "receipt", title: "Receipt", status: ["Paid", "good"], lines: [[`${d.plan} plan`, d.amount, d.period]], total: ["Paid", d.amount], note: "Amounts in US dollars. Your receipt is in Settings > Billing." }],
    button: ["View your receipt", L(d, INVOICES)], footer: BILL_FOOT })),
  e("A2", "billing_a", "Trial started", "a card is saved and the trial begins", M, (d) => ({
    tone: "brand", icon: "spark", label: "Trial", subject: "Your trial has started", headline: "Your trial has started",
    // a card known: the charge it will take; none known: never a saved card, ask for one (as A3 does)
    // auto-debit off (send_invoice, PR #191 review): an invoice, never a card charge
    // automatic payment not known (Stripe's update recorded no mode, CodeAnt on #687): neutral words, never a charge,
    // and never a promise that the plan continues (the facts: when the trial ends, the price, where to see how it's paid)
    summary: { text: has(d, "autoPayOn") && d.autoPayOn === false ? `Nothing is charged today. On ${d.trialEnd} we will email your invoice for ${d.amount}, to pay by the link in the email or in the app.`
      : autoPayUnknown(d) ? `Nothing is charged today. Your trial ends on ${d.trialEnd}, and the plan is ${d.amount} after that. You can see how you pay in Zella Voice, under Settings > Billing.`
      : d.hasCard ? `Nothing is charged today. Unless you cancel, we will charge your ${cardText(d)} ${d.amount} on ${d.trialEnd}.`
      : `Nothing is charged today. Add a card before ${d.trialEnd} so your plan continues at ${d.amount} when the trial ends.`,
      tiles: [["Trial ends", d.trialEnd], [autoPayUnknown(d) ? "Then" : "First charge", d.amount, null, true]] },
    button: (has(d, "autoPayOn") && d.autoPayOn === false) || autoPayUnknown(d) || d.hasCard ? ["Billing settings", L(d, BILLING)] : ["Add a card", L(d, INVOICES)], footer: BILL_FOOT })),
  e("A3", "billing_a", "Trial ending soon", "3 days before the trial ends", M, (d) => ({
    tone: "info", icon: "clock", label: "Trial", subject: `Your trial ends on ${d.trialEnd}`, headline: "Your trial ends soon",
    // a card known: the scheduled charge; none known: payment needed, add a card (BILLING_EMAILS A3)
    // auto-debit off (send_invoice, PR #191 review): an invoice, never a card charge
    summary: { text: has(d, "autoPayOn") && d.autoPayOn === false ? `On ${d.trialEnd} we will email your invoice for ${d.amount}, to pay by the link in the email or in the app.`
      : autoPayUnknown(d) ? `Your trial ends on ${d.trialEnd}, and the plan is ${d.amount} after that. You can see how you pay in Zella Voice, under Settings > Billing.`
      : d.hasCard ? `On ${d.trialEnd} we will charge your ${cardText(d)} ${d.amount} and your plan continues. Nothing to do.`
      : `Add a card before ${d.trialEnd} so your plan continues at ${d.amount} when the trial ends.`, tiles: [["Trial ends", d.trialEnd, null, true], ["Then", d.amount]] },
    button: (has(d, "autoPayOn") && d.autoPayOn === false) || autoPayUnknown(d) || d.hasCard ? ["Billing settings", L(d, BILLING)] : ["Add a card", L(d, INVOICES)], footer: BILL_FOOT })),
  e("A4", "billing_a", "Trial converted, paid", "the first charge after the trial succeeds", M, (d) => ({
    tone: "good", icon: "check", label: "Paid", subject: `Payment received: ${d.amount}`, headline: "Your plan is active",
    summary: { text: "Your trial is over and your first payment went through. Thank you.", tiles: [["Paid", d.amount, null, true], ["Card", `ending ${d.card}`]] },
    button: ["View receipt", L(d, INVOICES)], footer: BILL_FOOT })),
  e("A5", "billing_a", "Trial ended without payment", "the trial ends with no working card", M, (d) => ({
    tone: "urgent", icon: "pause", label: "Paused", subject: "Your trial ended: add a card to continue", headline: "Your AI receptionist is paused",
    summary: { text: `Your trial ended and there is no working card, so calls now go to ${d.fallbackPhone}. Add a card and your AI receptionist answers again within a minute.` },
    button: ["Add a card", L(d, INVOICES)], footer: BILL_FOOT })),
  e("A6", "billing_a", "Setup fee charged", "the setup fee is paid", M, (d) => ({
    tone: "good", icon: "receipt", label: "Paid", subject: `Setup fee received: ${d.setupFee}`, headline: "Setup fee received",
    summary: { text: "This covers building and tuning your AI receptionist with you." },
    blocks: [{ t: "receipt", title: "Receipt", status: ["Paid", "good"], lines: [["Setup fee", d.setupFee]], total: ["Paid", d.setupFee], note: `Paid with the card ending ${d.card}. Amounts in US dollars.` }],
    button: ["View receipt", has(d, "documentUrl") ? d.documentUrl : L(d, INVOICES)], footer: BILL_FOOT })),

  e("B1", "billing_b", "Your plan renews soon", "3 days before each renewal (yearly plans also 7 days before)", M, (d) => ({
    // automatic payment not known: the label, subject, headline and tile name the next billing date, never a renewal (NN-11)
    tone: "info", icon: "cal", label: autoPayUnknown(d) ? "Billing" : "Renewal", subject: autoPayUnknown(d) ? `Your next billing date is ${d.renewDate}` : `Your plan renews on ${d.renewDate}`,
    headline: autoPayUnknown(d) ? "Your next billing date is soon" : "Your plan renews soon",
    // one of three (BILLING_EMAILS B1): auto-debit off, the invoice; a card known, the charge; none known, payment needed
    summary: { text: has(d, "autoPayOn") && d.autoPayOn === false ? `On ${d.renewDate} we will email your invoice for about ${d.amount} plus any pay as you go minutes.`
      : autoPayUnknown(d) ? `Your next billing date is ${d.renewDate}: about ${d.amount} plus any pay as you go minutes. You can see how you pay in Zella Voice, under Settings > Billing.`
      : d.hasCard ? `On ${d.renewDate} we will charge your ${cardText(d)} about ${d.amount} plus any pay as you go minutes. Nothing to do.`
      : `Add a card or update yours before ${d.renewDate} so your plan renews without a break. It will be about ${d.amount} plus any pay as you go minutes.`,
      tiles: [["Plan", d.plan], ["About", d.amount, null, true], [autoPayUnknown(d) ? "Next billing date" : "Renews", d.renewDate]] },
    button: (has(d, "autoPayOn") && d.autoPayOn === false) || autoPayUnknown(d) || d.hasCard ? ["Billing settings", L(d, BILLING)] : ["Add a card", L(d, INVOICES)], footer: BILL_FOOT })),
  e("B2", "billing_b", "Card expiring soon", "30 days before the saved card expires", M, (d) => ({
    tone: "heads", icon: "card", label: "Card", subject: "Your card expires before your next renewal", headline: "Time for a new card",
    summary: { text: `The card ending ${d.card} expires before your renewal on ${d.renewDate}. Update it so your AI receptionist keeps answering.` },
    button: ["Update card", PAYMENTS(d)], footer: BILL_FOOT })),
  e("B3", "billing_b", "No card on file", "automatic payment is on but the card was removed or can't be used", M, (d) => ({
    tone: "heads", icon: "card", label: "Card", subject: "Add a card before your next renewal", headline: "There's no card to charge",
    summary: { text: `Add a card before ${d.renewDate} so your plan renews without a break.` }, button: ["Add a card", L(d, INVOICES)], footer: BILL_FOOT })),
  e("B4", "billing_b", "Price change notice", "30 days before the plan's price changes", M, (d) => ({
    tone: "info", icon: "money", label: "Price", subject: "Your plan's price is changing", headline: "A change to your price",
    summary: { text: `From your renewal on ${d.priceDate}, your plan's price changes. You can change plan or cancel at any time before then.` },
    blocks: [{ t: "nowAfter", title: "Your price", items: [["Plan price", d.oldValue, d.newValue, `From ${d.priceDate}`]] }], button: ["Billing settings", L(d, BILLING)], footer: BILL_FOOT })),
  e("B5", "billing_b", "Discount ending", "7 days before a discount ends", M, (d) => ({
    tone: "info", icon: "money", label: "Discount", subject: "Your discount ends soon", headline: "Your discount ends soon",
    summary: { text: `Your discount ends after this period. From ${d.renewDate} your plan renews at ${d.amount}.` }, button: ["Billing settings", L(d, BILLING)], footer: BILL_FOOT })),

  e("C1", "billing_c", "Your invoice", "an invoice is issued", M, (d) => ({
    tone: "info", icon: "doc", label: "Invoice", subject: `Invoice ${d.invoice}: ${d.total}`, headline: `Your invoice: ${d.total}`, sub: `Issued ${d.date}`,
    // automatic payment not known: the neutral words whether or not a card is on file (checked before the no-card
    // fallback, CodeAnt design nitpick on #687)
    summary: { text: has(d, "autoPayOn") && d.autoPayOn === false ? "You can pay it in Zella Voice, under Settings > Billing."
      : autoPayUnknown(d) ? "You can see how this invoice is paid, or pay it, in Zella Voice under Settings > Billing."
      : !d.hasCard ? "You can pay it in Zella Voice, under Settings > Billing." : `Automatic payment is on, so there's nothing to do. We'll charge your ${cardText(d)}.`,
      tiles: [["Total", d.total, null, true], ["Period", d.period]] },
    blocks: [{ t: "receipt", title: "Invoice", ref: d.invoice, lines: d.lines.map(([k, v]) => [k, v]), total: ["Total", d.total], note: "Amounts in US dollars. The invoice PDF is Stripe's, our payment provider's." }],
    // the PDF link is this invoice's own, from Stripe; without one there is no PDF link (never a generic page under its name)
    button: ["View invoice", L(d, INVOICES)], ...(has(d, "pdfUrl") && /^https:\/\//.test(d.pdfUrl) ? { secondary: [["Invoice PDF", d.pdfUrl]] } : {}), footer: BILL_FOOT })),
  e("C2", "billing_c", "Receipt", "a pay as you go or pack charge succeeds without a Stripe invoice", M, (d) => ({
    tone: "good", icon: "receipt", label: "Paid", subject: `Receipt: ${d.packPrice}`, headline: "Here's your receipt", sub: d.date,
    summary: { text: "Thank you. Your payment went through." },
    blocks: [{ t: "receipt", title: "Receipt", status: ["Paid", "good"], lines: [[`${d.packMinutes} minutes pack`, d.packPrice]], total: ["Paid", d.packPrice], note: `Paid with the card ending ${d.card}. Amounts in US dollars.` }],
    button: ["View the receipt (PDF)", has(d, "documentUrl") ? d.documentUrl : L(d, INVOICES)], footer: BILL_FOOT })),
  e("C3", "billing_c", "Paid", "every successful payment", M, (d) => ({
    tone: "good", icon: "check", label: "Paid", subject: `Payment received: ${d.total}`, headline: `Payment received: ${d.total}`, sub: `Paid ${d.date}`,
    summary: { text: `Thank you. Invoice ${d.invoice} is paid in full.`, tiles: [["Paid", d.total, null, true], ...(d.hasCard ? [["Card", cardText(d)]] : [])] },
    blocks: [{ t: "receipt", title: "Receipt", ref: `Invoice ${d.invoice}`, status: ["Paid", "good"], lines: [["Invoice total", d.total]], total: ["Paid", d.total], note: "Amounts in US dollars. No card details are stored by Zella Voice." }],
    button: ["View receipt", L(d, INVOICES)], footer: BILL_FOOT })),
  e("C4", "billing_c", "Invoice canceled", "an invoice already emailed is canceled", M, (d) => ({
    tone: "info", icon: "doc", label: "Canceled", subject: `Invoice ${d.invoice} was canceled`, headline: "No need to pay this invoice",
    summary: { text: `Invoice ${d.invoice} was canceled, so you don't need to pay it.` }, button: ["Billing history", L(d, INVOICES)], footer: BILL_FOOT })),
  e("C5", "billing_c", "Invoice due tomorrow", "1 day before the due date, if unpaid and automatic payment is off", M, (d) => ({
    tone: "heads", icon: "clock", label: "Due tomorrow", subject: `Invoice ${d.invoice} is due tomorrow`, headline: "Your invoice is due tomorrow",
    summary: { text: "Pay with the button below, or in the app under Settings > Billing.", tiles: [["Amount", d.total, null, true], ["Due", d.dueDate]] },
    button: ["Pay now", PAY(d)], footer: BILL_FOOT })),
  e("C6", "billing_c", "Replacement invoice", "usage is billed again after an invoice was canceled", M, (d) => ({
    tone: "info", icon: "doc", label: "Invoice", subject: `Replacement invoice ${d.invoice}`, headline: "A corrected invoice",
    summary: { text: "This invoice replaces one we canceled. The only change is the corrected pay as you go minutes." },
    blocks: [{ t: "receipt", title: "Invoice", ref: d.invoice, lines: d.lines.map(([k, v]) => [k, v]), total: ["Total", d.total], note: "Amounts in US dollars." }],
    button: ["View invoice", L(d, INVOICES)], footer: BILL_FOOT })),
  e("C7", "billing_c", "Credit note", "an issued invoice is reduced", M, (d) => ({
    tone: "good", icon: "receipt", label: "Credit note", subject: `Credit note for invoice ${d.invoice}`, headline: "Your invoice was reduced",
    summary: { text: `Invoice ${d.invoice} was reduced by ${d.credit}.` },
    blocks: [{ t: "nowAfter", done: true, title: "Your invoice", items: [["Invoice total", `Reduced by ${d.credit}`, d.newTotal, "New total"]] }],
    button: ["Download PDF", L(d, INVOICES)], footer: BILL_FOOT })),

  // D-63, D-142: service stops at the first failed plan payment, but only while the stop is really enforced
  // (stopped: true from the database); never "keeps answering" and never a claim when it isn't known (NN-11)
  e("D1", "billing_d", "Payment failed", "the first charge fails, or the due date passes unpaid", M, (d) => ({
    tone: "urgent", icon: "card", label: "Payment failed", subject: `Payment of ${d.total} didn't go through`, headline: "Your payment didn't go through",
    summary: { text: `${d.reason}${has(d, "retryDate") && autoPay(d) ? ` We will try again on ${d.retryDate}.` : ""}${stoppedWords(d)}`,
      tiles: [["Amount due", d.total, null, true], ...(d.hasCard ? [["Card", cardText(d)]] : [])] },
    blocks: [...(has(d, "retryDate") && autoPay(d) ? [{ t: "timeline", title: "What happens next", steps: [["done", "x", "Payment didn't go through", "Today", ["Declined"]], ["now", "refresh", "We try again", d.retryDate, ["Next"]]] }] : []),
      alert(has(d, "stopped") && d.stopped === true ? "Paying now turns everything back on" : "Paying now stops all of this", "Pay with the button below or in the app at Settings > Billing. Both open the same secure Stripe page, so you can't pay twice.")],
    button: ["Pay now", PAY(d)], secondary: [["Update card", PAYMENTS(d)]], footer: BILL_FOOT })),
  e("D2", "billing_d", "Confirm your payment", "the bank asks for confirmation (3D Secure)", M, (d) => ({
    tone: "heads", icon: "shield", label: "Confirm", subject: "Your bank needs you to confirm a payment", headline: "Please confirm your payment",
    summary: { text: `Your bank asked you to confirm the payment of ${d.total}. It takes a moment on Stripe's secure page.${stoppedWords(d, "the payment is confirmed")}` }, button: ["Confirm the payment", PAY(d)], footer: BILL_FOOT })),
  e("D8", "billing_d", "Account suspended for payment", "the business is suspended because a payment is overdue", M, (d) => ({
    tone: "urgent", icon: "lock", label: "Suspended", subject: "Your Zella Voice account is suspended: payment overdue", headline: "Your account is suspended", sub: `Since ${d.date}`,
    summary: { text: `Your Zella Voice account was suspended because a payment is overdue. ${d.hasFallback ? `Calls go to ${d.fallbackPhone} until it is paid.` : "Callers hear a short message that the business can't take their call right now."}` },
    blocks: [alert("Your data is kept", "Pay the overdue invoice and your account is active again.", "shield", "info")], button: ["Pay now", PAY(d)], footer: BILL_FOOT })),
  e("D9", "billing_d", "Account active again", "a suspension for an overdue payment is lifted", M, (d) => ({
    tone: "good", icon: "bolt", label: "Active again", subject: "Your Zella Voice account is active again", headline: "Your account is active again", sub: d.date,
    summary: { text: `Your account is active again from ${d.date}. Your AI receptionist is answering calls.` }, button: ["Open Zella Voice", L(d, "/app")], footer: BILL_FOOT })),
  e("D3", "billing_d", "Retry failed", "each failed retry, with automatic payment on", M, (d) => ({
    tone: "urgent", icon: "card", label: "Payment failed", subject: `Payment attempt ${d.attempt} failed`, headline: "We still couldn't take the payment",
    summary: { text: `${d.reason}${has(d, "retryDate") && autoPay(d) ? ` We will try your card again on ${d.retryDate}.` : ""}${stoppedWords(d)}` },
    button: ["Pay now", PAY(d)], secondary: [["Update card", PAYMENTS(d)]], footer: BILL_FOOT })),
  // owner decision D-197 (5 Dec 2026): D4 and its SMS exist only with automatic payment on; off or unknown, it is never
  // rendered, so a queued D4 is held and nothing is sent. Nothing queues a D4 yet: the producer is G-42 (CodeAnt round 10
  // on #699), so this template renders but no owner receives it until G-42 is built
  e("D4", "billing_d", "Final notice", "not queued by anything yet (G-42); when built: the day before Stripe's last automatic retry on the card, only with automatic payment on (D-197)", M, (d) => {
    if (!autoPay(d)) throw new Error("MISSING_FIELD:D4:autoPayOn");
    return {
      tone: "urgent", icon: "warn", label: "Final notice", subject: "Final notice: the last try on your card is tomorrow", headline: "The last try on your card is tomorrow",
      summary: { text: `Unless ${d.total} is paid today, we try your card one last time tomorrow.${stoppedWords(d)}` },
      button: ["Pay now", PAY(d)], footer: BILL_FOOT };
  }),
  retired(e("D5", "billing_d", "Service paused", "retired 5 Dec 2026 (D-63): service stops at the first failed payment and D1 says so; never sent", M, (d) => ({
    tone: "urgent", icon: "pause", label: "Paused", subject: "Your service is paused: payment overdue", headline: "Your AI receptionist is paused",
    summary: { text: d.hasFallback ? `Calls now go to ${d.fallbackPhone}. Pay now and your AI receptionist answers again within a minute.`
      : "Callers hear a short message that the business can't take their call right now. Pay now and your AI receptionist answers again within a minute." },
    button: ["Pay now", PAY(d)], footer: BILL_FOOT }))),
  e("D6", "billing_d", "Payment recovered", "the overdue invoice is paid", M, (d) => ({
    tone: "good", icon: "check", label: "Paid", subject: "Payment received: everything is back on", headline: "Welcome back",
    summary: { text: "Thank you. Your AI receptionist is answering calls again.", tiles: [["Paid", d.total, null, true], ...(d.hasCard ? [["Card", cardText(d)]] : [])] },
    button: ["View receipt", L(d, INVOICES)], footer: BILL_FOOT })),
  e("D7", "billing_d", "Payment reversed by the bank", "a payment is reversed outside a dispute", M, (d) => ({
    tone: "heads", icon: "card", label: "Reversed", subject: "Your bank reversed a payment", headline: "A payment was reversed",
    summary: { text: `Your bank reversed ${d.refund} of a payment. Please check with your bank, or pay the amount again so your plan stays active.` }, button: ["Billing settings", L(d, BILLING)], footer: BILL_FOOT })),

  e("E1", "billing_e", "Plan upgraded", "an upgrade is applied", M, (d) => ({
    tone: "good", icon: "bolt", label: "Upgraded", subject: "Your plan is upgraded", headline: "Upgraded and ready",
    summary: { text: `You're on ${d.plan} now.`, tiles: [["Charged today", d.proratedToday, "For the rest of this period", true], ["Next renewal", d.amount, d.renewDate]] },
    button: ["Billing settings", L(d, BILLING)], footer: BILL_FOOT })),
  e("E2", "billing_e", "Downgrade scheduled", "a downgrade is chosen", M, (d) => ({
    tone: "info", icon: "cal", label: "Plan change", subject: `Your plan changes on ${d.renewDate}`, headline: "Your plan change is booked",
    summary: { text: `Your current plan continues until ${d.renewDate}. After that you move to the ${d.newPlan} plan with ${d.newPlanMinutes} included minutes.` },
    blocks: [{ t: "nowAfter", title: "Your plan", items: [["Plan", d.plan, d.newPlan, `From ${d.renewDate}`]] }], button: ["Billing settings", L(d, BILLING)], footer: BILL_FOOT })),
  e("E3", "billing_e", "Cancellation confirmed", "the owner cancels", M, (d) => ({
    tone: "info", icon: "cal", label: "Canceled", subject: "Your cancellation is confirmed", headline: "We're sorry to see you go",
    summary: { text: `Your AI receptionist keeps answering until ${d.renewDate}. A final invoice for any pay as you go minutes follows. Changed your mind? You can continue with one click.` },
    button: ["Keep my plan", L(d, BILLING)], footer: BILL_FOOT })),
  e("E4", "billing_e", "Cancellation withdrawn", "the owner continues before the end", M, (d) => ({
    tone: "good", icon: "check", label: "Staying", subject: "Glad you're staying", headline: "Your plan continues",
    summary: { text: "Your cancellation is withdrawn.", tiles: [["Next renewal", d.amount, d.renewDate, true]] }, footer: BILL_FOOT })),
  e("E5", "billing_e", "Subscription ended", "the period ends after a cancellation", M, (d) => ({
    tone: "info", icon: "x", label: "Ended", subject: "Your Zella Voice plan has ended", headline: "Your plan has ended",
    summary: { text: `Your AI receptionist no longer answers calls. Your data is kept for ${d.dataDays} days in case you come back, and the final invoice follows.` },
    button: ["Reactivate", L(d, BILLING)], footer: BILL_FOOT })),
  e("E6", "billing_e", "Billing period changed", "the plan switches between monthly and yearly", M, (d) => ({
    tone: "info", icon: "cal", label: "Billing period", subject: `You're now billed ${d.newInterval.toLowerCase()}`, headline: "Your billing period changed",
    summary: { text: `From now on you're billed ${d.newInterval.toLowerCase()}.`, tiles: [["Amount", d.intervalAmount, null, true], ["Next renewal", d.nextRenewal]] },
    blocks: [rows("Details", [["cal", "New period", d.newInterval], ["money", "Credit for unused time", d.unusedCredit]])], footer: BILL_FOOT })),
  e("E7", "billing_e", "Plan reactivated", "an ended business subscribes again", M, (d) => ({
    tone: "good", icon: "spark", label: "Welcome back", subject: "Welcome back to Zella Voice", headline: "Welcome back",
    summary: { text: `You're on ${d.plan} again.`, tiles: [["Amount", d.amount, null, true], ["Next renewal", d.renewDate]] }, button: ["Open Zella Voice", L(d, "/app")], footer: BILL_FOOT })),
  e("E8", "billing_e", "Data deletion warning", "7 days before an ended business's data is deleted", M, (d) => ({
    tone: "urgent", icon: "trash", label: "Deletion", subject: `Your data will be deleted on ${d.deletionDate}`, headline: "Your data will be deleted soon",
    summary: { text: `On ${d.deletionDate} we permanently delete ${d.business}'s calls, customers and settings. Export them or reactivate before then.`, tiles: [["Deleted on", d.deletionDate, null, true]] },
    button: ["Export or reactivate", L(d, "/app/settings/security/data")], footer: BILL_FOOT })),
  e("E9", "billing_e", "Account paused or restored", "an admin pauses or restores the account for billing reasons", M, (d) => ({
    tone: d.accountPaused ? "heads" : "good", icon: d.accountPaused ? "pause" : "bolt", label: d.accountPaused ? "Paused" : "Restored",
    subject: d.accountPaused ? "Your account was paused" : "Your account is restored", headline: d.accountPaused ? "Your account is paused" : "Welcome back",
    summary: { text: d.accountPaused ? `Your account was paused because an invoice is unpaid. Calls go to ${d.fallbackPhone} until it is settled.` : "Your account is active again and your AI receptionist is answering calls." },
    button: d.accountPaused ? ["Pay now", PAY(d)] : ["Open Zella Voice", L(d, "/app")], footer: BILL_FOOT })),

  // paid extra locations and numbers (sql/zella_location_number_billing.sql, owner decision AA24)
  e("E10", "billing_e", "Please confirm a charge", "a paid extra location or number is approved and waits for the owner's confirmation", M, (d) => ({
    tone: "brand", icon: "card", label: "Please confirm", subject: `Please confirm a charge of ${d.amountToday}`, preheader: `${d.amountToday} now, then ${d.monthly} a month. Nothing is charged until you confirm.`,
    headline: `Confirm ${d.amountToday} for ${d.what}`,
    summary: { text: `${d.what} was approved for ${d.business}. Confirm the charge in Zella Voice to add it. Nothing is charged until you confirm.`,
      tiles: [["Due today", d.amountToday, null, true], ["Then", d.monthly, "a month"]] },
    blocks: [{ t: "receipt", title: "What you're confirming", ref: "Not charged yet", status: ["Waiting for you"], lines: [[d.what, d.amountToday, "For the rest of this billing period"]], total: ["Due today", d.amountToday],
      note: `Then ${d.monthly} a month on each bill. Amounts in US dollars.` },
      rows("Before you confirm", [["user", "Who can confirm", "Only an owner"], ["clock", "Confirm by", d.confirmBy], ["card", "If the card is declined", "Nothing changes and we tell you why"]])],
    button: ["Review and confirm", L(d, BILLING)], footer: BILL_FOOT })),
  e("E11", "billing_e", "Added to your plan", "the paid invoice adds an extra location or number", M, (d) => ({
    tone: "good", icon: "receipt", label: "Added", subject: `${d.what} is added to your plan`, headline: "Added to your plan", sub: d.date,
    summary: { text: `${d.what} is now on your plan. It is on every monthly bill from now on.`, tiles: [["Price", d.monthly, "a month", true], ["New monthly total", d.newTotal]] },
    blocks: [rows("Details", [["receipt", "Added", d.what], ["money", "New monthly total", `${d.newTotal} before any pay as you go minutes`]])],
    button: has(d, "documentUrl") ? ["Download the confirmation (PDF)", d.documentUrl] : ["Billing settings", L(d, BILLING)],
    secondary: has(d, "documentUrl") ? [["Billing settings", L(d, BILLING)]] : [], footer: BILL_FOOT })),
  e("E12", "billing_e", "Ends at the end of this period", "a paid extra location is closed or an extra number is released", M, (d) => ({
    tone: "heads", icon: "cal", label: "Ending", subject: `${d.what} ends on ${d.endDate}`, headline: `${d.what} ends on ${d.endDate}`,
    summary: { text: `${d.what} stays on your plan until ${d.endDate}, the end of this billing period. It is not on your bills after that.`, tiles: [["Last billed day", d.endDate, null, true]] },
    blocks: [rows("Good to know", [["money", "Refund", "Nothing is refunded for the days left in this period. That's how every extra location and number ends."]])],
    button: ["Review billing", L(d, BILLING)], footer: BILL_FOOT })),
  e("E13", "billing_e", "Nothing was added", "a paid extra location or number waited 7 days without payment", M, (d) => ({
    tone: "info", icon: "info", label: "Not added", subject: "Nothing was added to your plan", headline: "Nothing was added",
    summary: { text: `${d.what} was approved for ${d.business}, but its payment was not completed by ${d.date}. Nothing was added and nothing is owed for it.` },
    blocks: [alert("You can ask again", "Any unpaid invoice for it is canceled. You can ask for it again at any time.")], button: ["Billing settings", L(d, BILLING)], footer: BILL_FOOT })),
  e("E14", "billing_e", "Plan changed by Zella Voice", "Zella Voice saves a new version of a paying business's plan", M, (d) => ({
    tone: "info", icon: "doc", label: "Plan change", subject: "Zella Voice changed your plan", headline: "Your plan changed", sub: `From ${d.priceDate}`,
    summary: { text: `Zella Voice saved a new version of your plan. It applies from ${d.priceDate}.` },
    blocks: [{ t: "nowAfter", done: true, title: "What changed", items: [["Price", d.oldValue, d.newValue], ["Allowance", d.allowanceBefore, d.allowanceAfter]] }],
    button: ["Billing settings", L(d, BILLING)], footer: BILL_FOOT })),
  e("E15", "billing_e", "Discount on your plan", "Zella Voice puts a discount on the plan fee", M, (d) => ({
    tone: "good", icon: "money", label: "Discount", subject: `A ${d.percent} discount is on your plan`, headline: `A ${d.percent} discount is on your plan`, sub: `From ${d.date}`,
    summary: { text: `From ${d.date}, your plan fee is ${d.percent} lower. The discount is on the plan fee only, not on add ons or usage.`, tiles: [["Discount", d.percent, "Plan fee only", true]] },
    button: ["Billing settings", L(d, BILLING)], footer: BILL_FOOT })),
  e("F1", "billing_f", "80% of minutes used", "minutes reach 80% of the plan", O, (d) => ({
    tone: "heads", icon: "clock", label: "Minutes", subject: "You've used 80% of this month's minutes", headline: "You've used 80% of your minutes",
    summary: { text: `Calls are still answered as usual, with ${d.daysLeft} days to go.`, tiles: [["Used", num(d.minutesUsed), `of ${num(d.minutesIncluded)}`, true], ["Days left", num(d.daysLeft)]] },
    blocks: [{ t: "meter", label: "Minutes used this month", pct: Math.min(100, Math.round((100 * d.minutesUsed) / Math.max(1, d.minutesIncluded))), marks: [`${num(d.minutesUsed)} used`, `${num(d.minutesIncluded)} in your plan`] },
      rows("Your options", [["money", "A minutes pack", "Added at once"], ["refresh", "Auto reload", "A pack when you need one"], ["bolt", "An upgrade", "More minutes every month"]])],
    button: ["Add minutes", L(d, BILLING)], footer: { why: "you're on the billing list for this account.", stop: "You can turn this email off in Settings > Notifications. The email at 100% is always sent." } })),
  e("F2", "billing_f", "Minutes used up", "minutes reach 100% of the plan", M, (d) => ({
    // what happens next follows the owner's own choice at 100% (pay as you go, stop, or auto reload)
    tone: "urgent", icon: "clock", label: "Minutes", subject: "This month's minutes are used up", headline: "This month's minutes are used up",
    summary: { text: d.overageMode === "pay_as_you_go" ? `As you chose, calls are still answered and new minutes are charged at ${d.rate} a minute, up to your monthly limit of ${d.limit}.`
      : d.overageMode === "auto_top_up" ? "As you chose, auto reload adds a minutes pack when you need one, and you get a receipt each time."
      : `You chose to stop at your plan's minutes, so nothing extra is charged. ${({ take_message: "Your AI receptionist still answers new calls and takes a message for you.",
          forward_to_business: "New calls go to your business number.", voicemail_only: "New callers can leave a voicemail." })[d.fallbackChoice] ?? "New calls follow the choice in your billing settings."}` },
    blocks: [{ t: "meter", label: "Minutes used this month", pct: 100 }, rows("What happens now", [["phone", "A call in progress", "Never cut off"]])],
    button: ["Add minutes", L(d, BILLING)], footer: BILL_FOOT })),
  e("F3", "billing_f", "Pack purchased", "a pack is paid", M, (d) => ({
    // the pack's own unit (minutes, texts or emails); a pack Zella Voice added costs nothing and names no card
    tone: "good", icon: "receipt", label: "Pack", subject: `${d.packQuantity} ${d.packUnit} added`, headline: `${d.packQuantity} ${d.packUnit} added`, sub: d.date,
    summary: { text: d.addedBy === "Zella Voice" ? "Zella Voice added these to your account. There is nothing to pay." : "Thank you. Your pack is ready to use." },
    blocks: d.addedBy === "Zella Voice" ? [] : [{ t: "receipt", title: "Receipt", status: ["Paid", "good"], lines: [[`${d.packQuantity} ${d.packUnit} pack`, d.packPrice]], total: ["Paid", d.packPrice],
      note: `${d.hasCard ? `Paid with the ${cardText(d)}. ` : ""}Amounts in US dollars.` }],
    button: has(d, "documentUrl") ? ["View the receipt (PDF)", d.documentUrl] : ["Billing settings", L(d, BILLING)], footer: BILL_FOOT })),
  e("F4", "billing_f", "Auto reload charged", "auto reload succeeds", M, (d) => ({
    tone: "good", icon: "refresh", label: "Auto reload", subject: `Topped up: ${d.packMinutes} minutes added`, headline: "Topped up automatically",
    summary: { text: `Every caller got an answer. ${d.packPrice} charged; ${d.limitLeft} left of your ${d.limit} monthly limit.` },
    button: ["View receipt", has(d, "documentUrl") ? d.documentUrl : L(d, INVOICES)], footer: BILL_FOOT })),
  e("F5", "billing_f", "Auto reload failed", "the auto reload charge fails", M, (d) => ({
    tone: "urgent", icon: "card", label: "Auto reload", subject: "Auto reload didn't go through", headline: "We couldn't top up your minutes",
    summary: { text: `${d.reason} Once your minutes run out, new calls go to ${d.fallbackPhone}.` }, button: ["Update card", PAYMENTS(d)], footer: BILL_FOOT })),
  e("F6", "billing_f", "Spending limit reached", "the monthly limit stops new pay as you go minutes", M, (d) => ({
    tone: "heads", icon: "shield", label: "Spending limit", subject: "Your monthly spending limit is reached", headline: "Your spending limit is reached",
    summary: { text: `You've reached your ${d.limit} monthly limit, so new calls go to ${d.fallbackPhone} until your plan renews. You can raise the limit at any time.` },
    button: ["Raise the limit", L(d, BILLING)], footer: BILL_FOOT })),
  e("F7", "billing_f", "Pay as you go statement", "at each period's close, if pay as you go minutes were used", O, (d) => ({
    tone: "info", icon: "chart", label: "Pay as you go", subject: "Your pay as you go minutes this month", headline: "Pay as you go, this month",
    summary: { text: `They're on invoice ${d.invoice}.`, tiles: [["Minutes", String(d.paygMinutes)], ["Rate", d.rate], ["Amount", d.paygAmount, null, true]] }, footer: BILL_FOOT_OPT })),
  e("F8", "billing_f", "Pack expiring", "7 days before unused pack minutes expire", O, (d) => ({
    tone: "info", icon: "clock", label: "Pack", subject: "Pack minutes expire soon", headline: "Use them before they go",
    summary: { text: "Some pack minutes are about to expire.", tiles: [["Minutes left", String(d.packLeft), null, true], ["Expire", d.renewDate]] }, footer: BILL_FOOT_OPT })),
  e("F9", "billing_f", "Allowance renewed", "at each renewal", O, (d) => ({
    tone: "good", icon: "refresh", label: "Renewed", subject: "Fresh minutes, texts and emails", headline: "Your allowance is renewed",
    summary: { text: "A new month starts with a full allowance.", tiles: [["Minutes", num(d.minutesIncluded), `plus ${num(d.rolledOver)} rolled over`, true], ["Texts", d.texts], ["Emails", d.emails]] }, footer: BILL_FOOT_OPT })),

  e("G1", "billing_g", "Refund requested", "the owner asks for a refund", M, (d) => ({
    tone: "info", icon: "money", label: "Refund", subject: "We received your refund request", headline: "Refund request received",
    summary: { text: `You asked for a refund of ${d.refund}. We will reply within 2 business days.` }, footer: BILL_FOOT })),
  e("G2", "billing_g", "Refund issued", "the refund succeeds", M, (d) => ({
    tone: "good", icon: "money", label: "Refund", subject: `Refund of ${d.refund} issued`, headline: "Your refund is on its way",
    summary: { text: `${d.refund} was refunded to the card ending ${d.card}. It usually appears in 5 to 10 business days.` }, footer: BILL_FOOT })),
  e("G3", "billing_g", "Refund declined", "an admin declines the refund", M, () => ({
    tone: "info", icon: "info", label: "Refund", subject: "About your refund request", headline: "About your refund request",
    summary: { text: "We weren't able to approve this refund because the minutes were used for answered calls. Reply to this email if you'd like to talk it through." }, footer: BILL_FOOT })),
  e("G4", "billing_g", "Credit applied", "a correction credit is used on an invoice", O, (d) => ({
    tone: "good", icon: "receipt", label: "Credit", subject: `${d.credit} credit applied`, headline: "We corrected some calls",
    summary: { text: `We found ${d.correctedCalls} calls that were counted too long, and took ${d.credit} off invoice ${d.invoice}.` }, footer: BILL_FOOT_OPT })),
  e("G5", "billing_g", "Dispute opened", "the bank opens a chargeback", M, (d) => ({
    tone: "heads", icon: "card", label: "Dispute", subject: "Your bank opened a dispute", headline: "A payment is being disputed",
    summary: { text: `Your bank opened a dispute for ${d.total}. Your service continues while it is reviewed. If this was a mistake, tell your bank and reply to us.` }, footer: BILL_FOOT })),
  e("G6", "billing_g", "Dispute closed", "the dispute is won or lost", M, (d) => ({
    tone: "info", icon: "card", label: "Dispute", subject: "Your payment dispute is closed", headline: "The dispute is closed",
    summary: { text: d.disputeWon ? "The bank closed the dispute in our favor, so the original payment stands. Nothing else changes on your account."
      : `The bank closed the dispute in your favor and returned ${d.total} to you. The invoice is unpaid again; please pay it so your plan stays active.` },
    button: d.disputeWon ? null : ["Pay now", PAY(d)], footer: BILL_FOOT })),
  e("G7", "billing_g", "Usage waived", "an admin waives usage after a canceled invoice", M, (d) => ({
    tone: "good", icon: "check", label: "Waived", subject: "Nothing to pay for these minutes", headline: "We've waived these minutes",
    summary: { text: `We've waived ${d.paygMinutes} pay as you go minutes (${d.paygAmount}). There is nothing to pay.` }, footer: BILL_FOOT })),
  e("G8", "billing_g", "Refund partly issued", "only part of a refund is approved", M, (d) => ({
    tone: "info", icon: "money", label: "Refund", subject: `Refund of ${d.refund} issued`, headline: "Part of your refund is approved",
    summary: { text: `We refunded ${d.refund} to the card ending ${d.card}. The rest covered calls that were answered.` }, footer: BILL_FOOT })),

  e("H1", "billing_h", "Automatic payment changed", "automatic payment is switched on or off", M, (d) => ({
    tone: "info", icon: "card", label: "Billing settings", subject: d.autoPayOn ? "Automatic payment was switched on" : "Automatic payment was switched off",
    headline: d.autoPayOn ? "Automatic payment is on" : "Automatic payment is off", sub: d.time,
    summary: { text: d.autoPayOn ? `From your next renewal, we will charge the card ending ${d.card} automatically.` : `From your next renewal, we will email the invoice and you pay it by ${d.dueDate}.` },
    blocks: [rows("Who and when", [["user", "Changed by", d.changedBy], ["clock", "When", d.time]])], footer: BILL_FOOT })),
  e("H2", "billing_h", "Card updated", "the saved card is added, replaced or removed", M, (d) => ({
    tone: "info", icon: "card", label: "Card", subject: "Your card was updated", headline: "Card updated", sub: d.time,
    summary: { text: `Payments now use the card ending ${d.card}.` }, blocks: [rows("Who and when", [["user", "Changed by", d.changedBy], ["clock", "When", d.time]])], footer: BILL_FOOT })),
  e("H3", "billing_h", "Billing email changed", "the billing email or copy list changes (sent to the old and new address)", M, (d) => ({
    tone: "info", icon: "mail", label: "Billing email", subject: "Your billing email was changed", headline: "Billing email changed", sub: d.time,
    summary: { text: "Invoices and receipts now go to the new address. If you didn't expect this, contact us right away." },
    blocks: [rows("Who and when", [["user", "Changed by", d.changedBy], ["clock", "When", d.time]])], footer: BILL_FOOT })),
  e("H4", "billing_h", "Spending limit or auto reload changed", "the limit or auto reload settings change", M, (d) => ({
    tone: "info", icon: "shield", label: "Spending limit", subject: "Your spending limit was changed", headline: "Spending limit changed",
    summary: { text: `${d.changedBy} changed your monthly spending limit.` }, blocks: [{ t: "nowAfter", done: true, title: "What changed", items: [["Monthly spending limit", d.oldValue, d.newValue]] }], footer: BILL_FOOT })),
  e("H5", "billing_h", "Billing details changed", "the name, address or tax ID on invoices changes", M, (d) => ({
    tone: "info", icon: "doc", label: "Billing details", subject: "Your billing details were changed", headline: "Billing details changed", sub: d.time,
    summary: { text: "Your next invoice will use the new details." }, blocks: [rows("Who and when", [["user", "Changed by", d.changedBy], ["clock", "When", d.time]])], footer: BILL_FOOT })),
  e("H6", "billing_h", "Billing access changed", "someone gains or loses billing access", M, (d) => ({
    tone: "info", icon: "people", label: "Billing access", subject: "Billing access was changed", headline: "Billing access changed",
    summary: { text: d.billingAccessGranted ? `${d.person} can now see and manage billing for ${d.business}.` : `${d.person} can no longer see or manage billing for ${d.business}.` },
    blocks: [rows("Who", [["user", "Changed by", d.changedBy]])], footer: BILL_FOOT })),

  e("I1", "billing_i", "Yearly billing summary", "each January", O, (d) => ({
    tone: "info", icon: "doc", label: "Statement", subject: `Your ${d.year} billing summary`, headline: "Your year in invoices",
    summary: { text: "Every invoice and refund from last year in one place, ready for your accountant." }, button: ["See the summary", L(d, INVOICES)], footer: BILL_FOOT_OPT })),
  e("I2", "billing_i", "Monthly statement", "the first of each month", O, (d) => ({
    tone: "info", icon: "doc", label: "Statement", subject: `Your ${d.month} statement`, headline: `Your statement for ${d.month}`,
    summary: { text: "Your month in billing.", tiles: [["Invoiced", d.invoiced], ["Paid", d.paid], ["Credits", d.credits], ["Balance", d.balance, null, true]] }, footer: BILL_FOOT_OPT })),
];

export const emailByCode = (code) => EMAILS.find((x) => x.code === code);
// D-92/D-84: the export email (V6) is stored in the outbox with this dead address where its link goes. Only the sender
// (platform-emails) replaces it, as it sends, with the one-time link; no stored email holds a working link.
export const EXPORT_LINK_PLACEHOLDER = "https://export-link.zella-voice.invalid/";

// ---------------------------------------------------------------------------------------------------------------
// The one shared layout
// ---------------------------------------------------------------------------------------------------------------
const esc = (v) => String(v ?? "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
const ZV_RE = /Zella Voice/g;
// text people read, escaped, with "Zella Voice" joined by a non breaking space so it never splits across lines (BRD-1)
const tx = (v) => esc(v).replace(ZV_RE, "Zella&nbsp;Voice");
const nbText = (v) => String(v ?? "").replace(ZV_RE, "Zella Voice");
const safeUrl = (u) => (/^(https:\/\/|mailto:)/.test(String(u)) ? String(u) : "#");
const ROLE_WORDS = { owner: "the owner", admin: "an admin", manager: "a manager", staff: "a staff member", viewer: "a viewer", invited: "invited", on_call: "the person on call" };
const TILE = 36;
const A = { role: "presentation", cellpadding: "0", cellspacing: "0" };
const at = (o) => Object.entries(o).filter(([, v]) => v !== undefined && v !== null && v !== false).map(([k, v]) => ` ${k}="${esc(v)}"`).join("");
const table = (attrs, inner) => `<table${at({ ...A, ...attrs })}>${inner}</table>`;
const textSpan = (cls, style, v) => `<span class="${cls}" style="${css({ display: "block", ...style })}">${tx(v)}</span>`;

function chipHtml(word, tone, onBand) {
  if (!word) return "";
  const t = tone && TONES[tone];
  const cls = t ? (onBand ? `ecard t${tone}fg` : `t${tone}bg t${tone}fg`) : "echipn";
  const style = css({ display: "inline-block", padding: "2px 9px", borderRadius: "999px", background: t ? (onBand ? "#FFFFFF" : t.bg) : C.subtle, color: t ? t.fg : C.text2,
    fontSize: "12px", fontWeight: 700, lineHeight: "18px", whiteSpace: "nowrap" });
  return `<span class="${cls}" style="${style}">${tx(word)}</span>`;
}
const chipOf = (c, tone) => (c ? (Array.isArray(c) ? chipHtml(c[0], c.length > 1 ? c[1] : tone) : chipHtml(String(c), tone)) : "");
const chipTextOf = (c) => (c ? ` (${Array.isArray(c) ? c[0] : c})` : "");
function iconImg(name, tone, size, ctx) {
  if (!ctx.assets || !ICONS.includes(name)) return "&nbsp;";
  return `<img src="${esc(`${ctx.assets}/brand/email/${name}-${tone && TONES[tone] ? tone : "neutral"}.png`)}" width="${size}" height="${size}" alt="" style="${css({ display: "block", width: `${size}px`, height: `${size}px`, border: 0 })}">`;
}
function tile(name, tone, ctx, s = TILE) {
  const t = tone && TONES[tone];
  return table({}, `<tr><td class="${t ? `t${tone}bg` : "esub"}"${at({ width: s, height: s, align: "center", valign: "middle" })} style="${css({ width: `${s}px`, height: `${s}px`, borderRadius: "10px", background: t ? t.bg : C.subtle })}">${iconImg(name, tone, Math.round(s / 2), ctx)}</td></tr>`);
}
const secTitle = (t) => (t ? `<p class="et" style="${css({ margin: "0 0 10px", fontSize: "15px", fontWeight: 700, color: C.text })}">${tx(t)}</p>` : "");
const lineTop = (i) => (i ? { borderTop: `1px solid ${C.border}` } : {});
const FULL = { width: "100%" };

const BLOCKS = {
  rows(b, tone, ctx) {
    return secTitle(b.title) + table({ ...FULL, style: css({ borderCollapse: "collapse" }) }, b.rows.map(([icn, k, v, c], i) => `<tr>`
      + `<td width="48" valign="top" style="${css({ padding: `${i ? 10 : 0}px 12px 0 0`, width: `${TILE}px` })}">${tile(icn, tone, ctx)}</td>`
      + `<td valign="top" class="${i ? "eline" : ""}" style="${css({ padding: `${i ? 10 : 0}px 0 ${i < b.rows.length - 1 ? 10 : 0}px`, ...lineTop(i) })}">`
      + textSpan("ef", { fontSize: "13px", lineHeight: "18px", color: C.faint }, k) + textSpan("et", { fontSize: "15px", lineHeight: "21px", fontWeight: 600, color: C.text }, v) + `</td>`
      + `<td valign="top" align="right" class="${i ? "eline" : ""}" style="${css({ padding: `${i ? 12 : 2}px 0 0 8px`, ...lineTop(i) })}">${chipOf(c, tone)}</td></tr>`).join(""));
  },
  // a change already made (done) reads Before and Now; a change still to come reads Now and After
  nowAfter(b, tone) {
    const t = TONES[tone]; const [first, second] = b.done ? ["Before", "Now"] : ["Now", "After"];
    const box = (extra) => css({ width: "46%", borderRadius: "12px", padding: "10px 12px", ...extra });
    return secTitle(b.title) + b.items.map(([k, now, after, sub]) => table({ ...FULL, style: css({ margin: "0 0 8px" }) }, `<tr>`
      + `<td class="ecol eline" width="46%" valign="top" style="${box({ border: `1px solid ${C.border}` })}">${chipHtml(first)}`
      + textSpan("ef", { marginTop: "6px", fontSize: "13px", color: C.faint }, k) + textSpan("et", { fontSize: "16px", fontWeight: 700, color: C.text }, now) + `</td>`
      + `<td class="ecol ehidesm ef" width="8%" align="center" valign="middle" style="${css({ width: "8%", fontSize: "18px", color: C.faint })}">&rarr;</td>`
      + `<td class="ecol t${tone}bg t${tone}bd" width="46%" valign="top" style="${box({ border: `1px solid ${t.bd}`, background: t.bg })}">${chipHtml(second, tone)}`
      + textSpan("ef", { marginTop: "6px", fontSize: "13px", color: C.faint }, k) + textSpan("et", { fontSize: "16px", fontWeight: 700, color: C.text }, after)
      + (sub ? textSpan("ef", { fontSize: "12px", color: C.faint }, sub) : "") + `</td></tr>`)).join("");
  },
  receipt(b, tone, ctx) {
    const head = table(FULL, `<tr><td valign="middle">${table({}, `<tr><td style="${css({ paddingRight: "10px" })}">${tile("receipt", tone, ctx, 32)}</td><td>`
      + `<span class="et" style="${css({ fontSize: "15px", fontWeight: 700, color: C.text })}">${tx(b.title)}</span>${b.ref ? textSpan("ef", { fontSize: "12px", color: C.faint }, b.ref) : ""}</td></tr>`)}</td>`
      + `<td align="right" valign="middle">${chipOf(b.status, tone)}</td></tr>`);
    const lines = b.lines.map(([k, v, s]) => `<tr><td class="et2" valign="top" style="${css({ padding: "7px 12px 7px 0", fontSize: "14px", lineHeight: "20px", color: C.text2 })}">${tx(k)}${s ? textSpan("ef", { fontSize: "12px", color: C.faint }, s) : ""}</td>`
      + `<td class="et" align="right" valign="top" style="${css({ padding: "7px 0", fontSize: "14px", color: C.text, whiteSpace: "nowrap" })}">${tx(v)}</td></tr>`).join("")
      + `<tr><td colspan="2" class="eline" style="${css({ borderTop: "1px dashed #D9CFC3", fontSize: 0, lineHeight: 0, height: "6px" })}">&nbsp;</td></tr>`
      + `<tr><td class="et" style="${css({ padding: "6px 12px 0 0", fontSize: "16px", fontWeight: 700, color: C.text })}">${tx(b.total[0])}</td>`
      + `<td class="et" align="right" style="${css({ padding: "6px 0 0", fontSize: "20px", fontWeight: 700, color: C.text, whiteSpace: "nowrap" })}">${tx(b.total[1])}</td></tr>`;
    return table({ ...FULL, class: "esub", style: css({ background: C.subtle, borderRadius: "14px" }) }, `<tr><td style="${css({ padding: "16px 18px" })}">${head}`
      + table({ ...FULL, style: css({ marginTop: "12px" }) }, lines)
      + (b.note ? `<p class="ef" style="${css({ margin: "10px 0 0", fontSize: "12px", lineHeight: "18px", color: C.faint })}">${tx(b.note)}</p>` : "") + `</td></tr>`);
  },
  timeline(b, tone, ctx) {
    const t = TONES[tone], n = b.steps.length;
    return secTitle(b.title) + table(FULL, b.steps.map(([st, icn, title, when, c], i) => {
      const done = st === "done", now = st === "now";
      const dot = done ? `<td class="t${tone}fill efillw" width="28" height="28" align="center" valign="middle" style="${css({ width: "28px", height: "28px", borderRadius: "14px", background: t.fg, color: "#FFFFFF", fontSize: "14px", fontWeight: 700 })}">&#10003;</td>`
        : now ? `<td class="t${tone}bg t${tone}bd" width="24" height="24" align="center" valign="middle" style="${css({ width: "24px", height: "24px", borderRadius: "14px", background: t.bg, border: `2px solid ${t.fg}` })}">${iconImg(icn, tone, 13, ctx)}</td>`
        : `<td class="ecard eline" width="24" height="24" align="center" valign="middle" style="${css({ width: "24px", height: "24px", borderRadius: "14px", background: C.card, border: "2px solid #D9CFC3" })}">${iconImg(icn, null, 13, ctx)}</td>`;
      const rail = i < n - 1 ? table({}, `<tr><td width="14"></td><td class="eline" style="${css({ borderLeft: `2px ${done ? "solid" : "dashed"} #D9CFC3`, height: "22px", fontSize: 0, lineHeight: 0 })}">&nbsp;</td></tr>`) : "";
      return `<tr><td width="40" valign="top" style="${css({ width: "40px" })}">${table({}, `<tr>${dot}</tr>`)}${rail}</td>`
        + `<td valign="top" style="${css({ padding: `3px 0 ${i < n - 1 ? 10 : 0}px` })}">${textSpan("et", { fontSize: "15px", lineHeight: "20px", fontWeight: now ? 700 : 600, color: C.text }, title)}${textSpan("ef", { fontSize: "13px", lineHeight: "18px", color: C.faint }, when)}</td>`
        + `<td valign="top" align="right" style="${css({ padding: "3px 0 0 8px" })}">${chipOf(c, tone)}</td></tr>`;
    }).join(""));
  },
  stats(b, tone) {
    const t = TONES[tone], n = b.tiles.length, w = ((100 - 1.5 * (n - 1)) / n).toFixed(2);
    return secTitle(b.title) + table(FULL, `<tr><td style="${css({ fontSize: 0 })}">${b.tiles.map(([k, v, s, hi], i) =>
      `<!--[if mso]><table role="presentation" width="${Math.floor(552 / n)}" align="left"><tr><td><![endif]-->`
      + `<div class="ecol ${hi ? `t${tone}bg` : "esub"}" style="${css({ display: "inline-block", verticalAlign: "top", width: `${w}%`, margin: `0 ${i < n - 1 ? "1.5%" : "0"} 0 0`, background: hi ? t.bg : C.subtle, borderRadius: "12px", fontSize: "14px" })}"><div style="${css({ padding: "10px 12px" })}">`
      + textSpan("ef", { fontSize: "12px", lineHeight: "16px", color: C.faint }, k)
      + textSpan(hi ? `t${tone}fg` : "et", { fontSize: `${String(v).length > 10 ? 17 : 22}px`, lineHeight: "28px", fontWeight: 700, color: hi ? t.fg : C.text }, v)
      + (s ? textSpan("ef", { fontSize: "12px", lineHeight: "16px", color: C.faint }, s) : "")
      + `</div></div><!--[if mso]></td></tr></table><![endif]-->`).join("")}</td></tr>`);
  },
  meter(b, tone) {
    const t = TONES[tone], pct = Math.max(0, Math.min(100, Math.round(Number(b.pct) || 0)));
    const bar = table({ ...FULL, class: "esub", style: css({ background: C.subtle, borderRadius: "6px" }) },
      `<tr><td class="t${tone}fill" width="${pct}%" style="${css({ width: `${pct}%`, height: "10px", lineHeight: "10px", fontSize: 0, background: t.fg, borderRadius: "6px" })}">&nbsp;</td>${pct < 100 ? `<td style="${css({ fontSize: 0, lineHeight: "10px" })}">&nbsp;</td>` : ""}</tr>`);
    return secTitle(b.title) + table(FULL, `<tr><td class="et2" style="${css({ fontSize: "14px", color: C.text2, paddingBottom: "6px" })}">${tx(b.label)}</td><td class="et" align="right" style="${css({ fontSize: "14px", fontWeight: 700, color: C.text, paddingBottom: "6px" })}">${pct}%</td></tr>`
      + `<tr><td colspan="2">${bar}</td></tr>`
      + (b.marks ? `<tr><td class="ef" style="${css({ fontSize: "12px", color: C.faint, paddingTop: "4px" })}">${tx(b.marks[0])}</td><td class="ef" align="right" style="${css({ fontSize: "12px", color: C.faint, paddingTop: "4px" })}">${tx(b.marks[1])}</td></tr>` : ""));
  },
  alert(b, tone, ctx) {
    const t = TONES[tone];
    return table({ ...FULL, class: `t${tone}bg t${tone}bd`, style: css({ background: t.bg, border: `1px solid ${t.bd}`, borderRadius: "12px" }) }, `<tr>`
      + `<td width="44" valign="top" style="${css({ padding: "12px 0 12px 14px", width: "30px" })}">${iconImg(b.icon || "info", tone, 20, ctx)}</td>`
      + `<td valign="top" style="${css({ padding: "12px 14px 12px 4px" })}">${textSpan("et", { fontSize: "15px", fontWeight: 700, color: C.text }, b.title)}${textSpan("et2", { fontSize: "14px", lineHeight: "20px", color: C.text2 }, b.text)}</td></tr>`);
  },
  checklist(b, tone) {
    const t = TONES[tone];
    return secTitle(b.title) + table({ ...FULL, class: "eline", style: css({ border: `1px solid ${C.border}`, borderRadius: "12px" }) }, b.items.map(([done, title, s], i) => {
      const box = done ? `<td class="t${tone}fill efillw" width="22" height="22" align="center" style="${css({ width: "22px", height: "22px", borderRadius: "7px", background: t.fg, color: "#FFFFFF", fontSize: "13px", fontWeight: 700 })}">&#10003;</td>`
        : `<td class="eline" width="18" height="18" style="${css({ width: "18px", height: "18px", borderRadius: "7px", border: "2px solid #D9CFC3" })}">&nbsp;</td>`;
      return `<tr><td width="44" valign="top" class="${i ? "eline" : ""}" style="${css({ padding: "12px 0 12px 14px", width: "28px", ...lineTop(i) })}">${table({}, `<tr>${box}</tr>`)}</td>`
        + `<td valign="top" class="${i ? "eline" : ""}" style="${css({ padding: "12px 14px 12px 6px", ...lineTop(i) })}">${textSpan("et", { fontSize: "15px", lineHeight: "20px", fontWeight: 600, color: C.text }, title)}${s ? textSpan("ef", { fontSize: "13px", color: C.faint }, s) : ""}</td>`
        + `<td valign="top" align="right" class="${i ? "eline" : ""}" style="${css({ padding: "12px 14px 0 0", ...lineTop(i) })}">${done ? chipHtml("Done", tone) : chipHtml("To do")}</td></tr>`;
    }).join(""));
  },
  p(b) { return `<p class="et2" style="${css({ margin: 0, fontSize: "15px", lineHeight: "23px", color: C.text2 })}">${tx(b.text)}</p>`; },
};

// one part in plain text, from the same facts as the HTML
function blockText(b) {
  const head = b.title ? [b.title] : [];
  switch (b.t) {
    case "rows": return [...head, ...b.rows.map(([, k, v, c]) => `* ${k}: ${v}${chipTextOf(c)}`)];
    case "nowAfter": return [...head, ...b.items.map(([k, now, after, sub]) => `* ${k}: ${b.done ? `was ${now}, now ${after}` : `now ${now}, after ${after}`}${sub ? ` (${sub})` : ""}`)];
    case "receipt": return [b.title + (b.ref ? `, ${b.ref}` : "") + chipTextOf(b.status), ...b.lines.map(([k, v, s]) => `* ${k}${s ? ` (${s})` : ""}: ${v}`), `${b.total[0]}: ${b.total[1]}`, ...(b.note ? [b.note] : [])];
    case "timeline": return [...head, ...b.steps.map(([st, , t, when, c]) => `* ${st === "done" ? "Done" : st === "now" ? "Now" : "Next"}: ${t}, ${when}${chipTextOf(c)}`)];
    case "stats": return [...head, ...b.tiles.map(([k, v, s]) => `* ${k}: ${v}${s ? ` (${s})` : ""}`)];
    case "meter": return [...head, `${b.label}: ${Math.max(0, Math.min(100, Math.round(Number(b.pct) || 0)))}%${b.marks ? ` (${b.marks[0]}, ${b.marks[1]})` : ""}`];
    case "alert": return [`${b.title}: ${b.text}`];
    case "checklist": return [...head, ...b.items.map(([done, t, s]) => `* ${done ? "Done" : "To do"}: ${t}${s ? ` (${s})` : ""}`)];
    case "p": return [b.text];
    default: throw new Error(`UNKNOWN_BLOCK:${b.t}`);
  }
}

// the business's mark: its uploaded logo (https only, from brand-assets) or an initials tile
const initials = (name) => String(name ?? "").split(/\s+/).filter((w) => /^[A-Za-z0-9]/.test(w)).slice(0, 2).map((w) => w[0].toUpperCase()).join("") || "ZV";
function bizMark(d, tone, s) {
  const logo = /^https:\/\//.test(String(d.businessLogoUrl ?? "")) ? d.businessLogoUrl : null;
  const r = `${Math.round(s / 4)}px`;
  if (logo) return `<img src="${esc(logo)}" width="${s}" height="${s}" alt="" style="${css({ display: "block", width: `${s}px`, height: `${s}px`, border: 0, borderRadius: r })}">`;
  return table({}, `<tr><td class="ecard"${at({ width: s, height: s, align: "center", valign: "middle" })} style="${css({ width: `${s}px`, height: `${s}px`, borderRadius: r, background: "#FFFFFF", fontSize: `${Math.round(s * 0.39)}px`, fontWeight: 700, color: TONES[tone].fg })}"><span class="t${tone}fg">${esc(initials(d.business))}</span></td></tr>`);
}

// the dark palette and the phone tweaks (MA4): light colors are inline, so every client starts from a readable email;
// the clients that support it switch to our dark palette through these classes
const IMP = " !important";
function darkCss() {
  const r = [
    [".ebg", { background: DARK.bg }], [".ecard", { background: DARK.card, borderColor: DARK.line }], [".esub", { background: DARK.sub }],
    [".et", { color: DARK.t }], [".et2", { color: DARK.t2 }], [".ef", { color: DARK.f }], [".eline", { borderColor: DARK.line }], [".elink", { color: DARK.link }],
    [".ebtn", { background: DARK.link }], [".ebtn a", { color: DARK.btnText }], [".echipn", { background: DARK.sub, color: DARK.t2 }],
    [".zvl", { display: "none" }], [".zvd", { display: "block" }], [".efillw", { color: DARK.bg }],
  ];
  for (const k of Object.keys(TONES)) {
    const [bg, g, fg, bd] = DARK[k];
    r.push([`.t${k}band`, { background: bg, backgroundImage: `linear-gradient(118deg,${bg} 0%,${bg} 40%,${g} 100%)` }], [`.t${k}bg`, { background: bg }],
      [`.t${k}fg`, { color: fg }], [`.t${k}bd`, { borderColor: bd }], [`.t${k}fill`, { background: fg }]);
  }
  const rule = (p, [sel, body]) => `${p}${sel}{${css(Object.fromEntries(Object.entries(body).map(([k, v]) => [k, v + IMP])))}}`;
  const phone = [[".epad", { paddingLeft: "18px", paddingRight: "18px" }], [".ecol", { display: "block", width: "100%", maxWidth: "none", margin: "0 0 8px" }],
    [".ebtnw", { width: "100%" }], [".ebtn a", { display: "block", textAlign: "center" }], [".eh1", { fontSize: "22px", lineHeight: "28px" }], [".ehidesm", { display: "none" }]];
  return `:root{${css({ colorScheme: "light dark", supportedColorSchemes: "light dark" })}}`
    + `@media (${kebab("prefersColorScheme")}:dark){${r.map((x) => rule("", x)).join("")}}`
    + r.filter(([s]) => !s.startsWith(".zv")).map((x) => rule("[data-ogsc] ", x)).join("")
    + `@media (${kebab("maxWidth")}:600px){${phone.map((x) => rule("", x)).join("")}}`;
}
const META = `<meta name="viewport" content="width=${kebab("deviceWidth")},${kebab("initialScale")}=1"><meta name="${kebab("colorScheme")}" content="light dark"><meta name="${kebab("supportedColorSchemes")}" content="light dark">`;
const cap = (s) => (s ? s[0].toUpperCase() + s.slice(1) : s);

// The layout for one entry's content. Exported for the tests of each tone and part; renderEmail is what senders use.
export function renderLayout(def, c, d, mandatory) {
  const tone = TONES[c.tone] ? c.tone : "info";
  const t = TONES[tone];
  const appUrl = /^https:\/\//.test(String(d.appUrl ?? "")) ? String(d.appUrl).replace(/\/+$/, "") : null;
  const ctx = { assets: appUrl };
  for (const b of c.blocks ?? []) if (!BLOCKS[b.t]) throw new Error(`UNKNOWN_BLOCK:${b.t}`);
  const bt = (b) => (TONES[b.tone] ? b.tone : tone);
  const secondary = (c.secondary ?? []).slice(0, 2);
  const preheader = c.preheader ?? c.summary?.text ?? c.headline;
  const groupFoot = def.group.startsWith("billing") ? BILL_FOOT : def.group === "locations" ? LOC_FOOT : def.group === "security" ? SEC_FOOT : null;
  const f = { ...(groupFoot ?? {}), ...(c.footer ?? {}) };
  const why = f.why ?? (mandatory ? "this is about your account, your service or money." : "you chose to get this email.");
  const stop = mandatory ? (/always sent/.test(f.stop ?? "") ? f.stop : "This email is always sent because it is about your account, your service or money.")
    : (/turn this email off/i.test(f.stop ?? "") ? f.stop : "You can turn this email off in Settings > Notifications.");
  const role = ROLE_WORDS[d.role] ?? "a member of the team";
  const who = d.recipientName || d.recipientEmail || null;
  const sentTo = `Sent to ${who ? `${who}, ` : "you as "}${role}${d.role === "invited" ? " to" : " of"} ${d.business}${d.businessAddress ? `, ${d.businessAddress}` : ""}.`;
  const support = d.supportEmail ? `Reply to this email or write to ${d.supportEmail}.` : "Reply to this email.";
  // the legal line (owner decision AA30): the legal name always; the postal address once the platform setting
  // legal_postal_address is set (a go live item, docs/BILLING_EMAILS.md)
  const legal = `Zella Voice sends this email about the Zella Voice account of ${d.business}. ${LEGAL_NAME}${d.legalAddress ? `, ${d.legalAddress}` : ""}.`;
  const pad = (top, bottom = 0) => css({ padding: `${top}px 24px ${bottom}px` });

  // ---- HTML
  const logoStyle = (color, display) => css({ display, width: `${BRAND_LOGO.width}px`, height: `${BRAND_LOGO.height}px`, border: 0, fontFamily: FONT, fontSize: "18px", fontWeight: 700, lineHeight: "29px", color });
  const logo = appUrl
    ? `<img class="zvl" src="${esc(appUrl + BRAND_LOGO.light)}" width="${BRAND_LOGO.width}" height="${BRAND_LOGO.height}" alt="Zella Voice" style="${logoStyle(C.text, "block")}">`
      + `<!--[if !mso]><!--><img class="zvd" src="${esc(appUrl + BRAND_LOGO.dark)}" width="${BRAND_LOGO.width}" height="${BRAND_LOGO.height}" alt="Zella Voice" style="${logoStyle(DARK.t, "none")}"><!--<![endif]-->`
    : `<span class="et" style="${css({ fontFamily: FONT, fontSize: "18px", fontWeight: 700, lineHeight: "29px", color: C.text, whiteSpace: "nowrap" })}">Zella&nbsp;Voice</span>`;
  const top = `<tr><td class="epad" style="${css({ padding: "22px 24px 14px" })}">${table(FULL, `<tr><td valign="middle">${logo}</td>`
    + `<td valign="middle" align="right" class="ef ehidesm" style="${css({ fontSize: "12px", color: C.faint })}">${tx(t.word)}</td></tr>`)}</td></tr>`;
  const band = `<tr><td class="t${tone}band epad" bgcolor="${t.bg}" style="${css({ padding: "20px 24px 22px", backgroundColor: t.bg, backgroundImage: `linear-gradient(118deg,${t.bg} 0%,${t.bg} 40%,${t.g} 100%)`, borderRadius: "16px 16px 0 0" })}">`
    + table(FULL, `<tr><td width="46" valign="middle" style="${css({ width: "36px", paddingRight: "10px" })}">${bizMark(d, tone, 36)}</td>`
      + `<td valign="middle">${textSpan("et", { fontSize: "15px", fontWeight: 700, lineHeight: "20px", color: C.text }, d.business)}${textSpan("et2", { fontSize: "12px", lineHeight: "16px", color: C.text2 }, c.where || "Your Zella Voice account")}</td>`
      + `<td valign="middle" align="right">${chipHtml(c.label || t.word, tone, true)}</td></tr>`)
    + `<h1 class="et eh1" style="${css({ margin: "18px 0 4px", fontSize: "25px", lineHeight: "31px", fontWeight: 700, letterSpacing: "-0.3px", color: C.text })}">${tx(c.headline)}</h1>`
    + (c.sub ? `<p class="et2" style="${css({ margin: 0, fontSize: "14px", lineHeight: "20px", color: C.text2 })}">${tx(c.sub)}</p>` : "") + `</td></tr>`;
  const summary = c.summary ? `<tr><td class="epad" style="${pad(20)}">${table({ ...FULL, class: `t${tone}bd`, style: css({ border: `1px solid ${t.bd}`, borderRadius: "14px" }) }, `<tr><td style="${css({ padding: "14px 16px" })}">`
    + table(FULL, `<tr><td width="52" valign="top" style="${css({ width: "40px", paddingRight: "12px" })}">${tile(c.icon, tone, ctx, 40)}</td>`
      + `<td valign="middle"><p class="et" style="${css({ margin: 0, fontSize: "16px", lineHeight: "23px", color: C.text })}">${tx(c.summary.text)}</p></td></tr>`)
    + (c.summary.tiles?.length ? `<div style="${css({ height: "12px", lineHeight: "12px", fontSize: 0 })}">&nbsp;</div>${BLOCKS.stats({ tiles: c.summary.tiles.slice(0, 4) }, tone)}` : "")
    + `</td></tr>`)}</td></tr>` : "";
  const blocks = (c.blocks ?? []).map((b) => `<tr><td class="epad" style="${pad(22)}">${BLOCKS[b.t](b, bt(b), ctx)}</td></tr>`).join("");
  const btn = c.button ? `<tr><td class="epad" style="${pad(24)}">${table({ class: "ebtnw", style: css({ display: "inline-table" }) }, `<tr><td class="ebtn" bgcolor="${C.primary}" style="${css({ background: C.primary, borderRadius: "10px" })}">`
    + `<a href="${esc(safeUrl(c.button[1]))}" style="${css({ display: "inline-block", padding: "13px 24px", fontSize: "15px", fontWeight: 700, lineHeight: "20px", color: "#FFFFFF", textDecoration: "none" })}">${tx(c.button[0])}</a></td></tr>`)}`
    + (secondary.length ? `<p style="${css({ margin: "12px 0 0", fontSize: "14px", lineHeight: "20px" })}">${secondary.map(([s, u]) => `<a href="${esc(safeUrl(u))}" class="elink" style="${css({ color: C.primary, fontWeight: 600, marginRight: "16px" })}">${tx(s)}</a>`).join("")}</p>` : "")
    + `</td></tr>` : "";
  const fl = (label, text) => `<span class="et2" style="${css({ display: "block", marginTop: "6px", color: C.text2 })}"><b>${tx(label)}</b> ${tx(text)}</span>`;
  const footer = `<tr><td class="epad" style="${pad(26)}">${table({ ...FULL, class: "esub", style: css({ background: C.subtle, borderRadius: "12px" }) }, `<tr><td class="et2" style="${css({ padding: "14px 16px", fontSize: "13px", lineHeight: "19px", color: C.text2 })}">`
    + table({ style: css({ marginBottom: "8px" }) }, `<tr><td style="${css({ paddingRight: "8px" })}">${bizMark(d, tone, 20)}</td><td class="et" style="${css({ fontSize: "13px", fontWeight: 700, color: C.text })}">${tx(d.business)}</td></tr>`)
    + textSpan("et2", { color: C.text2 }, sentTo) + fl("Why you got this:", `You got this because ${why}`) + fl(mandatory ? "Change who gets it:" : "Stop or change:", cap(stop)) + fl("Questions?", support)
    + `</td></tr>`)}</td></tr>`
    + `<tr><td class="epad ef" style="${css({ padding: "14px 24px 22px", fontSize: "12px", lineHeight: "18px", color: C.faint })}">${tx(legal)}${appUrl ? ` <a href="${esc(appUrl)}/privacy" class="elink" style="${css({ color: C.faint })}">Privacy</a>` : ""}</td></tr>`;
  const html = `<!doctype html><html lang="en" xmlns="http://www.w3.org/1999/xhtml"><head><meta charset="utf-8">${META}`
    + `<title>${tx(c.subject)}</title><style>${darkCss()}</style></head>`
    + `<body class="ebg" style="${css({ margin: 0, padding: 0, background: C.bg, fontFamily: FONT })}">`
    + `<div style="${css({ display: "none", maxHeight: 0, overflow: "hidden", opacity: 0, color: "transparent" })}">${tx(preheader)}</div>`
    + table({ ...FULL, class: "ebg", bgcolor: C.bg, style: css({ background: C.bg, fontFamily: FONT }) }, `<tr><td align="center" style="${css({ padding: 0 })}">`
      + `<!--[if mso]><table role="presentation" width="600" align="center" cellpadding="0" cellspacing="0"><tr><td><![endif]-->`
      + table({ ...FULL, style: css({ maxWidth: "600px", margin: "0 auto" }) }, top
        + `<tr><td style="${css({ padding: "0 12px" })}">${table({ ...FULL, class: "ecard", bgcolor: C.card, style: css({ background: C.card, border: `1px solid ${C.border}`, borderRadius: "16px" }) }, band + summary + blocks + btn + footer)}</td></tr>`
        + `<tr><td style="${css({ height: "14px", fontSize: 0, lineHeight: 0 })}">&nbsp;</td></tr>`)
      + `<!--[if mso]></td></tr></table><![endif]--></td></tr>`)
    + `</body></html>`;

  // ---- plain text: the same facts
  const tiles = c.summary?.tiles?.length ? blockText({ t: "stats", tiles: c.summary.tiles.slice(0, 4) }) : [];
  const parts = (c.blocks ?? []).flatMap((b) => ["", ...blockText(b)]);
  const text = [
    `Zella Voice, ${d.business}`, `${c.label || t.word}${c.where ? `, ${c.where}` : ""}`, "", c.headline, ...(c.sub ? [c.sub] : []), "",
    ...(c.summary ? [c.summary.text, ...tiles] : []), ...parts,
    ...(c.button ? ["", `${c.button[0]}: ${safeUrl(c.button[1])}`] : []), ...secondary.map(([s, u]) => `${s}: ${safeUrl(u)}`),
    "", "____", sentTo, `Why you got this: You got this because ${why}`, `${mandatory ? "Change who gets it:" : "Stop or change:"} ${cap(stop)}`, `Questions? ${support}`, legal,
  ].map(nbText).join("\n").replace(/\n{3,}/g, "\n\n");
  return { subject: c.subject, preheader, html, text };
}

// One email, rendered: subject, preheader, HTML (tables and inline styles for email clients) and a plain text copy.
// The preview fills gaps with SAMPLE values. The sender passes { strict: true }: then a fact the email needs and the
// data doesn't have stops the email (MISSING_FIELD) instead of sending a made up value (COM-9).
const OPTIONAL = new Set(["exportLink", "supportEmail", "appUrl", "pagePath", "severity", "kind", "mandatory", "recipientName", "recipientEmail", "businessAddress",
  "businessLogoUrl", "legalAddress", "invoiceId", "businessId"]);
export function renderEmail(code, data = SAMPLE, { strict = false } = {}) {
  const def = emailByCode(code);
  if (!def) throw new Error(`UNKNOWN_EMAIL:${code}`);
  const d = strict
    ? new Proxy({ ...data }, { get: (t, k) => {
        if (typeof k !== "string" || k in t || OPTIONAL.has(k)) return t[k];
        throw new Error(`MISSING_FIELD:${code}:${k}`);
      } })
    : { ...SAMPLE, ...data };
  // the footer names the reader's real role: an unknown or empty role holds the email instead of guessing one
  if (strict && !Object.prototype.hasOwnProperty.call(ROLE_WORDS, String(d.role))) throw new Error(`MISSING_FIELD:${code}:role`);
  const c = def.build(d);
  const mandatory = typeof d.mandatory === "boolean" ? d.mandatory : def.mandatory;
  return { code, name: def.name, mandatory, ...renderLayout(def, c, d, mandatory) };
}
