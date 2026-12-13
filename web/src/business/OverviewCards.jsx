// One business's Overview: the server's readiness ladder, the go live checklist, plan, usage, numbers and alerts
// (BIZ-11, BIZ-12 phase 1). Each card reads one part of business_detail (detail.ts) and is left out when an older
// server doesn't send it, or says "not available" when the server couldn't read it.
import { useState } from "react";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { navigate } from "../router";
import { formatDateTime } from "../ownerFormat";
import { humanize } from "../copy/labels";
import { RUNG_LABELS } from "./readiness";
import { GROUPS, goLiveRows, goLiveSummary } from "./goLiveReadiness";
import { ActionConfirm } from "../ui/ConfirmPopup";
import { Button } from "@/components/ui/button";
import { Card as KitCard, CardAction, CardContent, CardDescription, CardHeader } from "@/components/ui/card";
import { BodyState, CheckRow, H2, Section } from "./kit";
import { Progress } from "@/components/ui/progress";
import { formatPhone } from "../lib/format.js";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";

// a kit card's title as the section's heading: one H2 for every section (business/kit.jsx, ARC-7)
export { H2 };

const NOT_AVAILABLE = "This didn't load. Reload the page to try again. If it keeps happening, check Platform operations.";

// The one "Go live readiness" panel (admin dashboard review, 30 Nov 2026): the readiness ladder and the go live
// checklist as one list in three groups, with progress. Every row is the server's answer (goLiveReadiness.js).
export function GoLiveReadinessCard({ readiness, activation }) {
  const ladder = readiness?.available ? readiness.report : null;
  const list = activation?.available && !activation.notAllowed ? activation.report : null;
  const g = goLiveRows(ladder, list);
  if (!g) {
    if (!readiness && (!activation || activation.notAllowed)) return null;
    return <Section flush title="Go live readiness"><BodyState state="error" title="Go live readiness didn't load" detail={NOT_AVAILABLE} /></Section>;
  }
  const pct = g.total ? Math.round((100 * g.done) / g.total) : 0;
  // no checklist (no businesses.manage, or an older server): the ladder alone is only part of the list (CodeAnt on #804)
  const partial = !list;
  // an activation read that failed (not withheld): said as not loaded, never as checks hidden from this admin
  const failed = Boolean(activation) && activation.available === false && activation.notAllowed !== true;
  return (
    <KitCard className="tw:border-0 tw:shadow-none tw:py-0" aria-labelledby="bd-golive-title">
      {/* the end padding keeps the count clear of the dialog's close button */}
      <CardHeader className="tw:px-0 tw:pe-12">
        <H2 id="bd-golive-title">Go live readiness</H2>
        <CardDescription><p className="tw:m-0">{failed ? "The rest of the go live checks didn't load. Refresh to try again." : partial ? "Some go live checks aren't shown to you, so this isn't the full list." : goLiveSummary(g)}{g.state ? ` Setup stage: ${RUNG_LABELS[g.state] ?? humanize(g.state)}.` : ""}</p></CardDescription>
        <CardAction className="tw:text-sm"><strong>{partial ? `${g.done} of the ${g.total} shown done` : `${g.done} of ${g.total} done`}</strong></CardAction>
      </CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-5 tw:px-0">
        {!partial && <Progress value={pct} aria-label="Go live checks done" aria-valuetext={`${g.done} of ${g.total} done`} />}
        <div className="tw:grid tw:gap-5 tw:md:grid-cols-3">
          {GROUPS.map(([key, label]) => {
            const rows = g.rows.filter((r) => r.group === key);
            if (!rows.length) return null;
            return (
              <div key={key} className="tw:flex tw:min-w-0 tw:flex-col tw:gap-3">
                <h3 className="tw:m-0 tw:flex tw:justify-between tw:gap-2 tw:text-sm tw:font-semibold">{label} <span className="tw:font-normal tw:text-muted-foreground">{rows.filter((r) => r.ok).length} of {rows.length}</span></h3>
                <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-3 tw:p-0">
                  {rows.map((r) => <CheckRow key={r.key} ok={r.ok} notNeeded={r.notNeeded} pending title={r.title} detail={r.detail} />)}
                </ul>
              </div>
            );
          })}
        </div>
        <p className="tw:m-0 tw:border-t tw:pt-4 tw:text-sm tw:text-muted-foreground">
          Last test call: {partial ? "not shown to you" : activation?.lastTest ? `${activation.lastTest.ok ? "passed" : "failed"} ${formatDateTime(activation.lastTest.created_at)}` : "none yet"}.
          {" "}The voice connection is ticked once the first call connection is recorded.
        </p>
      </CardContent>
    </KitCard>
  );
}

const money = (cents) => (typeof cents === "number" ? `$${(cents / 100).toFixed(2)}` : null);

