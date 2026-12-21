// Plans and offers, the offers half (UI Kit; owner, 20 Dec 2026): Offers (cards, a new offer, an opened offer),
// Automation (the offer rules with their runs, monitoring folded in) and Reports. Every offer waits for an approver
// (sql/zella_offer_approval_always.sql). Reads and changes are the database's own functions (zella_offer_save,
// zella_offer_transition, zella_offer_rules_list, zella_offer_rule_save, zella_offer_retry, zella_offer_monitor,
// zella_offer_report) and the edge action offers_page; the words come from admin/offersDesk.js and admin/plans.js.
import { useCallback, useEffect, useRef, useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Switch } from "@/components/ui/switch";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { addLeaveGuard } from "../../router";
import { decimalText, moneyText } from "../../lib/money.js";
import { dayRangeOf, pickedRange, viewerZone } from "../../lib/time";
import { useZoneDay } from "../../lib/useZoneDay";
import { useZones } from "../../lib/useZones";
import { latestOnly } from "../../lib/latest";
import { formatDateTime } from "../../ownerFormat";
import { OfferTop } from "../OffersDesk.jsx";
import { OfferDetail, OfferEditor } from "../../OffersPage.jsx";
import {
  WHO, ZONES, blankNewOffer, claimsBar, codeCheck, copyStart, generateCode, newOfferErrors, newOfferPayload, offerFromDetail, offerValue, stateAction, stateWord, whenText,
} from "../offersDesk.js";
import { offerCountText, offerCountsFrom, readOfferRules } from "../plans.js";
import { ruleRow, ruleValueError } from "./plansKit.js";
import { Chips, H2, Stat } from "./parts.jsx";
import { TAP, callOwnerFunction, refusal, rpc } from "./io.js";
import { EmptyValue } from "../adminOps.jsx";

const TONE = { active: "success", paused: "warning", pending_approval: "warning", scheduled: "info", draft: "neutral", expired: "neutral", archived: "neutral" };
const FILTERS = [["all", "All"], ["active", "Live"], ["scheduled", "Scheduled"], ["pending_approval", "Waiting for approval"], ["draft", "Draft"], ["paused", "Paused"], ["expired", "Ended"]];

