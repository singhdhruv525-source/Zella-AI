// Test only (never in the app): answers the CRM preview's Supabase reads with invented sample data, so the redesign
// can be checked in a browser with nothing reaching a database. Every name, number and address here is made up.
const BIZ = "00000000-0000-0000-0000-000000000000";
const nyDate = new Intl.DateTimeFormat("en-CA", { timeZone: "America/New_York" }).format(new Date());
const at = (hhmm, dayOffset = 0) => {
  const [h, m] = hhmm.split(":").map(Number);
  const d = new Date(`${nyDate}T00:00:00Z`);
  d.setUTCDate(d.getUTCDate() + dayOffset);
  d.setUTCHours(h + 5, m);   // New York is UTC-5 in December
  return d.toISOString();
};
const ago = (min) => new Date(Date.now() - min * 60000).toISOString();

const SETS = {
  dental: { titles: ["Cleaning and checkup", "Crown fitting", "New patient exam", "Whitening", "Filling", "Consultation"], party: false },
  hvac: { titles: ["Furnace tune up", "AC not cooling", "Duct inspection", "Thermostat install", "Heat pump repair", "Estimate visit"], party: false },
  restaurant: { titles: ["Dinner", "Birthday dinner", "Dinner", "Anniversary", "Dinner", "Late seating"], party: true },
  "beauty-salon": { titles: ["Cut and color", "Blowout", "Balayage", "Trim", "Highlights", "Bridal trial"], party: false, staff: true },
  legal: { titles: ["Initial consultation", "Contract review", "Estate planning", "Lease dispute", "Initial consultation", "Follow up meeting"], party: false },
};
const PEOPLE = [
  ["Maya", "Okafor", "voice"], ["Daniel", "Reyes", "website"], ["Priya", "Natarajan", "referral"], ["Tom", "Becker", "phone"],
  ["Lena", "Fischer", "google"], ["Marcus", "Hale", "manual"], ["Sofia", "Marin", "voice"], ["Owen", "Clarke", "website"],
  ["Hana", "Sato", "referral"], ["Jonah", "Price", "voice"], ["Ruby", "Alvarez", "manual"], ["Ezra", "Quinn", "website"],
];
function people() {
  return PEOPLE.map(([first_name, last_name, source], i) => ({
    id: `c0000000-0000-0000-0000-00000000000${i.toString(16)}`, business_id: BIZ, first_name, last_name, company_name: null,
    phone: `+1555010${String(i).padStart(4, "0")}`, email: `${first_name.toLowerCase()}@example.com`, source, notes: null, tags: [],
    created_at: ago(60 * 24 * (i * 2 + 1)), last_contacted_at: i % 3 === 0 ? null : ago(60 * 24 * i), lead_stage: ["new", "contacted", "qualified", "won", "new", "lost"][i % 6],
    next_follow_up_at: i % 4 === 1 ? ago(-60 * 24) : null, priority: i === 2 ? "urgent" : i === 4 ? "high" : "normal", assigned_to: null,
  }));
}
function appts(industry) {
  const s = SETS[industry] ?? SETS.dental;
  const ppl = people();
  const times = [["08:30", 45], ["09:30", 60], ["11:00", 30], ["13:15", 90], ["15:00", 45], ["17:30", 60]];
  const status = ["completed", "confirmed", "scheduled", "scheduled", "scheduled", "scheduled"];
  return times.map(([t, mins], i) => ({
    id: `a0000000-0000-0000-0000-00000000000${i}`, business_id: BIZ, customer_id: ppl[i].id, title: s.titles[i],
    start_time: at(t), end_time: new Date(new Date(at(t)).getTime() + mins * 60000).toISOString(), status: status[i],
    checked_in_at: i === 1 ? ago(20) : i === 0 ? ago(200) : null, party_size: s.party ? [2, 4, 2, 6, 3, 2][i] : null, table_ids: [], staff_id: s.staff ? STAFF[i % 3].id : null,
    booking_state: "booked", description: null, internal_notes: null, location: null, record_id: null,
  }));
}
function calls() {
  const ppl = people();
  return [
    { id: "d1", status: "completed", direction: "inbound", ai_handled: true, needs_human: false, from_number: ppl[6].phone, customer_id: ppl[6].id, created_at: ago(12), summary: "Asked to move Thursday's visit to next week.", outcome: "rescheduled", metadata: {}, duration_seconds: 184 },
    { id: "d2", status: "missed", direction: "inbound", ai_handled: false, needs_human: false, from_number: "+15550109999", customer_id: null, created_at: ago(48), summary: null, outcome: null, metadata: {}, duration_seconds: 0 },
    { id: "d3", status: "completed", direction: "inbound", ai_handled: true, needs_human: false, from_number: ppl[1].phone, customer_id: ppl[1].id, created_at: ago(95), summary: "Booked a first visit for Friday morning.", outcome: "booked", metadata: {}, duration_seconds: 241 },
  ];
}
// the Calls page's rows (zella_call_row's shape) and a full call for its drawer
function callRows() {
  const ppl = people();
  const row = (id, i, status, ai, mins, summary, outcome, extra = {}) => ({ id, business_id: BIZ, status, direction: "inbound", ai_handled: ai, needs_human: false,
    escalation_resolved_at: null, from_number: i === null ? "+15550109999" : ppl[i].phone, customer_id: i === null ? null : ppl[i].id, created_at: ago(mins),
    started_at: ago(mins), summary, outcome, duration_seconds: status === "missed" ? 0 : 60 + mins, metadata: {}, follow_ups: [], has_transcript: status !== "missed",
    recording_url: status === "missed" ? null : "https://example.com/recording.mp3", assigned_to: null, ...extra });
  return [
    row("k1", 6, "completed", true, 12, "Asked to move Thursday's visit to next week.", "booked"),
    row("k2", null, "missed", false, 48, null, null),
    row("k3", 3, "completed", true, 75, "Wants a person to call about a bill.", "callback_needed", { needs_human: true, escalated_at: ago(74), escalation_reason: "billing_question" }),
    row("k4", 1, "completed", true, 95, "Booked a first visit for Friday morning.", "booked"),
    row("k5", 9, "missed", false, 180, null, null, { metadata: { followed_up_at: ago(150) } }),
    row("k6", 4, "completed", false, 60 * 26, "Called back about the estimate.", "resolved"),
  ];
}
const TRANSCRIPT = [{ role: "assistant", text: "Thanks for calling. How can I help today?" }, { role: "user", text: "I'd like to move my visit on Thursday to next week." },
  { role: "assistant", text: "Of course. I have Tuesday at 10:00 AM or Wednesday at 2:00 PM. Which suits you?" }, { role: "user", text: "Tuesday at ten, please." }];

