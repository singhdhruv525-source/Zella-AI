// A business's Billing tab, paid extra locations and numbers (owner decisions AA1, AA3, AA24; docs/PAYMENTS_ARCHITECTURE.md
// §6.6a; sql/zella_location_number_billing.sql). The server decides everything (NN-6): who may decide comes from its
// own answer (can_decide, own_request), and every decision is checked again there (zella_location_request_decide,
// zella_extra_line_decide: the owner or the partner, never the asker, two step sign in, a reason). The admin reads have
// no payment steps after approval and no lines on the bill, so those parts say "Not built yet" instead of guessing.
import { useState } from "react";
import { Card, Empty } from "./shared";
import { DataTable, ErrorNote, Pill, friendlyError, rpc, useLoad, whenText } from "../admin/adminOps";
import { ConfirmPopup } from "../ui/ConfirmPopup";
import { ApprovalSlot, Approvals, Receipt } from "../ui/PopupParts";
import { humanize } from "../copy/labels";
import { supabase } from "../supabase";
import {
  NOT_BUILT, PAYMENTS_OFF, canDecide, decisionRefusal, numberRequestView, requestView, usdCents, whoMayAct, zonedText,
} from "../lib/extraLines.js";

const missing = (e) => /could not find the function|PGRST202|does not exist|needs the latest/i.test(String(e ?? ""));
const refusedCode = (e) => /NOT_ALLOWED|APPROVER_REQUIRED/.test(String(e ?? ""));
// the decision keeps the server's own code, so its refusal can be said in words (decisionRefusal)
async function decide(name, args) {
  const { data, error } = await supabase.rpc(name, args);
  if (error) throw new Error(error.message ?? "That didn't work.");
  return data;
}

// The monthly lines: the plan from its saved plan; the extra lines and the total need an admin read that isn't built.
export function MonthlyLines({ plan }) {
  const live = useLoad(() => rpc("zella_payments_live"), []);
  const p = plan?.available ? plan.plan : null;
  return (
    <Card title="On each monthly bill" description="The plan, each extra location and extra number with its quantity and price, and the monthly total.">
      {live.data === false && <p className="op-muted">{PAYMENTS_OFF}</p>}
      <dl className="op-facts">
        <div><dt>Plan</dt><dd>{!p ? "No plan saved yet" : plan.pricesShown ? `${humanize(p.tier)}, ${usdCents(p.price_cents)} ${p.billing_interval === "yearly" ? "a year" : "a month"}` : `${humanize(p.tier)}, price shown to admins who can see billing`}</dd></div>
        <div><dt>Extra locations</dt><dd className="op-muted">{NOT_BUILT}: the server has no admin read of the lines on the bill</dd></div>
        <div><dt>Extra numbers</dt><dd className="op-muted">{NOT_BUILT}: the server has no admin read of the lines on the bill</dd></div>
        <div><dt>Monthly total</dt><dd className="op-muted">{NOT_BUILT}. The business owner sees it in Billing settings.</dd></div>
      </dl>
    </Card>
  );
}