// ---------------------------------------------------------------- Offers
export function OffersTab({ list, listState, stale = false, payments, isOwner, canManage, me, onReload, onOpenBusiness, openId, onOpen, newOpen, onNew, views, onView, loading }) {
  const [filter, setFilter] = useState("all");
  const [said, setSaid] = useState("");
  const [copyFrom, setCopyFrom] = useState(null);
  const offers = list?.offers ?? [];
  const codes = offers.map((o) => o.code).filter(Boolean);
  const counts = list?.totals ? offerCountsFrom(list.totals) : null;
  // keyboard focus goes back to the card an offer was opened from (or the first card) on Back
  const backTo = useRef(null);
  useEffect(() => {
    if (openId || newOpen || !backTo.current) return;
    const card = [...document.querySelectorAll("[data-offer-open]")].find((el) => el.getAttribute("data-offer-open") === backTo.current);
    (card ?? document.querySelector("[data-offer-open]"))?.focus();
    backTo.current = null;
  });
  // A new offer stays mounted (hidden) while an offer is open, and the page keeps this tab mounted while another tab
  // shows, so what was typed is still there on return (leaving the page still asks first: addLeaveGuard).
  const draft = newOpen && isOwner ? (
    <div hidden={Boolean(openId)}>
      <NewOfferForm taken={codes} start={copyFrom} onCancel={() => { setCopyFrom(null); onNew(false); }}
        onDone={(id, msg) => { setCopyFrom(null); setSaid(msg); onNew(false); onReload(); onOpen(id); }} />
    </div>
  ) : null;
  if (openId) {
    return (
      <>
        {draft}
        <OpenedOffer id={openId} listed={offers.find((o) => o.id === openId) ?? null} caps={list?.capabilities ?? null} isOwner={isOwner} canManage={canManage} me={me} payments={payments}
          said={said} onBack={() => { setSaid(""); backTo.current = openId; onOpen(null); }} onChanged={onReload} onOpenBusiness={onOpenBusiness}
          // Copy as new never replaces a new offer that is still open
          onCopy={(o) => (draft ? setSaid("Finish or cancel the new offer you started first. Nothing was changed.") : (setCopyFrom(copyStart(o)), onOpen(null), onNew(true)))} />
      </>
    );
  }
  if (draft) return draft;
  const shown = filter === "all" ? offers : offers.filter((o) => o.status === filter);
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      {said && <Alert><Icon name="check_circle" size="sm" /><AlertDescription role="status">{said}</AlertDescription></Alert>}
      <Alert><Icon name="info" size="sm" /><AlertTitle>Every offer waits for an approver</AlertTitle>
        <AlertDescription>{payments === "on" ? "Payments are on. A claim comes off the plan fee only once a charge carries it." : payments === "off" ? "Payments are off. Claims are recorded, but no offer is taken off any charge yet." : "Whether payments are on isn't shown. Claims are recorded, but no offer is taken off any charge yet."}</AlertDescription></Alert>
      {!isOwner && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Only a Zella Voice owner can create, approve or change offers. You can see them here.</p>}
      {stale && <StateView state="stale" detail="The offers didn't refresh. Showing what loaded before." onRetry={onReload} />}
      {listState === "ready" && offers.length > 0 && (
        <Chips label="Show" value={filter} onChange={setFilter}
          chips={FILTERS.map(([k, label]) => ({ key: k, label, count: counts ? (k === "all" ? Number(counts.all) : Number(counts[k] ?? 0)) : null }))} />
      )}
      {listState !== "ready" ? <StateView state={listState} title={listState === "empty" ? "Offers aren't on this server yet" : undefined} onRetry={onReload} />
        : !offers.length ? (
          <Card><CardContent className="tw:flex tw:flex-col tw:items-center tw:gap-2 tw:py-10 tw:text-center">
            <Icon name="sell" />
            <div className="tw:font-semibold">No offers yet</div>
            <p className="tw:m-0 tw:max-w-md tw:text-sm tw:text-muted-foreground">An offer gives businesses money off their plan fee, with a code or claimed in their dashboard. Every offer is approved before it runs.</p>
            {isOwner && <Button className={TAP} onClick={() => onNew(true)}><Icon name="add" size="sm" /> New offer</Button>}
          </CardContent></Card>
        ) : !shown.length ? <StateView state="empty" title="No offer in this group" /> : (
          <div className="tw:grid tw:gap-3 tw:md:grid-cols-2">
            {shown.map((o) => {
              const v = offerValue(o);
              const bar = claimsBar(o);
              return (
                <Card key={o.id} className="tw:gap-3">
                  <CardHeader>
                    <H2>{o.name}</H2>
                    <CardDescription>{whenText(o)}</CardDescription>
                    <CardAction><StatusBadge tone={TONE[o.status] ?? "neutral"}>{stateWord(o.status)}</StatusBadge></CardAction>
                  </CardHeader>
                  <CardContent className="tw:flex tw:flex-col tw:gap-2">
                    <div><span className="tw:text-lg tw:font-semibold">{v.big}</span> <span className="tw:text-sm tw:text-muted-foreground">{v.on}</span></div>
                    <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:text-sm">
                      {o.code && <code className="tw:rounded tw:bg-muted tw:px-2 tw:py-1">{o.code}</code>}
                      <span className="tw:text-muted-foreground">{bar.text}</span>
                    </div>
                    <div><Button variant="outline" size="sm" className={TAP} data-offer-open={o.id} onClick={() => onOpen(o.id)} aria-label={`Open ${o.name}`}>Open</Button></div>
                  </CardContent>
                </Card>
              );
            })}
          </div>
        )}
      {listState === "ready" && offers.length > 0 && (
        <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:text-sm tw:text-muted-foreground">
          <span>{offerCountText(offers, { total: list.total, waiting: list.totals?.pending_approval, from: list.from })}</span>
          {views && (
            <span className="tw:flex tw:gap-2">
              <Button variant="outline" size="sm" className={TAP} disabled={loading || views.previous === null} onClick={() => onView(views.previous)}>Previous</Button>
              <Button variant="outline" size="sm" className={TAP} disabled={loading || views.next === null} onClick={() => onView(views.next)}>Next</Button>
            </span>
          )}
        </div>
      )}
    </div>
  );
}

