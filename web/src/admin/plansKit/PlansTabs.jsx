// Plans and offers, the plans half (UI Kit; owner, 20 Dec 2026): Overview, Businesses, Price list and Approvals.
// Every read and decision is the server's (owner-provision-business actions: pricing_catalog, plans_page,
// approvals_page, custom_plan_decide, discount_decide, admins_list, approver_grant); the words come from
// admin/plansHome.js, admin/plans.js and admin/priceList.js, which their own tests cover.
import { useCallback, useEffect, useState } from "react";
import { latestOnly } from "../../lib/latest";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader } from "@/components/ui/card";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { Label } from "@/components/ui/label";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Textarea } from "@/components/ui/textarea";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import BillingRecords from "../BillingRecords.jsx";
import PriceDraft from "../PriceDraft.jsx";
import { amountText } from "../../lib/money.js";
import { planChips, planChipFilter, planRows, readPlansPage } from "../plans.js";
import { allPlans, planFacts, PRICE_RAIL, sectionFromHash } from "../priceList.js";
import {
  approvalReasonError, approverCount, approverRows, approversRefresher, decideRefusal, decideText, grantText, planCards, reasonNeeded, reasonPromptFor, waitingCards,
} from "../plansHome.js";
import { approvalsPageBack, discountRules, reasonError } from "./plansKit.js";
import { Chips, H2, Stat } from "./parts.jsx";
import { TAP, callOwnerFunction, maybe } from "./io.js";

const n = (v) => (Number.isSafeInteger(v) ? v.toLocaleString("en-US") : "Not shown");

// ---------------------------------------------------------------- Overview
export function OverviewTab({ me, isOwner, catalog, catalogState, totals, approvals, offersTotals, report, onTab, onOpenBusiness, onRetry }) {
  const cards = catalog ? planCards(catalog, totals) : [];
  const v = report?.monthly_value_at_list;
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div className="tw:grid tw:grid-cols-2 tw:gap-3 tw:lg:grid-cols-4">
        <Stat label="Businesses on a plan" value={n(totals?.with_plan)} note={Number.isSafeInteger(totals?.without_plan) ? `${n(totals.without_plan)} without a plan yet` : ""} />
        <Stat label="Waiting for approval" value={n(approvals?.total)} note="Discounts, offers and Custom prices" need={Number(approvals?.total) > 0} />
        <Stat label="Offers running" value={n(offersTotals?.active)} note={Number.isSafeInteger(offersTotals?.pending_approval) && offersTotals.pending_approval > 0 ? `${n(offersTotals.pending_approval)} waiting for approval` : ""} />
        <Stat label="Plan fees a month" value={v && Number.isSafeInteger(v.amount_minor) ? amountText(v, { whole: true }) : "Not shown"} note="At list price, before discounts" />
      </div>
      {catalogState !== "ready" ? (
        <StateView state={catalogState} title={catalogState === "empty" ? "The price list isn't on this server yet" : undefined} onRetry={onRetry} rows={2} />
      ) : (
        <div className="tw:grid tw:gap-3 tw:md:grid-cols-2 tw:xl:grid-cols-4">
          {cards.map((c) => {
            const facts = planFacts(catalog, c.tier, "summary").filter((r) => ["minutes", "texts", "emails"].includes(r.key));
            return (
              <Card key={c.tier} className="tw:gap-3">
                <CardHeader>
                  <H2>{c.name}</H2>
                  <CardDescription>{c.from ? "Priced per business" : c.count}</CardDescription>
                  <CardAction><Button variant="ghost" size="sm" className={TAP} onClick={() => onTab("price")} aria-label={`See ${c.name} in the price list`}>See plan</Button></CardAction>
                </CardHeader>
                <CardContent className="tw:flex tw:flex-col tw:gap-2">
                  <div>{c.from && <span className="tw:text-muted-foreground">From </span>}<span className="tw:text-2xl tw:font-semibold">{c.price}</span> <span className="tw:text-muted-foreground">a month</span></div>
                  <div className="tw:text-sm tw:text-muted-foreground">{[c.yearly || "No yearly price", c.setup ? `Setup ${c.setup}` : ""].filter(Boolean).join(". ")}.</div>
                  <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-1 tw:p-0 tw:text-sm">
                    {facts.map((r) => <li key={r.key}><span className="tw:text-muted-foreground">{r.label}: </span>{r.value}</li>)}
                  </ul>
                  {c.from && <div className="tw:text-sm">{c.count}</div>}
                </CardContent>
              </Card>
            );
          })}
        </div>
      )}
      <div className="tw:grid tw:gap-3 tw:lg:grid-cols-2">
        <Card>
          <CardHeader><H2>How discounts work</H2><CardDescription>The database holds these rules. Only a Zella Voice owner changes them.</CardDescription></CardHeader>
          <CardContent>
            <ul className="tw:m-0 tw:flex tw:flex-col tw:gap-2 tw:pl-5 tw:text-sm">{discountRules().map((t) => <li key={t}>{t}</li>)}</ul>
          </CardContent>
        </Card>
        {isOwner ? <Approvers /> : (
          <Card><CardHeader><H2>Who can approve</H2><CardDescription>A Zella Voice owner decides who can approve discounts, offers and Custom prices.</CardDescription></CardHeader></Card>
        )}
      </div>
      <PaymentRecords me={me} onOpenBusiness={onOpenBusiness} />
    </div>
  );
}