function convos() {
  const ppl = people();
  return [
    { id: "e1", channel: "sms", subject: null, status: "open", last_message_at: ago(5), last_inbound_at: ago(5), last_read_at: null, customer_id: ppl[0].id, ai_handled: true, priority: "normal", handover_at: null, assigned_to: null, updated_at: ago(5) },
    { id: "e2", channel: "email", subject: "Question about my invoice", status: "open", last_message_at: ago(130), last_inbound_at: ago(130), last_read_at: ago(100), customer_id: ppl[3].id, ai_handled: false, priority: "high", handover_at: ago(120), assigned_to: null, updated_at: ago(120) },
    { id: "e3", channel: "sms", subject: null, status: "open", last_message_at: ago(60 * 26), last_inbound_at: ago(60 * 27), last_read_at: ago(60 * 20), customer_id: ppl[8].id, ai_handled: true, priority: "normal", handover_at: null, assigned_to: null, updated_at: ago(60 * 26) },
  ];
}
const STAFF = [{ id: "s0000000-0000-0000-0000-000000000001", name: "Ines Moreau" }, { id: "s0000000-0000-0000-0000-000000000002", name: "Kai Brennan" }, { id: "s0000000-0000-0000-0000-000000000003", name: "Rosa Lindqvist" }];
function board() {
  const ppl = people();
  const techs = [{ id: "s1", name: "Dev Patel" }, { id: "s2", name: "Carla Nunes" }, { id: "s3", name: "Theo Grant" }];
  const job = (i, t, title, status, staff, loc) => ({ id: `j${i}`, title, start: at(t), status, staff_id: staff, crew: [], booking_state: "booked",
    customer: { id: ppl[i].id, name: `${ppl[i].first_name} ${ppl[i].last_name}`, phone: ppl[i].phone }, location: loc, checklist: [], record: null });
  return { technicians: techs, arrival_window_minutes: 120, can_work: true, jobs: [
    job(0, "08:00", "Furnace tune up", "completed", "s1", "14 Alder St"),
    job(1, "09:30", "AC not cooling", "on_site", "s2", "88 Pine Ave"),
    job(2, "11:00", "Duct inspection", "en_route", "s1", "3 Birch Ct"),
    job(3, "13:00", "Thermostat install", "assigned", "s3", "210 Cedar Rd"),
    job(4, "14:30", "Heat pump repair", "unassigned", null, "57 Elm St"),
    job(5, "16:00", "Estimate visit", "unassigned", null, "9 Maple Dr"),
  ] };
}
function callbacks() {
  const ppl = people();
  return [
    { id: "cb1", customer_id: ppl[9].id, reason: "missed_call", priority: "high", status: "new", contact_number: ppl[9].phone, summary: null, due_at: ago(95), created_at: ago(100) },
    { id: "cb2", customer_id: null, reason: "requested", priority: "normal", status: "due", contact_number: "+15550107777", summary: "Wants a quote before Friday.", due_at: ago(10), created_at: ago(60) },
    { id: "cb3", customer_id: ppl[5].id, reason: "needs_human", priority: "urgent", status: "needs_review", contact_number: ppl[5].phone, summary: "Asked to speak with the owner.", due_at: ago(30), created_at: ago(35) },
  ];
}
const OPS = {
  legal: [{ key: "matters", plural: "Matters", icon: "gavel", open: 7, overdue: 1, due_today: 2, unassigned: 0 }, { key: "document_requests", plural: "Document requests", icon: "description", open: 4, overdue: 0, due_today: 1, unassigned: 0 }],
  dental: [{ key: "recalls", plural: "Recalls", icon: "event_repeat", open: 12, overdue: 3, due_today: 2, unassigned: 0 }, { key: "treatment_plans", plural: "Treatment plans", icon: "medical_services", open: 5, overdue: 0, due_today: 0, unassigned: 0 }],
  hvac: [{ key: "equipment", plural: "Equipment", icon: "hvac", open: 4, overdue: 0, due_today: 1, unassigned: 0 }, { key: "agreements", plural: "Service agreements", icon: "handshake", open: 9, overdue: 2, due_today: 1, unassigned: 0 }],
  "beauty-salon": [{ key: "memberships", plural: "Memberships", icon: "card_membership", open: 6, overdue: 0, due_today: 0, unassigned: 0 }],
  restaurant: [{ key: "special_requests", plural: "Special requests", icon: "room_service", open: 3, overdue: 0, due_today: 2, unassigned: 0 }],
};
function tableBoard() {
  const T = (id, name, x, y, seats, shape, state, extra = {}) => ({ id, name, label: name, section: "Main room", x, y, seats, shape, state, ...extra });
  return { tables: [
    T("t1", "T1", 15, 30, 2, "square", "seated", { current: { guest: "Sato", party: 2 } }), T("t2", "T2", 45, 30, 4, "square", "reserved", { next: { at: at("19:00") } }),
    T("t3", "T3", 75, 30, 4, "square", "available"), T("t4", "T4", 20, 70, 6, "rect", "seated", { current: { guest: "Hale", party: 6 } }),
    T("t5", "T5", 50, 70, 2, "square", "clearing"), T("t6", "T6", 80, 70, 4, "square", "available"),
  ] };
}
const MESSAGES = {
  e1: [
    { id: "m1", sender_type: "customer", content: "Hi, I have a visit booked for Thursday.", created_at: ago(9), metadata: {} },
    { id: "m2", sender_type: "ai", content: "Hi Maya, yes: Thursday at 9:30 AM. Is there anything you'd like to change?", created_at: ago(8), metadata: {} },
    { id: "m3", sender_type: "customer", content: "Can I bring my partner along on the same visit?", created_at: ago(5), metadata: {} },
  ],
  e2: [{ id: "m4", sender_type: "customer", content: "Hi, I was charged twice last month. Could you check?", created_at: ago(130), metadata: {} }],
  e3: [{ id: "m5", sender_type: "ai", content: "You're all set for Friday at 10:00 AM.", created_at: ago(60 * 27), metadata: {} }, { id: "m6", sender_type: "customer", content: "Thanks, see you then!", created_at: ago(60 * 26), metadata: {} }],
};
const PREVIEWS = { e1: "Can I bring my partner along on the same visit?", e2: "Hi, I was charged twice last month. Could you check?", e3: "Thanks, see you then!" };