// An opened offer: its action and claims (OfferTop) and its full detail (OfferDetail), today's reviewed parts inside the
// kit page; read by id when the list doesn't hold it.
function OpenedOffer({ id, listed, caps = null, isOwner, canManage, me, payments, said, onBack, onChanged, onOpenBusiness, onCopy }) {
  const [byId, setById] = useState(null);
  const [error, setError] = useState("");
  const [tick, setTick] = useState(0);
  const [detailTick, setDetailTick] = useState(0);
  const [claimsTick, setClaimsTick] = useState(0);
  const [editing, setEditing] = useState(false);
  const [lookups, setLookups] = useState({ businesses: [], industries: [] });
  const head = useRef(null);
  useEffect(() => { head.current?.focus(); }, []);
  useEffect(() => {
    let live = true;
    callOwnerFunction("dashboard_data").then((d) => live && setLookups({
      businesses: (d.businesses ?? []).map((b) => ({ id: b.id, name: b.name })).sort((a, b) => a.name.localeCompare(b.name)),
      industries: (d.industries ?? []).map((i) => ({ id: i.id, name: i.name })),
    })).catch(() => {});
    return () => { live = false; };
  }, []);
  const isListed = Boolean(listed);
  const reads = useRef(0);
  useEffect(() => {
    // read by id on its own, so a failed or loading list doesn't stop it; only the newest read is kept, and a failed
    // refresh keeps the offer it had
    if (isListed) return undefined;
    const mine = ++reads.current;
    rpc("zella_offer_detail", { p_id: id }).then((d) => {
      if (mine !== reads.current) return;
      const o = offerFromDetail(d);
      if (o) { setById(o); setError(""); } else setError("This offer didn't load.");
    }).catch((e) => { if (mine === reads.current) setError(refusal(e)); });
    return () => { reads.current += 1; };
  }, [id, isListed, tick]);
  const offer = listed ?? byId;
  const v = offer ? offerValue(offer) : null;
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2">
        <div>
          <h2 ref={head} tabIndex={-1} className="tw:m-0 tw:text-xl tw:font-semibold">{offer?.name ?? "Offer"}</h2>
          {v && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{`${v.big} ${v.on}`.trim()}</p>}
        </div>
        <Button variant="outline" className={TAP} onClick={onBack}><Icon name="arrow_back" size="sm" /> All offers</Button>
      </div>
      {said && <Alert><Icon name="check_circle" size="sm" /><AlertDescription role="status">{said}</AlertDescription></Alert>}
      {!offer ? (error ? <StateView state="error" title="This offer isn't available" detail={`${error} Nothing was changed.`} onRetry={() => setTick((t) => t + 1)} /> : <StateView state="loading" />) : (
        <Card><CardContent className="tw:flex tw:flex-col tw:gap-4">
          <OfferTop key={offer.id} row={offer} me={me} isOwner={isOwner} canManage={canManage} payments={payments} refresh={claimsTick}
            onChanged={() => { onChanged(); setDetailTick((n) => n + 1); setTick((n) => n + 1); }} onCopy={onCopy} />
          <OfferDetail key={`d-${offer.id}`} offerId={offer.id} me={me} isOwner={isOwner} canManageBilling={canManage} lookups={lookups} onBack={null}
            refresh={detailTick} heroAction={stateAction(offer, { isOwner, canManage })?.action ?? ""} onEdit={() => setEditing(true)}
            onChanged={() => { onChanged(); setClaimsTick((n) => n + 1); setTick((n) => n + 1); }} onOpenBusiness={onOpenBusiness} />
        </CardContent></Card>
      )}
      {/* the editor needs the offers list's capabilities to say which offer types work; until they load it waits */}
      {editing && isOwner && (caps ? (
        <OfferEditor offerId={id} caps={caps} lookups={lookups} onClose={() => setEditing(false)}
          onSaved={() => { setEditing(false); onChanged(); setDetailTick((n) => n + 1); setTick((n) => n + 1); }} />
      ) : (
        <Alert><AlertDescription role="status">
          This offer opens for editing once the offers list loads, since it says which kinds of offer work today. Nothing was changed.
          <span className="tw:flex tw:gap-2"><Button className={TAP} variant="outline" onClick={onChanged}>Try again</Button>
            <Button className={TAP} variant="ghost" onClick={() => setEditing(false)}>Cancel</Button></span>
        </AlertDescription></Alert>
      ))}
    </div>
  );
}

