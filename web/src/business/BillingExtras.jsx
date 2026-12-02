// Paid extra locations and numbers on the admin's billing screens (owner decisions AA1, AA3, AA24; docs/PAYMENTS_ARCHITECTURE.md
// §6.6a; sql/zella_billing_admin_reads.sql). The server decides everything (NN-6): the states, the amounts, the monthly
// total and who may decide (can_decide) come from its reads, and every decision is checked again there
// (zella_location_request_decide, zella_extra_line_decide: the owner or the partner, never the asker, two step sign in,
// a reason).
import { useState } from "react";
import { Card, Empty } from "./shared";
import { DataTable, ErrorNote, Filters, Pager, Pill, Select, friendlyError, rpc, useLoad, whenText } from "../admin/adminOps";
import { ConfirmPopup } from "../ui/ConfirmPopup";
import { ApprovalSlot, Approvals, Receipt } from "../ui/PopupParts";
import { humanize } from "../copy/labels";
import { supabase } from "../supabase";
import {
  PAYMENTS_OFF, PAYMENT_STATES, adminRequestView, billLineWords, canDecide, decisionRefusal, numberRequestView, paymentItemView, requestView,
  usdCents, whoMayAct, zonedText,
} from "../lib/extraLines.js";

const missing = (e) => /could not find the function|PGRST202|does not exist|needs the latest/i.test(String(e ?? ""));
const refusedCode = (e) => /NOT_ALLOWED|APPROVER_REQUIRED/.test(String(e ?? ""));
// the decision keeps the server's own code, so its refusal can be said in words (decisionRefusal)
async function decide(name, args) {
  const { data, error } = await supabase.rpc(name, args);
  if (error) throw new Error(error.message ?? "That didn't work.");
  return data;
}
const NOT_ON_DB = "Shown once the billing update is on this database.";

// ---------- a business's Billing tab: the monthly bill and its paid extras, from zella_admin_business_billing ----------
export function BusinessBilling({ businessId, zone }) {
  const live = useLoad(() => rpc("zella_payments_live"), []);
  const bill = useLoad(() => rpc("zella_admin_business_billing", { p_business_id: businessId }), [businessId]);
  const [deciding, setDeciding] = useState(null);
  const b = bill.data;
  const notOnDb = missing(bill.error);
  const paymentsOff = live.data === false;
  const rows = Array.isArray(b?.requests) ? b.requests.map((r, i) => ({ key: r.line_id ?? r.request_id ?? i, raw: { ...r, status: r.state }, view: adminRequestView(r, zone), at: r.requested_at })) : [];
  return (
    <>
      <Card title="On each monthly bill" description="The plan, each extra location and extra number with its quantity and price, and the monthly total.">
        {paymentsOff && <p className="op-muted">{PAYMENTS_OFF}</p>}
        {notOnDb ? <Empty>{NOT_ON_DB}</Empty> : <>
          <ErrorNote error={bill.error} onRetry={bill.reload} />
          {bill.loading && !b ? <p className="op-muted">Loading…</p> : b && (
            <dl className="op-facts">
              <div><dt>Plan</dt><dd>{b.plan ? `${humanize(b.plan.tier)}, ${usdCents(b.plan.price_minor)} ${b.plan.interval === "yearly" ? "a year" : "a month"}${b.plan.stripe_price_minor != null && b.plan.stripe_price_minor !== b.plan.price_minor ? `; Stripe bills ${usdCents(b.plan.stripe_price_minor)}` : ""}` : "No plan saved yet"}</dd></div>
              {(b.lines ?? []).map((l) => { const w = billLineWords(l); return <div key={`${l.kind}-${l.unit_price_minor}`}><dt>{w.what}</dt><dd>{w.detail}: {w.total}</dd></div>; })}
              {!(b.lines ?? []).length && <div><dt>Extra locations and numbers</dt><dd>None on the bill</dd></div>}
              <div><dt>Monthly total</dt><dd>{b.monthly_total_minor == null ? "Not available" : `${usdCents(b.monthly_total_minor)} a month, before any pay as you go minutes`}</dd></div>
              <div><dt>Card</dt><dd>{b.card?.words ?? "Not available"}</dd></div>
            </dl>
          )}
        </>}
      </Card>
      {/* the business page's own card markup (shared.jsx Card), across the grid like Go live readiness (op-wide): the table is wide */}
      <section className="owner-panel op-card op-wide">
        <div className="owner-panel-heading"><div><h2>Paid extra locations and numbers</h2>
          <p>Asked for, approved and added. The owner or the partner decides; then the business owner confirms the exact charge and pays it.</p></div></div>
        <div className="op-card-body">
          {paymentsOff && <p className="op-muted">{PAYMENTS_OFF} An approval is recorded as a dry run and adds nothing.</p>}
          {notOnDb ? <Empty>{NOT_ON_DB}</Empty> : <>
            <ErrorNote error={bill.error} onRetry={bill.reload} />
            <ExtrasTable rows={rows} loading={bill.loading && !b} error={Boolean(bill.error) && !b} date={(v) => zonedText(v, zone) || whenText(v, "Not available")}
              empty="No paid extras. A request for an extra location or number appears here." onDecide={setDeciding} />
          </>}
          {deciding && <Decide row={deciding.row} approve={deciding.approve} paymentsLive={paymentsOff ? false : live.data === true ? true : null}
            onClose={() => setDeciding(null)} onDone={() => { setDeciding(null); bill.reload(); }} />}
        </div>
      </section>
    </>
  );
}