function PaymentRecords({ me, onOpenBusiness }) {
  const [open, setOpen] = useState(false);
  return (
    <Card>
      <CardHeader>
        <H2>Payment records</H2>
        <CardDescription>Invoices, refunds and disputes from Stripe, as Zella Voice recorded them. A refund asked for in the last 24 hours can be approved or declined with a reason.</CardDescription>
        <CardAction><Button variant="outline" size="sm" className={TAP} aria-expanded={open} onClick={() => setOpen((o) => !o)}>{open ? "Hide records" : "Open records"}</Button></CardAction>
      </CardHeader>
      {open && <CardContent><BillingRecords me={me} onOpenBusiness={onOpenBusiness} /></CardContent>}
    </Card>
  );
}

// Approvers (owner only): who can approve, and granting or removing with a reason (SEC-18)
function Approvers() {
  const [list, setList] = useState(undefined);
  const [refresh] = useState(approversRefresher);
  const [ask, setAsk] = useState(null);   // { row, grant }
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState("");
  const [error, setError] = useState("");
  const load = useCallback(() => refresh(() => callOwnerFunction("admins_list"), setList).then((ok) => { if (!ok) setList((l) => l ?? null); }), [refresh]);
  useEffect(() => { Promise.resolve().then(load); }, [load]);
  const rows = list ? approverRows(list) : [];
  const count = rows.length ? approverCount(rows) : null;
  async function confirm() {
    const problem = reasonError(note);
    if (problem) { setError(problem); return; }
    setBusy(true); setError("");
    try {
      const a = await callOwnerFunction("approver_grant", { userId: ask.row.id, approver: ask.grant, note: note.trim() });
      setMsg(grantText(a, ask.row.email) || "Done.");
      setAsk(null); setNote("");
      await load();
    } catch (e) {
      setError(decideRefusal(e).replace("decide this", "change approvers"));
    } finally { setBusy(false); }
  }
  return (
    <Card>
      <CardHeader>
        <H2>Who can approve</H2>
        <CardDescription>Approvers decide discounts, offers and Custom prices, never their own requests.{count !== null ? ` ${count} besides you.` : ""}</CardDescription>
      </CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-2">
        {msg && <p role="status" className="tw:m-0 tw:text-sm">{msg}</p>}
        {list === undefined ? <StateView state="loading" rows={2} />
          : !rows.length ? <StateView state="error" title="The list of admins didn't load" onRetry={load} />
            : (
              <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:divide-y tw:divide-border tw:p-0">{rows.map((r) => (
                <li key={r.id} className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:py-2">
                  <span className="tw:min-w-0 tw:[overflow-wrap:anywhere]">{r.email}{r.you ? " (you)" : ""}</span>
                  <span className="tw:flex tw:items-center tw:gap-2">
                    <StatusBadge tone={r.owner ? "success" : r.state === "Approver" ? "info" : "neutral"}>{r.owner ? "Always" : r.state}</StatusBadge>
                    {r.action && (
                      <Button variant="ghost" size="sm" className={TAP} disabled={busy} onClick={() => { setAsk({ row: r, grant: r.action === "grant" }); setNote(""); setError(""); setMsg(""); }}>
                        {r.action === "grant" ? "Make approver" : "Remove"}
                      </Button>)}
                  </span>
                </li>))}</ul>
            )}
        {list?.stale && !list?.checking && <Alert variant="destructive"><AlertDescription>The list didn't refresh after the change, so who can approve isn't shown. <Button variant="link" className="tw:h-auto tw:p-0" onClick={load}>Try again</Button></AlertDescription></Alert>}
      </CardContent>
      <Dialog open={Boolean(ask)} onOpenChange={(o) => !o && !busy && setAsk(null)}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>{ask?.grant ? `Let ${ask?.row.email} approve?` : `Stop ${ask?.row.email} approving?`}</DialogTitle>
            <DialogDescription>{ask?.grant ? "They can then approve discounts, offers and Custom prices, never their own requests." : "Requests they haven't decided wait for another approver."} The change is recorded with your reason.</DialogDescription>
          </DialogHeader>
          <div className="tw:grid tw:gap-2">
            <Label htmlFor="pk-appr-note">Reason</Label>
            <Textarea id="pk-appr-note" value={note} maxLength={500} onChange={(e) => { setNote(e.target.value); setError(""); }} aria-invalid={error ? true : undefined} aria-describedby={error ? "pk-appr-err" : undefined} />
            {error && <p id="pk-appr-err" role="alert" className="tw:m-0 tw:text-sm tw:text-[var(--zella-danger)]">{error}</p>}
          </div>
          <DialogFooter>
            <Button variant="outline" className={TAP} onClick={() => setAsk(null)} disabled={busy}>Go back</Button>
            <Button className={TAP} onClick={confirm} disabled={busy}>{busy ? "Saving" : ask?.grant ? "Make approver" : "Remove approver"}</Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </Card>
  );
}