// A new offer (owner only): saved as a draft, then sent for approval if asked. Every amount starts blank (BIZ-7).
function NewOfferForm({ taken, start, onCancel, onDone }) {
  const [f, setF] = useState(() => ({ ...blankNewOffer(), ...(start ?? {}) }));
  const [tried, setTried] = useState(false);
  const [codeMsg, setCodeMsg] = useState({ ok: null, msg: "" });
  const [busy, setBusy] = useState("");
  const [error, setError] = useState("");
  const set = (patch) => setF((cur) => ({ ...cur, ...patch }));
  const errs = newOfferErrors(f, taken);
  const dirty = useRef(false);
  useEffect(() => { dirty.current = JSON.stringify(f) !== JSON.stringify({ ...blankNewOffer(), ...(start ?? {}) }); });
  useEffect(() => addLeaveGuard(() => dirty.current), []);
  const check = (text = f.code) => { const c = codeCheck(text, taken); set({ code: c.code, codeOk: c.ok ? c.code : "" }); setCodeMsg({ ok: c.ok, msg: c.msg }); };
  const cancel = () => { if (dirty.current && !window.confirm("Leave this new offer? What you typed is lost.")) return; dirty.current = false; onCancel(); };
  const bad = (k) => tried && ({ name: !f.name.trim(), amount: errs.some((e) => /percent|dollar/.test(e)), months: errs.includes("how many months"),
    per: errs.includes("uses per business"), who: !f.who, total: errs.some((e) => /total/.test(e)), end: errs.some((e) => /end date/.test(e)), code: errs.includes("a checked code") })[k];
  async function save(submit) {
    setTried(true);
    if (errs.length) return;
    setBusy(submit ? "submit" : "draft"); setError("");
    try {
      const id = await rpc("zella_offer_save", { p_id: null, p_data: newOfferPayload(f) });
      dirty.current = false;
      if (!submit) { onDone(id, "Saved as a draft. Nothing runs until you send it for approval."); return; }
      try {
        const r = await rpc("zella_offer_transition", { p_id: id, p_action: "submit", p_note: null });
        if (r && r.ok === false) { onDone(id, `Saved as a draft, not sent: ${(r.problems ?? []).join(" ")}`); return; }
        onDone(id, r?.status === "pending_approval" ? "Sent for approval. Another owner approves it before it can start." : "Sent. It starts at its start time.");
      } catch (e) {
        onDone(id, `Saved as a draft, but it wasn't sent for approval. ${refusal(e, { changed: true })}`);
      }
    } catch (e) {
      setError(refusal(e));
    } finally { setBusy(""); }
  }
  const field = (id, label, key, attrs = {}) => (
    <div className="tw:grid tw:gap-2">
      <Label htmlFor={id}>{label}</Label>
      <Input id={id} value={f[key]} onChange={(e) => set({ [key]: e.target.value })} aria-invalid={bad(key) || undefined} className={TAP} {...attrs} />
    </div>
  );
  return (
    <Card className="tw:max-w-[760px]">
      <CardHeader>
        <H2>New offer</H2>
        <CardDescription>Saved as a draft. It runs only after an approver says yes. Off the plan fee only, never the setup fee, usage, packs or add ons.</CardDescription>
        <CardAction><Button variant="ghost" className={TAP} onClick={cancel}>Cancel</Button></CardAction>
      </CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-4">
        {field("no-name", "Name", "name", { autoComplete: "off", maxLength: 120 })}
        <div className="tw:grid tw:gap-2">
          <div className={`${TAP} tw:flex tw:items-center tw:gap-2`}>
            <Checkbox id="no-coupon" checked={f.coupon} onCheckedChange={(v) => set({ coupon: v === true })} />
            <Label htmlFor="no-coupon" className="tw:font-normal">Businesses enter a code to use this offer</Label>
          </div>
          {f.coupon && (
            <>
              <div className="tw:flex tw:flex-wrap tw:gap-2">
                <Input aria-label="Code" value={f.code} maxLength={20} autoComplete="off" className={`${TAP} tw:w-56`} aria-invalid={bad("code") || undefined}
                  onChange={(e) => { set({ code: e.target.value.toUpperCase(), codeOk: "" }); setCodeMsg({ ok: null, msg: "" }); }} onBlur={() => f.code.trim() && check()} />
                <Button type="button" variant="outline" className={TAP} onClick={() => check(generateCode(Math.random, taken))}>Generate</Button>
                <Button type="button" variant="outline" className={TAP} onClick={() => check()}>Check</Button>
              </div>
              <span role="status" className={`tw:text-xs ${codeMsg.ok === true ? "tw:text-[var(--zella-success)]" : codeMsg.ok === false ? "tw:text-[var(--zella-danger)]" : "tw:text-muted-foreground"}`}>
                {codeMsg.msg || "Type a code or generate one. Codes ignore upper and lower case."}
              </span>
            </>
          )}
        </div>
        <div className="tw:grid tw:gap-2">
          <Label id="no-kind-label">Money off</Label>
          <RadioGroup aria-labelledby="no-kind-label" value={f.kind} onValueChange={(k) => set({ kind: k, amount: "" })} className="tw:flex tw:flex-wrap tw:gap-4">
            <div className={`${TAP} tw:flex tw:items-center tw:gap-2`}>
              <RadioGroupItem id="no-kind-percent" value="percent" />
              <Label htmlFor="no-kind-percent" className="tw:font-normal">A percent</Label>
            </div>
            <div className={`${TAP} tw:flex tw:items-center tw:gap-2`}>
              <RadioGroupItem id="no-kind-fixed" value="fixed" />
              <Label htmlFor="no-kind-fixed" className="tw:font-normal">A dollar amount</Label>
            </div>
          </RadioGroup>
        </div>
        <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2">
          {field("no-amount", f.kind === "percent" ? "Percent off" : "Dollars off each month", "amount", { inputMode: "decimal" })}
          {field("no-months", "For how many months", "months", { inputMode: "numeric" })}
          <div className="tw:grid tw:gap-2">
            <Label htmlFor="no-who">Who can use it</Label>
            <NativeSelect id="no-who" value={f.who} onChange={(e) => set({ who: e.target.value })} aria-invalid={bad("who") || undefined}>
              <NativeSelectOption value="">Choose</NativeSelectOption>
              {WHO.map(([k, label]) => <NativeSelectOption key={k} value={k}>{label}</NativeSelectOption>)}
            </NativeSelect>
          </div>
          <div className="tw:grid tw:gap-2">
            <Label htmlFor="no-zone">Time zone</Label>
            <NativeSelect id="no-zone" value={f.timezone} onChange={(e) => set({ timezone: e.target.value })}>
              {ZONES.map(([z, label]) => <NativeSelectOption key={z} value={z}>{label}</NativeSelectOption>)}
            </NativeSelect>
          </div>
          {field("no-start", "Starts", "start", { type: "date" })}
          {field("no-end", "Ends", "end", { type: "date" })}
          {field("no-per", "Uses per business", "per", { inputMode: "numeric" })}
          {field("no-total", "Most uses in total", "total", { inputMode: "numeric", placeholder: "Blank for no limit" })}
        </div>
        {tried && errs.length > 0 && <p role="alert" className="tw:m-0 tw:text-sm tw:text-[var(--zella-danger)]">Add {errs.join(", ")}.</p>}
        {error && <p role="alert" className="tw:m-0 tw:text-sm tw:text-[var(--zella-danger)]">{error}</p>}
        <div className="tw:flex tw:flex-wrap tw:gap-2">
          <Button className={TAP} disabled={Boolean(busy)} onClick={() => save(true)}>{busy === "submit" ? "Saving" : "Save and send for approval"}</Button>
          <Button variant="outline" className={TAP} disabled={Boolean(busy)} onClick={() => save(false)}>{busy === "draft" ? "Saving" : "Save draft"}</Button>
        </div>
      </CardContent>
    </Card>
  );
}