function ExtrasTable({ rows, loading, error, empty, date, onDecide, onOpenBusiness = null, withBusiness = false }) {
  return (
    <DataTable loading={loading} error={error} rows={rows} rowKey={(r) => r.key} cards empty={empty}
      onRow={onOpenBusiness ? (r) => onOpenBusiness(r.raw.business_id) : undefined}
      columns={[
        ...(withBusiness ? [["Business", (r) => r.raw.business_name ?? r.raw.business ?? "Not available"]] : []),
        ["What", (r) => r.view.what],
        ["Price", (r) => r.view.price, "op-num"],
        ["Status", (r) => <Pill tone={r.view.tone}>{r.view.label}</Pill>],
        ["What happens next", (r) => r.view.next],
        ["Asked", (r) => date(r.at)],
        ["Decision", (r) => (canDecide(r.raw) && r.raw.status === "requested"
          ? <span className="ic-actions">
              <button type="button" className="owner-secondary-button op-small" onClick={(e) => { e.stopPropagation(); onDecide({ row: r, approve: false }); }}>Decline</button>
              <button type="button" className="owner-primary-button op-small" onClick={(e) => { e.stopPropagation(); onDecide({ row: r, approve: true }); }}>Approve</button>
            </span>
          : <span className="op-muted">{whoMayAct(r.raw)}</span>), "col-actions"],
      ]} />
  );
}

// ---------- Admin, Payments: requests waiting for a decision, and the Payments list with its states ----------
export function PaymentsExtras({ onOpenBusiness }) {
  const live = useLoad(() => rpc("zella_payments_live"), []);
  // answered to the owner and the partner only; anyone else is refused, and is told who decides
  const locs = useLoad(() => rpc("zella_location_requests", { p_business: null }), []);
  const nums = useLoad(() => rpc("zella_extra_lines_requested", { p_limit: 200 }), []);
  const [deciding, setDeciding] = useState(null);
  const paymentsLive = typeof live.data === "boolean" ? live.data : null;
  const locRows = Array.isArray(locs.data?.items)
    ? locs.data.items.map((r) => ({ key: `l:${r.id}`, kind: "location", raw: r, view: requestView(r, { paymentsLive }), at: r.created_at })) : [];
  const numRows = Array.isArray(nums.data?.items)
    ? nums.data.items.map((x) => ({ key: `n:${x.line_id}`, kind: "number", raw: { ...x, status: "requested", business_name: x.business }, view: numberRequestView(x), at: x.requested_at })) : [];
  const rows = [...numRows, ...locRows].sort((a, b) => String(b.at ?? "").localeCompare(String(a.at ?? "")));
  const approverOnly = refusedCode(locs.error);
  return (
    <>
      {paymentsLive === false && <p className="op-muted">{PAYMENTS_OFF} An approval is recorded as a dry run and adds nothing.</p>}
      <h3 className="op-gap-top">Waiting for a decision</h3>
      {missing(locs.error) ? <Empty>{NOT_ON_DB}</Empty> : approverOnly ? <p className="op-muted">Requests waiting for a decision are shown only to the owner and the partner.</p> : <>
        <ErrorNote error={locs.error} onRetry={locs.reload} />
        <ExtrasTable rows={rows} loading={locs.loading && !locs.data} error={Boolean(locs.error) && !locs.data} withBusiness onOpenBusiness={onOpenBusiness}
          date={(v) => whenText(v, "Not available")} empty="Nothing waiting for a decision." onDecide={setDeciding} />
      </>}
      {!approverOnly && refusedCode(nums.error) && <p className="op-muted op-gap-top">Extra numbers waiting for a decision are shown only to the owner and the partner.</p>}
      {nums.error && !refusedCode(nums.error) && !missing(nums.error) && <ErrorNote error={`Extra numbers didn't load. ${nums.error}`} onRetry={nums.reload} />}
      <h3 className="op-gap-top">Invoices and paid extras</h3>
      <PaymentsList onOpenBusiness={onOpenBusiness} />
      {deciding && <Decide row={deciding.row} approve={deciding.approve} paymentsLive={paymentsLive} onClose={() => setDeciding(null)}
        onDone={() => { setDeciding(null); locs.reload(); nums.reload(); }} />}
    </>
  );
}

