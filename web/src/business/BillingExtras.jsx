// Paid extra locations and numbers on Admin, Payments, and the approve or decline pop-up the Billing tab shares (owner decisions AA1, AA3, AA24; docs/PAYMENTS_ARCHITECTURE.md
// §6.6a; sql/zella_billing_admin_reads.sql). The server decides everything (NN-6): the states, the amounts, the monthly
// total and who may decide (can_decide) come from its reads, and every decision is checked again there
// (zella_location_request_decide, zella_extra_line_decide: the owner or the partner, never the asker, two step sign in,
// a reason).
import { useState } from "react";
import { Empty } from "./shared";
import { DataTable, ErrorNote, Filters, Pager, Pill, Select, friendlyError, rpc, useLoad, whenText } from "../admin/adminOps";
import { ConfirmPopup } from "../ui/ConfirmPopup";
import { ApprovalSlot, Approvals, Receipt } from "../ui/PopupParts";
import { supabase } from "../supabase";
import {
  PAYMENTS_OFF, PAYMENT_STATES, canDecide, decisionRefusal, numberRequestView, paymentItemView, requestView, usdCents, whoMayAct,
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
      {missing(locs.error) ? <Empty>{NOT_ON_DB}</Empty> : approverOnly ? <p className="op-muted">Requests waiting for a decision are shown only to the two Zella Voice owners.</p> : <>
        <ErrorNote error={locs.error} onRetry={locs.reload} />
        <ExtrasTable rows={rows} loading={locs.loading && !locs.data} error={Boolean(locs.error) && !locs.data} withBusiness onOpenBusiness={onOpenBusiness}
          date={(v) => whenText(v, "Not available")} empty="Nothing waiting for a decision." onDecide={setDeciding} />
      </>}
      {!approverOnly && refusedCode(nums.error) && <p className="op-muted op-gap-top">Extra numbers waiting for a decision are shown only to the two Zella Voice owners.</p>}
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
export function Decide({ row, approve, paymentsLive, onClose, onDone }) {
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
        <ApprovalSlot name="Either Zella Voice owner" note={approve ? "Approves now" : "Declines now"} state={approve ? "yours" : "no"} />
        <ApprovalSlot name="Business owner" note="Confirms the exact charge" state="waiting" alt />
      </Approvals>
    </ConfirmPopup>
  );
}