// ---------------------------------------------------------------- Automation
export function AutomationTab({ onChanged, onOpenOffer }) {
  const [data, setData] = useState(undefined);
  const [loadError, setLoadError] = useState("");
  const [runs, setRuns] = useState(undefined);
  const [edit, setEdit] = useState({});
  const [busy, setBusy] = useState("");
  const [msg, setMsg] = useState("");
  const [error, setError] = useState("");
  const load = useCallback(async () => {
    try { setData(readOfferRules(await rpc("zella_offer_rules_list"))); setLoadError(""); } catch (e) { setLoadError(refusal(e)); }
    try { setRuns(await rpc("zella_offer_monitor", { p_filter: "all", p_limit: 20 })); } catch { setRuns(null); }
  }, []);
  useEffect(() => { Promise.resolve().then(load); }, [load]);
  const isOwner = data?.is_owner === true;
  // the switch sends only on or off (withEdits false): the database keeps the saved settings, and numbers typed but not
  // saved stay typed; Save sends them
  async function save(row, enabled, withEdits = true) {
    const cfg = {};
    for (const fld of withEdits ? row.fields : []) {
      const typed = edit[row.key]?.[fld.key];
      if (typed === undefined) continue;
      const p = ruleValueError(typed);
      if (p) { setError(`${fld.label}: ${p}`); return; }
      cfg[fld.key] = Number(String(typed).trim());
    }
    setBusy(row.key); setError(""); setMsg("");
    try {
      await rpc("zella_offer_rule_save", { p_key: row.key, p_enabled: enabled, p_config: cfg });
      if (withEdits) setEdit((e) => ({ ...e, [row.key]: undefined }));
      setMsg(`${row.title}: saved.`);
      await load(); onChanged();
    } catch (e) { setError(refusal(e)); } finally { setBusy(""); }
  }
  async function runNow() {
    setBusy("run"); setError(""); setMsg("");
    try {
      const r = await rpc("zella_offer_retry");
      setMsg(r?.status === "skipped" ? "Another run was already in progress." : `Checked. ${r?.changed ?? 0} ${r?.changed === 1 ? "offer" : "offers"} changed, ${r?.lapsed ?? 0} unpaid ${r?.lapsed === 1 ? "claim" : "claims"} released.`);
      await load(); onChanged();
    } catch (e) { setError(refusal(e)); } finally { setBusy(""); }
  }
  if (data === undefined) return loadError ? <StateView state="error" title="Offer rules didn't load" detail={`${loadError}`} onRetry={load} /> : <StateView state="loading" />;
  const rows = (data.rules ?? []).map((r) => ruleRow(r, { isOwner }));
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Alert>
        <Icon name="schedule" size="sm" />
        <AlertTitle>{data.scheduler_on ? "The schedule runs every 5 minutes" : "The automatic schedule isn't on yet"}</AlertTitle>
        <AlertDescription>
          {data.scheduler_on ? `Last run ${data.last_run?.started_at ? formatDateTime(data.last_run.started_at) : "not yet"}.` : "Until it is, offers start and end when an admin presses Run now or changes an offer, or when someone tries to claim one after it ended."}
          <span className="tw:mt-2 tw:block"><Button variant="outline" size="sm" className={TAP} disabled={busy === "run"} onClick={runNow}>{busy === "run" ? "Running" : "Run now"}</Button></span>
        </AlertDescription>
      </Alert>
      {loadError && <StateView state="stale" detail={loadError} onRetry={load} />}
      {!isOwner && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Only a Zella Voice owner can change these rules.</p>}
      {msg && <p role="status" className="tw:m-0 tw:text-sm">{msg}</p>}
      {error && <p role="alert" className="tw:m-0 tw:text-sm tw:text-[var(--zella-danger)]">{error}</p>}
      {!rows.length ? <StateView state="empty" title="No offer settings found" detail="No offer settings found. Nothing was changed. Reload, and if this stays empty, report it." /> : (
        <Card className="tw:py-0"><CardContent className="tw:px-0">
          <Table>
            <TableHeader><TableRow><TableHead>Rule</TableHead><TableHead>Settings</TableHead><TableHead className="tw:text-right">On</TableHead></TableRow></TableHeader>
            <TableBody>{rows.map((r) => (
              <TableRow key={r.key}>
                <TableCell className="tw:whitespace-normal tw:align-top">
                  <div className="tw:font-medium">{r.title}</div>
                  <div className="tw:text-xs tw:text-muted-foreground">{r.text}</div>
                </TableCell>
                <TableCell className="tw:whitespace-normal tw:align-top">
                  {r.fields.length === 0 ? <EmptyValue label="No settings" /> : (
                    <div className="tw:flex tw:flex-wrap tw:items-end tw:gap-2">
                      {r.fields.map((fld) => (
                        <div key={fld.key} className="tw:grid tw:gap-1">
                          <Label htmlFor={`rule-${r.key}-${fld.key}`} className="tw:text-xs">{fld.label}</Label>
                          <Input id={`rule-${r.key}-${fld.key}`} inputMode="numeric" className={`${TAP} tw:w-28`} disabled={!r.canChange}
                            value={edit[r.key]?.[fld.key] ?? String(fld.value)} onChange={(e) => setEdit((cur) => ({ ...cur, [r.key]: { ...(cur[r.key] ?? {}), [fld.key]: e.target.value } }))} />
                        </div>
                      ))}
                      {r.canChange && edit[r.key] && <Button size="sm" className={TAP} disabled={busy === r.key} onClick={() => save(r, data.rules.find((x) => x.key === r.key)?.enabled === true)}>Save</Button>}
                    </div>
                  )}
                </TableCell>
                <TableCell className="tw:text-right tw:align-top">
                  {r.fixed || !r.canChange ? <StatusBadge tone={r.state[1]}>{r.state[0]}</StatusBadge> : (
                    <Switch aria-label={`${r.title} on`} checked={r.state[0] === "On"} disabled={busy === r.key} onCheckedChange={(on) => save(r, on, false)} />
                  )}
                </TableCell>
              </TableRow>))}</TableBody>
          </Table>
        </CardContent></Card>
      )}
      <Runs runs={runs} onOpenOffer={onOpenOffer} onRetry={load} />
    </div>
  );
}