const PAGE = 50;
function PaymentsList({ onOpenBusiness }) {
  const [state, setState] = useState(null);
  const [offset, setOffset] = useState(0);
  const r = useLoad(() => rpc("zella_admin_billing_payments", { p_business_id: null, p_state: state, p_limit: PAGE, p_offset: offset }), [state, offset]);
  const items = Array.isArray(r.data?.items) ? r.data.items : null;
  if (missing(r.error)) return <Empty>{NOT_ON_DB}</Empty>;
  return (
    <>
      <Filters active={state ? 1 : 0} onClear={() => { setState(null); setOffset(0); }}>
        <Select label="State" value={state} onChange={(v) => { setState(v); setOffset(0); }} options={PAYMENT_STATES} />
      </Filters>
      <ErrorNote error={r.error} onRetry={r.reload} />
      <DataTable loading={r.loading && !r.data} error={Boolean(r.error) && !r.data} rows={items ?? []} rowKey={(x) => `${x.kind}:${x.id}`} cards
        empty={state ? "Nothing in this state." : "No invoices or paid extras yet. They appear here once payments are switched on."}
        onRow={onOpenBusiness ? (x) => onOpenBusiness(x.business_id) : undefined}
        columns={[
          ["Business", (x) => x.business_name ?? "Not available"],
          ["What", (x) => { const v = paymentItemView(x); return <>{v.what}{v.lines.length > 0 && <small className="op-muted" style={{ display: "block" }}>{v.lines.join("; ")}</small>}</>; }],
          ["State", (x) => { const v = paymentItemView(x); return <Pill tone={v.tone}>{v.label}</Pill>; }],
          ["Amount", (x) => paymentItemView(x).amount, "op-num"],
          ["Date", (x) => whenText(x.at, "Not available")],
        ]} />
      {r.data?.total > PAGE && <Pager total={r.data.total} offset={offset} onChange={setOffset} pageSize={PAGE} />}
    </>
  );
}

// The approve or decline pop-up: the receipt card, the two approval slots and what happens, with a reason for the audit log.
function Decide({ row, approve, paymentsLive, onClose, onDone }) {
  const v = row.view;
  const price = row.raw.price_minor ?? row.raw.price_cents;
  const isLocation = row.kind === "location" || (row.raw.kind === "extra_location" && !row.raw.line_id);
  return (
    <ConfirmPopup size="dialog560" tint={approve ? "apex" : "calm"} icon={approve ? "task_alt" : "block"}
      title={approve ? `Approve ${v.what}?` : `Decline ${v.what}?`}
      sub={row.raw.business_name ?? row.raw.business ?? null}
      confirmLabel={approve ? "Approve" : "Decline"} busyLabel={approve ? "Approving" : "Declining"}
      reason={{ label: "Reason", min: 3, max: 300, rows: 2, placeholder: approve ? "Why this is approved" : "Why this is declined" }}
      what={approve
        ? [["mail", "The business owner is asked to confirm Stripe's exact amount for the rest of this billing period."],
          ["lock", "Nothing is charged until they confirm. It is added only when that invoice is paid."],
          ["schedule", "Not paid within 7 days, nothing is added and the business owner is told."],
          paymentsLive === false ? ["block", "Payments are off: this is recorded as a dry run. Nothing is added or charged."] : null]
        : [["block", "Nothing is added or charged."]]}
      errorText={(e) => decisionRefusal(e?.message) ?? `${friendlyError(e)} Nothing changed.`}
      onConfirm={({ reason }) => (isLocation
        ? decide("zella_location_request_decide", { p_request: row.raw.request_id ?? row.raw.id, p_approve: approve, p_reason: reason })
        : decide("zella_extra_line_decide", { p_line: row.raw.line_id, p_approve: approve, p_reason: reason }))}
      after={() => { onDone(); return { done: true }; }}
      onClose={onClose}>
      <Receipt head={v.what} big={usdCents(price)} unit="a month" label="The charge"
        lines={[{ icon: "event", label: "Charged first", value: "Prorated by Stripe", note: "For the days left in this billing period. The business owner sees the exact amount." },
          { icon: "receipt_long", label: "Then", value: `${usdCents(price)} a month on each bill` }]}
        stamp="Nothing is charged until the business owner confirms" />
      <Approvals>
        <ApprovalSlot name="Owner or partner" note={approve ? "Approves now" : "Declines now"} state={approve ? "yours" : "no"} />
        <ApprovalSlot name="Business owner" note="Confirms the exact charge" state="waiting" alt />
      </Approvals>
    </ConfirmPopup>
  );
}