// The business's own Zella Voice numbers, in the kit's section card (Overview and Phone & integrations). fallback: on the
// Phone & integrations tab, the fallback number ("Not set" when empty) is the card's last row. A read that failed says
// so, never "no number" (UX-1).
export function NumbersCard({ numbers, title = "Phone numbers", canAssign, businessId, fallback }) {
  if (!numbers) return null;
  const fallbackRow = fallback !== undefined && (
    <li className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:py-3 tw:first:pt-0 tw:last:pb-0">
      <span className="tw:min-w-0"><span className="tw:block tw:font-medium tw:text-foreground">Fallback number</span>
        <span className="tw:block tw:text-sm tw:text-muted-foreground">Where calls go when the AI receptionist can't take them</span></span>
      <span className={fallback ? "tw:tabular-nums" : "tw:text-muted-foreground"}>{fallback ? formatPhone(fallback) || fallback : "Not set"}</span>
    </li>
  );
  if (!numbers.available) {
    return (
      <Section flush title={title}>
        <BodyState state="error" title="Phone numbers didn't load" detail={NOT_AVAILABLE} />
        {fallbackRow && <ul className="tw:m-0 tw:list-none tw:border-t tw:px-6 tw:py-3">{fallbackRow}</ul>}
      </Section>
    );
  }
  return (
    <Section title={title} description="Numbers Zella Voice assigned to this business."
      action={canAssign && <Button type="button" variant="outline" size="sm" onClick={() => navigate(`/ai-phone/numbers?assign=${businessId}`)}>Assign a number</Button>}>
      <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:divide-y tw:p-0 tw:text-sm">
        {numbers.rows.map((n) => (
          <li key={n.id} className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:py-3 tw:first:pt-0 tw:last:pb-0">
            <span className="tw:min-w-0"><span className="tw:block tw:font-medium tw:tabular-nums tw:text-foreground">{formatPhone(n.e164) || n.e164}</span>
              <span className="tw:block tw:text-muted-foreground">{n.label || "No label"}</span></span>
            <StatusBadge tone={n.status === "active" ? "success" : "neutral"}>{humanize(n.status) || "Not known"}</StatusBadge>
          </li>
        ))}
        {!numbers.rows.length && <li className="tw:py-3 tw:text-muted-foreground tw:first:pt-0">No number assigned yet.</li>}
        {fallbackRow}
      </ul>
    </Section>
  );
}

// a saved alert severity as its badge tone: info is never shown as a warning (CodeAnt on #804)
const ALERT_TONE = { urgent: "danger", warning: "warning", info: "neutral" };

// Open alerts on the Overview, in the kit's card (owner-approved mock-up): the same rows and words as before.
export function AlertsCard({ alerts }) {
  if (!alerts) return null;
  return (
    <KitCard>
      <CardHeader>
        <H2>Open alerts</H2>
        <CardDescription>{!alerts.available ? "Not available" : alerts.count ? `${alerts.count} not resolved.` : "Nothing needs attention."}</CardDescription>
        <CardAction><Button type="button" variant="outline" size="sm" onClick={() => navigate("/operations")}>Platform operations</Button></CardAction>
      </CardHeader>
      <CardContent className="tw:text-sm">
        {!alerts.available ? <p role="alert" className="tw:m-0 tw:text-muted-foreground">{NOT_AVAILABLE}</p>
          : alerts.rows.length ? (
            <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-3 tw:p-0">
              {alerts.rows.map((a) => (
                <li key={a.id} className="tw:flex tw:flex-col tw:gap-1">
                  <strong className="tw:font-medium tw:text-foreground">{a.title}</strong>
                  <span className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:text-muted-foreground">
                    <StatusBadge tone={ALERT_TONE[a.severity] ?? "neutral"}>{humanize(a.severity)}</StatusBadge>
                    {formatDateTime(a.last_seen_at)}{a.occurrences > 1 ? `, ${a.occurrences} times` : ""}
                  </span>
                </li>
              ))}
            </ul>
          ) : <p className="tw:m-0 tw:text-muted-foreground">No open alerts for this business.</p>}
      </CardContent>
    </KitCard>
  );
}

// CFG-22: grant one add on pack with a reason (billing.manage). The grant runs as the admin; one key per dialog means a
// double click grants once. Not charged.
export function GrantPack({ businessId, onGranted }) {
  const [open, setOpen] = useState(false);
  const [packs, setPacks] = useState(null);
  const [packsError, setPacksError] = useState("");
  const [code, setCode] = useState("");
  const [key, setKey] = useState("");
  const [done, setDone] = useState("");
  async function start() {
    setKey(crypto.randomUUID());
    setOpen(true);
    if (!packs) await loadPacks();
  }
  // a failed or malformed answer is an error to retry, never an empty catalog
  async function loadPacks() {
    setPacksError("");
    try {
      const r = await callOwnerFunction("business_pack_catalog");
      if (!Array.isArray(r?.packs)) throw new Error("bad answer");
      setPacks(r.packs);
    } catch {
      setPacksError("The packs couldn't be loaded.");
    }
  }
  return (
    <>
      {done && <span className="tw:text-sm tw:text-muted-foreground" role="status">{done}</span>}
      <Button type="button" variant="outline" size="sm" onClick={start}>Grant a pack</Button>
      {open && (
        <ActionConfirm title="Grant a pack?" body="The pack's allowance is added to this period's balances. It isn't charged." button="Grant pack"
          reason={{ min: 5, max: 500 }} ready={Boolean(code)}
          onRun={(reason) => callOwnerFunction("business_pack_grant", { businessId, packCode: code, reason, idempotencyKey: key })}
          onDone={(r) => { setOpen(false); setDone(r?.result === "duplicate" ? "That pack was already granted." : "Pack granted."); onGranted?.(); }}
          onClose={() => setOpen(false)}>
          <label className="owner-field">
            <span>Pack</span>
            <select value={code} onChange={(e) => setCode(e.target.value)}>
              <option value="">{packs ? (packs.length ? "Choose a pack" : "No packs are on sale") : packsError ? "Packs not loaded" : "Loading packs…"}</option>
              {(packs ?? []).map((p) => <option key={p.code} value={p.code}>{p.quantity.toLocaleString()} {humanize(p.resource).toLowerCase()} (list price {money(p.price_cents)})</option>)}
            </select>
          </label>
          {packsError && <div className="owner-form-error" role="alert">{packsError} <button type="button" className="owner-link-button" onClick={loadPacks}>Try again</button></div>}
        </ActionConfirm>
      )}
    </>
  );
}