// ---------------------------------------------------------------- Businesses
const PAGE = 25;
export function BusinessesTab({ onOpenBusiness, tick }) {
  const [search, setSearch] = useState("");
  const [query, setQuery] = useState("");
  const [chip, setChip] = useState("all");
  const [page, setPage] = useState(0);
  const [answer, setAnswer] = useState(undefined);   // undefined loading, null not on this server
  const [error, setError] = useState("");
  // only the latest read is kept: an earlier page, chip or search that answers late is dropped (CodeAnt on #865)
  const [seq] = useState(latestOnly);
  const load = useCallback(async () => {
    const t = seq.ticket();
    setError("");
    try {
      const a = await maybe("plans_page", { view: "business", search: query, page, size: PAGE, ...planChipFilter(chip) });
      if (seq.isLatest(t)) setAnswer(a ? readPlansPage(a) : null);
    } catch (e) { if (seq.isLatest(t)) setError(e?.message || "Plans didn't load."); }
  }, [query, chip, page, seq]);
  useEffect(() => { Promise.resolve().then(load); }, [load, tick]);
  const rows = answer ? planRows(answer) : [];
  const total = Number(answer?.total);
  const chips = answer?.totals ? planChips(answer.totals) : [];
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <form role="search" className="tw:flex tw:flex-wrap tw:gap-2" onSubmit={(e) => { e.preventDefault(); setPage(0); setQuery(search.trim()); }}>
        <InputGroup className="tw:w-72 tw:max-w-full">
          <InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon>
          <InputGroupInput type="search" aria-label="Search businesses" placeholder="Search businesses" value={search} onChange={(e) => setSearch(e.target.value)} />
        </InputGroup>
        <Button type="submit" variant="outline" className={TAP}>Search</Button>
      </form>
      {chips.length > 0 && <Chips label="Show" chips={chips} value={chip} onChange={(k) => { setChip(k); setPage(0); }} />}
      {error && answer ? <StateView state="stale" detail={`${error} Showing what loaded before.`} onRetry={load} /> : null}
      {answer === undefined ? (error ? <StateView state="error" detail={`${error} Nothing was changed.`} onRetry={load} /> : <StateView state="loading" />)
        : answer === null ? <StateView state="empty" title="Plans by business aren't on this server yet" />
          : !rows.length ? (
            <Card><CardContent className="tw:flex tw:flex-col tw:items-center tw:gap-2 tw:py-10 tw:text-center">
              <Icon name="receipt_long" />
              <div className="tw:font-semibold">{query ? "No business matches this search" : chip !== "all" ? "No business in this group" : "No business has a plan yet"}</div>
              <p className="tw:m-0 tw:max-w-md tw:text-sm tw:text-muted-foreground">{query ? "Try another name." : "A business's plan shows here once it is saved in its setup, with its price and status."}</p>
            </CardContent></Card>
          ) : (
            <Card className="tw:py-0"><CardContent className="tw:px-0">
              <Table>
                <TableHeader><TableRow><TableHead>Business</TableHead><TableHead>Plan</TableHead><TableHead>Status</TableHead><TableHead className="tw:text-right"><span className="tw:sr-only">Open</span></TableHead></TableRow></TableHeader>
                <TableBody>{rows.map((r) => (
                  <TableRow key={r.id}>
                    <TableCell className="tw:whitespace-normal"><div className="tw:font-medium">{r.name}</div>{r.state && <div className="tw:text-xs tw:text-muted-foreground">{r.state}</div>}</TableCell>
                    <TableCell className="tw:whitespace-normal"><div>{r.plan}</div><div className="tw:text-xs tw:text-muted-foreground">{[r.price, r.version].filter(Boolean).join(". ")}</div></TableCell>
                    <TableCell><StatusBadge tone={r.status.tone}>{r.status.word}</StatusBadge></TableCell>
                    <TableCell className="tw:text-right">{onOpenBusiness && <Button variant="ghost" size="sm" className={TAP} onClick={() => onOpenBusiness(r.id)} aria-label={`Open ${r.name}`}>Open</Button>}</TableCell>
                  </TableRow>))}</TableBody>
              </Table>
              <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:border-t tw:border-border tw:p-3 tw:text-sm tw:text-muted-foreground">
                <span>{Number.isSafeInteger(total) ? `${(page * PAGE + 1).toLocaleString("en-US")} to ${(page * PAGE + rows.length).toLocaleString("en-US")} of ${total.toLocaleString("en-US")}` : ""}</span>
                <span className="tw:flex tw:gap-2">
                  <Button variant="outline" size="sm" className={TAP} disabled={page === 0} onClick={() => setPage(page - 1)}>Previous</Button>
                  <Button variant="outline" size="sm" className={TAP} disabled={!Number.isSafeInteger(total) || (page + 1) * PAGE >= total} onClick={() => setPage(page + 1)}>Next</Button>
                </span>
              </div>
            </CardContent></Card>
          )}
    </div>
  );
}

