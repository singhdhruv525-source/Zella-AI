// Rendered in headless Chrome by web/tests/staffPaymentStop.test.mjs: each panel and dialog of the Staff page is opened while the business may save, then the payment
// stop begins with it still open. What its saving button says before and after, and what was sent when it is pressed all the same, goes into <pre id="out"> as JSON.
import { createRoot } from "react-dom/client";
import { flushSync } from "react-dom";
import { PaymentStopped } from "../../src/paymentStopContext.js";
import { supabase } from "../../src/supabase.js";
import { ShiftPanel } from "../../src/staff/OnCall.jsx";
import { AccessPanel, Deactivate, PersonPanel, ReassignPanel, TimeOffPanel } from "../../src/staff/Panels.jsx";
import { TimeOff } from "../../src/staff/TimeOff.jsx";

const sent = [], READS = ["zella_team_roster", "zella_time_off_list"], soon = (h) => new Date(Date.now() + h * 36e5).toISOString();
const ANSWERS = { zella_team_roster: [{ user_id: "u2", name: "Maya Example", role: "manager" }], zella_time_off_list: { requests: [], approved: [{ id: "b1", staff_id: "p1", name: "Theo Example", start: soon(48), end: soon(72), all_day: true }] } };
supabase.rpc = async (fn) => { if (!READS.includes(fn)) sent.push(fn); return { data: ANSWERS[fn] ?? null, error: null }; };
supabase.from = (table) => { const q = new Proxy(() => {}, { get: (_, k) => (k === "then" ? (done) => done({ data: { id: "p1" }, count: 0, error: null }) : (...a) => { if (["insert", "update", "delete", "upsert"].includes(k)) sent.push(`${k} ${table}`); return a && q; }) }); return q; };

const workspace = { id: "b", timezone: "America/New_York", role: "owner" }, words = { one: "Stylist", many: "Stylists", booking: "Appointment", bookings: "Appointments" }, no = () => {};
const r = { id: "p1", key: "p1", kind: "person", name: "Theo Example", email: "theo@example.com", role: "staff", user_id: "u1", is_active: true, color: "#FF4F2E", working_hours: {} }, none = { ...r, role: null, user_id: null };
const page = { of: "b", me: "u9", can_manage: true, can_access: true, can_set_roles: true, people: [r], members: [], invitations: [] }, all = { workspace, page, words, tz: workspace.timezone, onClose: no, onSaved: no };
const CASES = {
  add: [<PersonPanel key="a" {...all} receptionist="Siva" />, "Add stylist"],
  edit: [<PersonPanel key="b" {...all} person={r} receptionist="Siva" />, "Save"],
  "time off": [<TimeOffPanel key="c" {...all} person={r} />, "Add time off"],
  reassign: [<ReassignPanel key="d" {...all} r={r} />, "Reassign"],
  "remove access": [<AccessPanel key="e" {...all} r={r} onEdit={no} />, "Remove access", "Remove access"],
  invite: [<AccessPanel key="f" {...all} r={none} onEdit={no} />, "Send invitation"],
  deactivate: [<Deactivate key="g" {...all} r={r} />, "Deactivate"],
  "remove time off": [<TimeOff key="h" {...all} now={new Date()} refreshKey="1" onChanged={no} onNotice={no} stopped={false} />, "Remove", "Remove"],
  "on call": [<ShiftPanel key="i" {...all} staff={[{ id: "p1", name: "Theo Example", has_phone: true }]} today="2027-01-14" />, "Save"],
};
const tick = (ms = 40) => new Promise((done) => setTimeout(done, ms));
const box = () => document.querySelector("[role=dialog], [role=alertdialog]"), named = (root, name) => [...(root?.querySelectorAll("button") ?? [])].filter((b) => b.textContent.trim() === name).pop();
async function run() {
  const out = {};
  for (const [name, [panel, verb, first]] of Object.entries(CASES)) {
    const host = document.createElement("div"); document.body.append(host);
    const root = createRoot(host), show = (stopped) => flushSync(() => root.render(<PaymentStopped.Provider value={stopped}>{panel}</PaymentStopped.Provider>));
    show(false); await tick(200);
    if (first) { named(box() ?? document, first).click(); await tick(200); }
    const button = named(box(), verb), before = button ? button.disabled : "no button";
    show(true); await tick();
    const after = named(box(), verb)?.disabled ?? "no button"; sent.length = 0; named(box(), verb)?.click(); await tick();
    out[name] = { before, after, sent: [...sent], says: box()?.querySelector("[role=alert]")?.textContent ?? "" };
    root.unmount(); host.remove(); await tick(200);
  }
  const pre = document.createElement("pre"); pre.id = "out"; pre.textContent = JSON.stringify(out); document.body.append(pre);
}
run().catch((e) => { const pre = document.createElement("pre"); pre.id = "out"; pre.textContent = JSON.stringify({ crash: String(e?.stack ?? e) }); document.body.append(pre); });