function Runs({ runs, onOpenOffer, onRetry }) {
  return (
    <Card>
      <CardHeader><H2>Recent runs</H2><CardDescription>What the schedule did, and any offer that couldn't go live.</CardDescription></CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-3">
        {runs === undefined ? <StateView state="loading" rows={2} /> : runs === null ? <StateView state="error" title="Runs didn't load" onRetry={onRetry} /> : (
          <>
            {(runs.failures ?? []).length > 0 && (
              <Alert variant="destructive"><Icon name="error" size="sm" /><AlertTitle>Offers that couldn't go live</AlertTitle>
                <AlertDescription><ul className="tw:m-0 tw:pl-5">{runs.failures.map((x) => (
                  <li key={x.id}><Button variant="link" className="tw:h-auto tw:p-0" onClick={() => onOpenOffer(x.offer_id)}>{x.offer ?? "Offer"}</Button>: {(x.detail?.problems ?? [x.detail?.error]).filter(Boolean).join(" ")}</li>))}</ul></AlertDescription></Alert>
            )}
            {!(runs.runs ?? []).length ? <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">No runs yet.</p> : (
              <Table>
                <TableHeader><TableRow><TableHead>When</TableHead><TableHead>Started by</TableHead><TableHead>Result</TableHead><TableHead>Changed</TableHead></TableRow></TableHeader>
                <TableBody>{runs.runs.map((r) => (
                  <TableRow key={r.id}>
                    <TableCell>{formatDateTime(r.started_at)}</TableCell>
                    <TableCell>{r.trigger === "schedule" ? "Schedule" : r.started_by ?? "Admin"}</TableCell>
                    <TableCell><StatusBadge tone={r.status === "succeeded" ? "success" : r.status === "running" ? "info" : r.status === "skipped" ? "neutral" : "danger"}>{({ succeeded: "Finished", running: "Running", skipped: "Skipped", failed: "Failed" })[r.status] ?? String(r.status)}</StatusBadge></TableCell>
                    <TableCell className="tw:whitespace-normal">{r.processed ?? 0}{r.failures ? `, ${r.failures} failed` : ""}{r.error ? `. ${r.error}` : ""}</TableCell>
                  </TableRow>))}</TableBody>
              </Table>
            )}
            {(runs.rejections ?? []).length > 0 && (
              <div className="tw:text-sm"><div className="tw:font-medium">Refused claims, last 7 days</div>
                <ul className="tw:m-0 tw:pl-5">{runs.rejections.map((r) => <li key={r.reason}>{String(r.reason).replace(/_/g, " ")}: {r.count}</li>)}</ul></div>
            )}
          </>
        )}
      </CardContent>
    </Card>
  );
}