// ---------------------------------------------------------------- Price list
const SECTIONS = PRICE_RAIL.flatMap((g) => g.sections);
export function PriceListTab({ isOwner, catalog, catalogState, totals, onRetry, onDraftChange }) {
  const [section, setSection] = useState(() => sectionFromHash(window.location.hash));   // a section's own link opens it
  const [draft, setDraft] = useState(null);   // { catalog, counts } while the owner edits
  const [said, setSaid] = useState("");
  useEffect(() => { onDraftChange?.(Boolean(draft)); }, [draft, onDraftChange]);
  if (draft) {
    return (
      <Card><CardContent>
        <PriceDraft catalog={draft.catalog} counts={draft.counts} onClose={(msg) => { setDraft(null); setSaid(msg || ""); onRetry(); }} />
      </CardContent></Card>
    );
  }
  if (catalogState !== "ready") return <StateView state={catalogState} title={catalogState === "empty" ? "The price list isn't on this server yet" : undefined} onRetry={onRetry} />;
  const t = allPlans(catalog, section);
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      {said && <p role="status" className="tw:m-0">{said}</p>}
      <Alert>
        <Icon name="info" size="sm" />
        <AlertTitle>Version {String(catalog.catalog_version ?? "").replace(/^v/, "")} is live</AlertTitle>
        <AlertDescription>Editing makes a draft. Nothing changes for businesses until a Zella Voice owner publishes it.</AlertDescription>
      </Alert>
      <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2">
        <Chips label="Part of the price list" chips={SECTIONS.map(([key, label]) => ({ key, label, count: null }))} value={section} onChange={setSection} />
        {isOwner && <Button className={TAP} onClick={() => { setSaid(""); setDraft({ catalog, counts: totals?.by_tier }); }}><Icon name="edit" size="sm" /> Edit price list</Button>}
      </div>
      {t.cards ? (
        <div className="tw:grid tw:gap-3 tw:md:grid-cols-2 tw:xl:grid-cols-4">
          {t.cards.map((c) => (
            <Card key={c.key} className="tw:gap-3">
              <CardHeader><H2>{c.name}</H2>{c.tag && <CardDescription>{c.tag}</CardDescription>}</CardHeader>
              <CardContent>
                <dl className="tw:m-0 tw:flex tw:flex-col tw:gap-1 tw:text-sm">
                  {c.rows.map((r) => <div key={r.key} className="tw:flex tw:justify-between tw:gap-2"><dt className="tw:text-muted-foreground">{r.label}</dt><dd className="tw:m-0 tw:text-right">{r.value}</dd></div>)}
                </dl>
              </CardContent>
            </Card>
          ))}
        </div>
      ) : !t.rows.length ? <StateView state="empty" title="Nothing in this part of the price list" /> : (
        <Card className="tw:py-0"><CardContent className="tw:overflow-x-auto tw:px-0">
          <Table>
            <TableHeader><TableRow><TableHead>{t.first}</TableHead>{t.columns.map((col) => <TableHead key={col.key} className="tw:text-right">{col.name}</TableHead>)}</TableRow></TableHeader>
            <TableBody>{t.rows.map((r) => (
              <TableRow key={r.key}>
                <TableCell className="tw:whitespace-normal">
                  <span className="tw:font-medium">{r.label}</span>{r.popular && <> <StatusBadge tone="info">Popular</StatusBadge></>}
                  {r.notBuilt && <> <StatusBadge tone="neutral">Not built yet</StatusBadge></>}
                  {r.note && <div className="tw:text-xs tw:text-muted-foreground">{r.note}</div>}
                </TableCell>
                {r.cells.map((c, i) => <TableCell key={t.columns[i]?.key ?? i} className={`tw:text-right ${c.muted ? "tw:text-muted-foreground" : ""}`}>{c.text}</TableCell>)}
              </TableRow>))}</TableBody>
          </Table>
        </CardContent></Card>
      )}
    </div>
  );
}