function answer(industry, url, method, body) {
  const u = new URL(url);
  const path = u.pathname;
  const q = u.searchParams;
  const sel = q.get("select") ?? "";
  if (path.startsWith("/auth/")) return { status: 200, body: {} };
  if (path.startsWith("/rest/v1/rpc/")) {
    const fn = path.split("/").pop();
    if (fn === "zella_spam_overview") return { status: 500, body: { message: "preview: spam overview unavailable", code: "XX000" } };
    if (fn === "zella_calls_page") {
      const f = (body && JSON.parse(body).p_filter) || "all";
      const keep = { all: () => true, missed: (c) => c.status === "missed", ai: (c) => c.ai_handled, answered: (c) => c.status === "completed", human: (c) => c.needs_human, recorded: (c) => Boolean(c.recording_url) }[f] ?? (() => true);
      const rows = callRows().filter(keep);
      return { status: 200, body: { rows, total: rows.length, missed_open: 1, next: null } };
    }
    if (fn === "zella_inbox_page") {
      const f = (body && JSON.parse(body).p_filter) || "all";
      const unread = (c) => Boolean(c.last_inbound_at) && (!c.last_read_at || new Date(c.last_inbound_at) > new Date(c.last_read_at));
      const handed = (c) => !c.ai_handled && Boolean(c.handover_at) && c.status !== "closed";
      const keepConvo = { all: () => true, messages: () => true, unread, sms: (c) => c.channel === "sms", email: (c) => c.channel === "email", human: handed, messages_human: handed }[f] ?? (() => false);
      const keepCall = { all: true, calls: true, missed: true, human: true }[f] ?? false;
      const rows = [
        ...convos().filter(keepConvo).map((c) => ({ kind: "convo", id: c.id, at: c.last_message_at, row: c })),
        ...(keepCall ? calls() : []).map((c) => ({ kind: "call", id: c.id, at: c.created_at, row: c })),
      ].sort((a, b) => new Date(b.at) - new Date(a.at));
      return { status: 200, body: { rows, total: rows.length, unread_total: 1, next: null } };
    }
    if (fn === "zella_inbox_previews") return { status: 200, body: Object.entries(PREVIEWS).map(([conversation_id, preview]) => ({ conversation_id, preview })) };
    if (fn === "zella_leads_page") {
      const rows = people().slice(0, 8);
      return { status: 200, body: { rows, total: rows.length, overdue_total: 2, columns: { new: 3, contacted: 2, qualified: 1, converted: 1, lost: 1 }, next: null } };
    }
    if (fn === "zella_today_operations") return { status: 200, body: OPS[industry] ?? [] };
    if (fn === "zella_dispatch_board") return { status: 200, body: board() };
    if (fn === "zella_table_board") return { status: 200, body: tableBoard() };
    if (fn === "zella_team_roster") return { status: 200, body: [{ user_id: "u1", name: "Ines Moreau" }, { user_id: "u2", name: "Kai Brennan" }, { user_id: "u3", name: "Rosa Lindqvist" }] };
    return { status: 200, body: null };
  }
  const table = path.replace("/rest/v1/", "");
  const isHead = method === "HEAD";
  let rows = [];
  if (table === "appointments" && sel === "*") rows = appts(industry);
  else if (table === "customers") {
    const inIds = q.get("id");
    if (inIds && inIds.startsWith("in.")) {
      const ids = inIds.slice(4, -1).split(",").map((x) => x.replace(/"/g, ""));
      rows = people().filter((p) => ids.includes(p.id));
    } else if (sel === "*") rows = people();
    else if (q.get("created_at")) rows = people().slice(0, 2);
  } else if (table === "calls_view" && q.get("id")) rows = callRows().filter((c) => `eq.${c.id}` === q.get("id")).map((c) => ({ ...c, transcript: c.status === "missed" ? null : TRANSCRIPT }));
  else if (table === "calls_view" && q.get("order")) rows = calls();
  else if (table === "calls_view") rows = calls().slice(0, 2);
  else if (table === "conversations" && q.get("id")) rows = convos().filter((c) => `eq.${c.id}` === q.get("id"));
  else if (table === "conversations") rows = convos();
  else if (table === "callbacks") rows = callbacks();
  else if (table === "integrations") rows = [{ provider: "telnyx", status: "active" }, { provider: "resend", status: "active" }];
  else if (table === "conversation_messages") rows = MESSAGES[(q.get("conversation_id") ?? "").replace("eq.", "")] ?? [];
  else if (table === "waitlist_entries") return { status: 200, body: [], count: 3, head: isHead };
  else if (table === "staff_members") rows = industry === "beauty-salon" ? STAFF : [];
  else if (table === "crm_tasks") rows = [{ id: "t1", title: "Call back about the estimate", body: null, priority: "high", due_at: at("16:00"), customer_id: people()[4].id }];
  const single = (u.searchParams.get("limit") === "1") || false;
  return { status: 200, body: rows, count: rows.length, head: isHead, single };
}

async function setup(page, industry) {
  await page.route(/zzpreviewonly00\.supabase\.co/, async (route) => {
    const req = route.request();
    const a = answer(industry, req.url(), req.method(), req.postData());
    const accept = req.headers()["accept"] ?? "";
    let body = a.body;
    if (accept.includes("application/vnd.pgrst.object") && Array.isArray(body)) body = body[0] ?? null;
    await route.fulfill({
      status: a.status,
      headers: { "content-type": "application/json", "content-range": `0-${Math.max(0, (a.count ?? 1) - 1)}/${a.count ?? 0}`, "access-control-allow-origin": "*", "access-control-allow-headers": "*", "access-control-expose-headers": "content-range" },
      body: a.head ? "" : JSON.stringify(body),
    });
  });
}
module.exports = { setup };