// businessId null (Admin, Payments): every business's requests waiting for a decision, which the server answers to the
// owner and the partner only; their later states need an admin read across businesses that isn't built.
export function BillingExtras({ businessId = null, zone = null, onOpenBusiness, bare = false }) {
  const live = useLoad(() => rpc("zella_payments_live"), []);
  const locs = useLoad(() => rpc("zella_location_requests", { p_business: businessId }), [businessId]);
  // answered to the owner and the partner only; anyone else is refused, and is told who decides
  const nums = useLoad(() => rpc("zella_extra_lines_requested", { p_limit: 200 }), []);
  const [deciding, setDeciding] = useState(null);
  const paymentsLive = typeof live.data === "boolean" ? live.data : null;
  const locRows = Array.isArray(locs.data?.items)
    ? locs.data.items.map((r) => ({ key: `l:${r.id}`, kind: "location", raw: r, view: requestView(r, { paymentsLive }), at: r.created_at })) : [];
  const numRows = Array.isArray(nums.data?.items)
    ? nums.data.items.filter((x) => !businessId || x.business_id === businessId).map((x) => ({ key: `n:${x.line_id}`, kind: "number", raw: { ...x, status: "requested" }, view: numberRequestView(x), at: x.requested_at })) : [];
  const rows = [...numRows, ...locRows].sort((a, b) => String(b.at ?? "").localeCompare(String(a.at ?? "")));
  const date = (v) => zonedText(v, zone) || whenText(v, "Not available");
  const locsMissing = missing(locs.error) || missing(locs.errorCode);
  const all = !businessId;
  const body = (
    <>
      {paymentsLive === false && <p className="op-muted">{PAYMENTS_OFF} An approval is recorded as a dry run and adds nothing.</p>}
      {locsMissing ? <Empty>Paid extras appear here once the locations update is on this database.</Empty> : all && refusedCode(locs.error) ? null : <>
        <ErrorNote error={locs.error} onRetry={locs.reload} />
        <DataTable loading={locs.loading && !locs.data} error={locs.error && !locs.data} rows={rows} rowKey={(r) => r.key} cards
          empty="No paid extras. A request for an extra location or number appears here."
          onRow={all && onOpenBusiness ? (r) => onOpenBusiness(r.raw.business_id) : undefined}
          columns={[
            ...(all ? [["Business", (r) => r.raw.business_name ?? r.raw.business ?? "Not available"]] : []),
            ["What", (r) => r.view.what],
            ["Price", (r) => r.view.price, "op-num"],
            ["Status", (r) => <Pill tone={r.view.tone}>{r.view.label}</Pill>],
            ["What happens next", (r) => r.view.next],
            ["Asked", (r) => date(r.at)],
            ["Decision", (r) => (canDecide(r.raw) && r.raw.status === "requested"
              ? <span className="ic-actions">
                  <button type="button" className="owner-secondary-button op-small" onClick={() => setDeciding({ row: r, approve: false })}>Decline</button>
                  <button type="button" className="owner-primary-button op-small" onClick={() => setDeciding({ row: r, approve: true })}>Approve</button>
                </span>
              : <span className="op-muted">{whoMayAct(r.raw)}</span>), "col-actions"],
          ]} />
      </>}
      {all && refusedCode(locs.error) && <p className="op-muted op-gap-top">Requests waiting for a decision are shown only to the owner and the partner.</p>}
      {refusedCode(nums.error) && <p className="op-muted op-gap-top">Extra numbers waiting for a decision are shown only to the owner and the partner.</p>}
      {nums.error && !refusedCode(nums.error) && !missing(nums.error) && <ErrorNote error={`Extra numbers didn't load. ${nums.error}`} onRetry={nums.reload} />}
      <p className="op-muted op-gap-top">{all
        ? `Waiting for payment, Expired, nothing added, and the other states after approval: ${NOT_BUILT.toLowerCase()} across businesses. The server answers only requests waiting for a decision here; each business's page shows its own.`
        : `After approval, the payment steps (waiting for the business owner to confirm, waiting for payment, failed with the bank's reason) are shown to the business owner in Billing settings. Here they are ${NOT_BUILT.toLowerCase()}: the server has no admin read for them.`}</p>
      {deciding && <Decide row={deciding.row} approve={deciding.approve} paymentsLive={paymentsLive} onClose={() => setDeciding(null)}
        onDone={() => { setDeciding(null); locs.reload(); nums.reload(); }} />}
    </>
  );
  if (bare) return body;
  // the business page's own card markup (shared.jsx Card), across the grid like Go live readiness (op-wide): the table is wide
  return (
    <section className="owner-panel op-card op-wide">
      <div className="owner-panel-heading"><div><h2>Paid extra locations and numbers</h2>
        <p>Asked for, approved and added. The owner or the partner decides; then the business owner confirms the exact charge and pays it.</p></div></div>
      <div className="op-card-body">{body}</div>
    </section>
  );
}

// The approve or decline pop-up: the receipt card, the two approval slots and what happens, with a reason for the audit log.
function Decide({ row, approve, paymentsLive, onClose, onDone }) {
  const v = row.view;
  const price = row.raw.price_cents;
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
      onConfirm={({ reason }) => (row.kind === "location"
        ? decide("zella_location_request_decide", { p_request: row.raw.id, p_approve: approve, p_reason: reason })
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