// ---------------------------------------------------------------- Approvals
export function ApprovalsTab({ isOwner, approvals, approvalsState, page, onPage, onDecided }) {
  const [busy, setBusy] = useState("");
  const [said, setSaid] = useState("");
  const [error, setError] = useState({ id: "", text: "" });
  const [reasonFor, setReasonFor] = useState(null);
  const [reason, setReason] = useState("");
  const [reasonErr, setReasonErr] = useState("");
  // a later page that came back empty (its last item was decided) goes back to the last page with items
  const pageBack = approvalsState === "ready" ? approvalsPageBack(approvals, page) : null;
  useEffect(() => { if (pageBack !== null) onPage(pageBack); }, [pageBack, onPage]);
  // the approvers besides this owner, so their own request says to add one when there is none (waitingCards)
  const [approvers, setApprovers] = useState(null);
  useEffect(() => {
    if (!isOwner) return undefined;
    let live = true;
    callOwnerFunction("admins_list").then((a) => live && setApprovers(approverCount(approverRows(a)))).catch(() => live && setApprovers(null));
    return () => { live = false; };
  }, [isOwner]);
  if (approvalsState !== "ready") return <StateView state={approvalsState} title={approvalsState === "empty" ? "Approvals aren't on this server yet" : undefined} onRetry={onDecided} />;
  const items = waitingCards(approvals, { isOwner, approvers: approvers ?? undefined });
  const size = Number.isSafeInteger(approvals.size) && approvals.size > 0 ? approvals.size : 25;
  const total = Number.isSafeInteger(approvals.total) ? approvals.total : items.length;
  async function decide(item, decision) {
    const withReason = decision === "approve" && item.type === "custom_plan" && reasonFor === item.id;
    if (withReason) { const p = approvalReasonError(reason); setReasonErr(p); if (p) return; }
    setBusy(item.id); setError({ id: "", text: "" }); setSaid("");
    try {
      const body = item.type === "custom_plan" ? { requestId: item.id, decision, ...(withReason ? { reason: reason.trim() } : {}) } : { approvalId: item.id, decision };
      const a = await callOwnerFunction(item.type === "custom_plan" ? "custom_plan_decide" : "discount_decide", body);
      setSaid(decideText(a, item) || "Done.");
      setReasonFor(null); setReason(""); setReasonErr("");
      onDecided();
    } catch (e) {
      if (decision === "approve" && item.type === "custom_plan" && reasonNeeded(e)) {
        // never carries one request's reason to another (CodeRabbit on #227)
        const next = reasonPromptFor({ reasonFor, reason, reasonError: reasonErr }, item.id);
        setReasonFor(next.reasonFor); setReason(next.reason); setReasonErr(next.reasonError);
      }
      setError({ id: item.id, text: decideRefusal(e) });
    } finally { setBusy(""); }
  }
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      {said && <Alert><Icon name="check_circle" size="sm" /><AlertDescription role="status">{said}</AlertDescription></Alert>}
      {!items.length ? (
        <Card><CardContent className="tw:flex tw:flex-col tw:items-center tw:gap-2 tw:py-10 tw:text-center">
          <Icon name="task_alt" />
          <div className="tw:font-semibold">Nothing is waiting for approval</div>
          <p className="tw:m-0 tw:max-w-md tw:text-sm tw:text-muted-foreground">Every discount, offer and Custom price an admin asks for shows here until an approver decides it.</p>
        </CardContent></Card>
      ) : items.map((item) => (
        <Card key={item.id}>
          <CardHeader>
            <H2>{item.business}</H2>
            <CardDescription>{item.kind}. {item.by}</CardDescription>
            <CardAction><StatusBadge tone="warning">Waiting</StatusBadge></CardAction>
          </CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:gap-3">
            <div className="tw:text-lg tw:font-semibold">{item.big}</div>
            <div className="tw:text-sm">{item.line}</div>
            {item.note && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{item.note}</p>}
            {item.canDecide && reasonFor === item.id && (
              <div className="tw:grid tw:gap-2">
                <Label htmlFor={`pk-why-${item.id}`}>Why approve below the Custom minimum</Label>
                {/* 500 characters as the database counts them, checked by approvalReasonError (CodeAnt on #227) */}
                <Textarea id={`pk-why-${item.id}`} value={reason} aria-invalid={reasonErr ? true : undefined} aria-describedby={`pk-why-hint-${item.id}`}
                  onChange={(e) => { setReason(e.target.value); if (reasonErr) setReasonErr(""); }} />
                <span id={`pk-why-hint-${item.id}`} className="tw:text-xs tw:text-muted-foreground">5 to 500 characters. Kept with the request and in the audit log, with your name.</span>
                {reasonErr && <span role="alert" className="tw:text-xs tw:text-[var(--zella-danger)]">{reasonErr}</span>}
              </div>
            )}
            {error.id === item.id && <p role="alert" className="tw:m-0 tw:text-sm tw:text-[var(--zella-danger)]">{error.text}</p>}
            {item.canDecide && (
              <div className="tw:flex tw:flex-wrap tw:gap-2">
                <Button className={TAP} disabled={Boolean(busy)} onClick={() => decide(item, "approve")}>{busy === item.id ? "Saving" : "Approve"}</Button>
                <Button variant="outline" className={TAP} disabled={Boolean(busy)} onClick={() => decide(item, "decline")}>Decline</Button>
              </div>
            )}
          </CardContent>
        </Card>
      ))}
      {total > size && (
        <div className="tw:flex tw:items-center tw:justify-between tw:gap-2 tw:text-sm tw:text-muted-foreground">
          <span>{`${(page * size + 1).toLocaleString("en-US")} to ${(page * size + items.length).toLocaleString("en-US")} of ${total.toLocaleString("en-US")}`}</span>
          <span className="tw:flex tw:gap-2">
            <Button variant="outline" size="sm" className={TAP} disabled={page === 0} onClick={() => onPage(page - 1)}>Previous</Button>
            <Button variant="outline" size="sm" className={TAP} disabled={(page + 1) * size >= total} onClick={() => onPage(page + 1)}>Next</Button>
          </span>
        </div>
      )}
    </div>
  );
}