// ---------------------------------------------------------------- Reports
export function ReportsTab({ payments }) {
  useZones();   // the viewer's own zone (their profile's, else the device's); the report follows it once it loads
  const zone = viewerZone();
  const today = useZoneDay(zone);
  const [picked, setPicked] = useState({});
  const { from, to } = pickedRange(today, 30, picked);
  // the figures are kept with the dates and zone they were asked for: while a newer request is out, or after it failed,
  // they are marked as for the earlier dates and the CSV waits; a late answer for earlier dates is dropped
  const [report, setReport] = useState({ data: undefined, key: "" });
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");
  const [seq] = useState(latestOnly);
  const key = `${from}|${to}|${zone}`;
  const data = report.data;
  const stale = Boolean(data) && (loading || report.key !== key);
  const load = useCallback(async () => {
    const t = seq.ticket();
    setError(""); setLoading(true);
    try {
      const next = await rpc("zella_offer_report", dayRangeOf(from, to, zone));
      if (seq.isLatest(t)) setReport({ data: next, key: `${from}|${to}|${zone}` });
    } catch (e) {
      if (seq.isLatest(t)) setError(refusal(e));
    } finally {
      if (seq.isLatest(t)) setLoading(false);
    }
  }, [from, to, zone, seq]);   // the day bounds are in zone: a new zone is a new request
  useEffect(() => { Promise.resolve().then(load); }, [load]);
  const t = data?.totals;
  const cur = String(data?.currency ?? "USD").toUpperCase();
  const money = (c) => (Number.isSafeInteger(c) ? moneyText(c, cur) : "Not shown");
  const on = payments === "on";
  function csv() {
    const rows = [["Offer", "Claims", "Paid", "Gross paid", "Discount recorded"],
      ...(data?.by_offer ?? []).map((r) => [r.offer_name, r.claims, r.paid, decimalText(r.gross_paid_cents, cur), decimalText(r.discount_cents, cur)])];
    const text = rows.map((r) => r.map((c) => `"${String(c ?? "").replace(/"/g, '""')}"`).join(",")).join("\n");
    const url = URL.createObjectURL(new Blob([text], { type: "text/csv" }));
    const a = document.createElement("a");
    a.href = url; a.download = `zella-voice-offers-${from}-to-${to}.csv`; a.click();
    URL.revokeObjectURL(url);
  }
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div className="tw:flex tw:flex-wrap tw:items-end tw:gap-3">
        <div className="tw:grid tw:gap-1"><Label htmlFor="rep-from">From</Label><Input id="rep-from" type="date" className={`${TAP} tw:w-44`} value={from} onChange={(e) => setPicked((p) => ({ ...p, from: e.target.value }))} /></div>
        <div className="tw:grid tw:gap-1"><Label htmlFor="rep-to">To</Label><Input id="rep-to" type="date" className={`${TAP} tw:w-44`} value={to} onChange={(e) => setPicked((p) => ({ ...p, to: e.target.value }))} /></div>
        <Button variant="outline" className={TAP} disabled={stale || !data?.by_offer?.length} onClick={csv}><Icon name="download" size="sm" /> Download CSV</Button>
      </div>
      {stale && <p role="status" className="tw:m-0 tw:text-sm tw:text-muted-foreground">{loading ? "Updating for the dates above." : "Not updated."} The figures below are for the earlier dates.</p>}
      {error && <StateView state={data ? "stale" : "error"} detail={error} onRetry={load} />}
      {data === undefined ? (!error && <StateView state="loading" />) : (
        <>
          <div className="tw:grid tw:grid-cols-2 tw:gap-3 tw:lg:grid-cols-4">
            <Stat label="Claims" value={Number(t?.claims ?? 0).toLocaleString("en-US")} note={`${Number(t?.pending ?? 0).toLocaleString("en-US")} waiting for payment`} />
            <Stat label="Paid" value={Number(t?.paid ?? 0).toLocaleString("en-US")} />
            <Stat label="Gross paid" value={on ? money(t?.gross_paid_cents) : payments === "off" ? "Payments are off" : "Not shown"} />
            <Stat label="Discount recorded" value={on ? money(t?.discount_cents) : payments === "off" ? "Payments are off" : "Not shown"} note="Not taken off any charge yet" />
          </div>
          {payments === "off" && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Payments are off, so there's nothing to report yet.</p>}
          {!(data.by_offer ?? []).length ? (
            <Card><CardContent className="tw:flex tw:flex-col tw:items-center tw:gap-2 tw:py-10 tw:text-center">
              <Icon name="bar_chart" />
              <div className="tw:font-semibold">Nothing to report for these dates</div>
              <p className="tw:m-0 tw:max-w-md tw:text-sm tw:text-muted-foreground">Once offers are claimed, each one shows here with its claims and payments.</p>
            </CardContent></Card>
          ) : (
            <Card className="tw:py-0"><CardContent className="tw:px-0">
              <Table>
                <TableHeader><TableRow><TableHead>Offer</TableHead><TableHead className="tw:text-right">Claims</TableHead><TableHead className="tw:text-right">Paid</TableHead><TableHead className="tw:text-right">Gross paid</TableHead></TableRow></TableHeader>
                <TableBody>{data.by_offer.map((r) => (
                  <TableRow key={r.offer_id ?? r.offer_name}><TableCell className="tw:whitespace-normal">{r.offer_name}</TableCell><TableCell className="tw:text-right">{r.claims}</TableCell>
                    <TableCell className="tw:text-right">{r.paid}</TableCell><TableCell className="tw:text-right">{on ? money(r.gross_paid_cents) : "Not shown"}</TableCell></TableRow>))}</TableBody>
              </Table>
            </CardContent></Card>
          )}
        </>
      )}
    </div>
  );
}

