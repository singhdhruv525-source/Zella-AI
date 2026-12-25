// The Billing page's side panels (D-379): buying a pack, automatic top up, one customer charge and a new one. Each is a sheet on a computer and a bottom sheet on a phone
// (tasks/TaskPanel's Panel). The database checks every change again (NN-6): who the person is, their role, the business, the amounts.
import { useId, useState } from "react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Switch } from "@/components/ui/switch";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Notice } from "@/components/zv/Notice.jsx";
import { cn } from "@/lib/utils";
import { showMoney, toMinor } from "../../BusinessMoney";
import { explain, friendly, orThrow, useLoad } from "../../BusinessShared";
import { PersonPicker } from "../../BusinessWork";
import { formatDate, formatDateTime, formatMonthDay } from "../../lib/format";
import { PACK_LIFETIME, PAYMENTS_OFF } from "../../lib/extraLines.js";
import { addDays, zoneDay } from "../../lib/time.js";
import { useStopped } from "../../paymentStopContext";
import { autoReloadCapCheck, autoReloadCapRead, autoReloadChoices } from "../../settings/autoReload";
import { supabase } from "../../supabase";
import { Panel } from "../../tasks/TaskPanel";
import { KINDS, KIND_LABEL, METHODS, METHOD_LABEL, RESOURCES, chargeStatus, count, mayRecordPayments, mayRefund, resourceWords, usageCard, usd } from "./billingModel";
import { BIG, Dot, H, Line, MUTED, NOTE, Part, Pill, Small } from "./parts";

const FIELD = "tw:flex tw:flex-col tw:gap-2", SELECT = "tw:h-[var(--zella-tap-min)] tw:w-full", WIDE = "tw:[&_[data-slot=native-select-wrapper]]:w-full";
const Facts = ({ items }) => <dl className="tw:m-0 tw:flex tw:flex-col tw:gap-3 tw:text-sm">{items.filter(Boolean).map(([l, v]) => <div key={l} className="tw:flex tw:justify-between tw:gap-4"><dt className={MUTED}>{l}</dt><dd className="tw:m-0 tw:text-end">{v}</dd></div>)}</dl>;
const newKey = () => (globalThis.crypto?.randomUUID ? crypto.randomUUID() : `${Date.now()}-${Math.random()}`);

// Buy more: choose a pack here; paying is on the payment page under Settings, which arrives with Stripe's card fields, the price from the server and the words agreed to
export function BuyMore({ overview, card, live, first = "minutes", tz, onClose, onPay }) {
  const [resource, setResource] = useState(first), packs = autoReloadChoices(overview, resource).packs, [code, setCode] = useState(null);
  const pack = packs.find((p) => p.code === code) ?? packs[0] ?? null, u = usageCard(resource, overview?.usage?.[resource]), w = resourceWords(resource);
  return (
    <Panel title="Buy more" description={PACK_LIFETIME} onClose={onClose}
      footer={<><Button type="button" className={H} disabled={!pack || !live} onClick={() => onPay(pack.code)}>{pack ? `Continue to pay ${usd(pack.price_cents)}` : "Continue"}</Button><Button type="button" variant="outline" className={H} onClick={onClose}>Cancel</Button></>}>
      <Tabs value={resource} onValueChange={(v) => { setResource(v); setCode(null); }}><TabsList aria-label="What to buy" className="tw:h-auto! tw:w-full">{RESOURCES.map((r) => <TabsTrigger key={r} value={r} className="tw:h-10 tw:flex-1">{resourceWords(r).title}</TabsTrigger>)}</TabsList></Tabs>
      {!live && <Notice icon="info">{PAYMENTS_OFF}</Notice>}
      {packs.length === 0 ? <p className={cn("tw:m-0 tw:text-sm", MUTED)}>No packs of {w.unit} are on offer right now. Contact Zella Voice support.</p> : <>
        <RadioGroup value={pack.code} onValueChange={setCode} aria-label="Pack" className="tw:gap-3">{packs.map((p) => <Label key={p.code} className="tw:flex tw:min-h-14 tw:cursor-pointer tw:items-center tw:gap-3 tw:rounded-xl tw:border tw:border-[var(--zella-border-strong)] tw:px-4 tw:font-normal tw:has-data-[state=checked]:border-[var(--zella-live)] tw:has-data-[state=checked]:bg-[var(--zella-primary-soft)]"><RadioGroupItem value={p.code} /><span className="tw:flex-1">{count(p.quantity)} {w.unit}</span><span className="tw:tabular-nums">{usd(p.price_cents)}</span></Label>)}</RadioGroup>
        <div className="tw:border-t tw:border-border tw:pt-5"><Facts items={[card && ["Pay with", card], u.ready && [`${w.title} left after this`, count(u.left + Number(pack.quantity))], ["Expires", formatMonthDay(addDays(zoneDay(new Date(), tz), 90))]]} /></div>
        <p className={NOTE}>You confirm the payment on the next page. Nothing is charged before that.</p></>}
    </Panel>
  );
}

// Automatic top up, one kind at a time: on or off, when, which pack and the most it may spend in a month. Each kind has its own limit, and all of them stay inside the
// business's monthly spend cap (D-277): the database refuses more whatever this form says
export function TopUpPanel({ workspace, overview, onClose, onSaved }) {
  const id = useId(), stopped = useStopped(), [resource, setResource] = useState("minutes"), { packs, current } = autoReloadChoices(overview, resource), w = resourceWords(resource);
  const start = (c, list, r) => ({ enabled: c?.enabled ?? false, threshold: String(c?.threshold ?? (r === "minutes" ? 10 : r === "texts" ? 50 : 500)), pack: c?.pack ?? list[0]?.code ?? "", cap: c ? String(c.monthly_cap_cents / 100) : String(((list[0]?.price_cents ?? 0) / 100) * 2) });
  const [form, setForm] = useState(() => start(current, packs, resource)), [busy, setBusy] = useState(false), [error, setError] = useState("");
  const capMax = useLoad(async () => { const { data, error: e } = await supabase.rpc("zella_auto_reload_cap_max", { p_business_id: workspace.id }); if (e) throw e; return data; }, [workspace.id]);
  const pack = packs.find((p) => p.code === form.pack), capCents = Math.round(Number(form.cap) * 100), threshold = Number(form.threshold);
  const cap = autoReloadCapCheck(capCents, pack?.price_cents ?? 0, capMax.data, current?.monthly_cap_cents ?? null), read = autoReloadCapRead(capMax);
  const problem = !form.enabled && !current ? "" : !(Number.isInteger(threshold) && threshold >= 0) ? "Enter a whole number, 0 or more." : read.problem || cap.problem;
  const pick = (r) => { const c = autoReloadChoices(overview, r); setResource(r); setForm(start(c.current, c.packs, r)); setError(""); };
  async function save(event) {
    event.preventDefault(); if (busy || problem || !pack) return; setBusy(true); setError("");
    const { error: e } = await supabase.rpc("zella_auto_reload_save", { p_business_id: workspace.id, p_resource: resource, p_enabled: form.enabled, p_threshold: threshold, p_pack_code: form.pack, p_monthly_cap_cents: capCents });
    setBusy(false);
    if (e) return setError(friendly(e));
    onSaved(form.enabled ? `Automatic top up for ${w.unit} is on.` : `Automatic top up for ${w.unit} is off.`);
  }
  return (
    <Panel title="Automatic top up" description="Buys a pack with your saved card before you run out. It never spends more than your monthly limit." onClose={onClose} busy={busy}
      footer={<><Button type="submit" form={id} className={H} disabled={busy || stopped || Boolean(problem) || !pack}>{busy ? "Saving…" : "Save"}</Button><Button type="button" variant="outline" className={H} onClick={onClose} disabled={busy}>Cancel</Button></>}>
      <Tabs value={resource} onValueChange={pick}><TabsList aria-label="What to top up" className="tw:h-auto! tw:w-full">{RESOURCES.map((r) => <TabsTrigger key={r} value={r} className="tw:h-10 tw:flex-1">{resourceWords(r).title}</TabsTrigger>)}</TabsList></Tabs>
      {packs.length === 0 ? <p className={cn("tw:m-0 tw:text-sm", MUTED)}>No packs of {w.unit} are on offer right now, so there is nothing to top up with. Contact Zella Voice support.</p> : (
        <form id={id} className={cn("tw:flex tw:flex-col tw:gap-4", WIDE)} onSubmit={save} noValidate>
          {error && <Notice tone="warning" icon="error" role="alert">{error}</Notice>}
          <Label className="tw:flex tw:min-h-11 tw:cursor-pointer tw:items-center tw:justify-between tw:gap-4 tw:font-normal">Buy a pack automatically when {w.unit} run low<Switch checked={form.enabled} onCheckedChange={(v) => setForm((f) => ({ ...f, enabled: v }))} /></Label>
          <div className={FIELD}><Label htmlFor={`${id}t`}>When {w.unit} left reach</Label><Input id={`${id}t`} className={H} inputMode="numeric" value={form.threshold} onChange={(e) => setForm((f) => ({ ...f, threshold: e.target.value }))} /></div>
          <div className={FIELD}><Label htmlFor={`${id}p`}>Buy this pack</Label><NativeSelect id={`${id}p`} className={SELECT} value={form.pack} onChange={(e) => setForm((f) => ({ ...f, pack: e.target.value }))}>{packs.map((p) => <NativeSelectOption key={p.code} value={p.code}>{count(p.quantity)} for {usd(p.price_cents)}</NativeSelectOption>)}</NativeSelect></div>
          <div className={FIELD}><Label htmlFor={`${id}c`}>Monthly limit (USD)</Label><Input id={`${id}c`} className={H} inputMode="decimal" value={form.cap} onChange={(e) => setForm((f) => ({ ...f, cap: e.target.value }))} aria-describedby={`${id}h`} /><p id={`${id}h`} className={NOTE}>{cap.hint || "The most automatic top ups may spend on this in a month."}</p></div>
          {problem && <p role="alert" className="tw:m-0 tw:text-sm tw:text-[var(--zella-danger)]">{problem} {read.retry && <Button type="button" variant="link" className="tw:h-auto tw:p-0" onClick={capMax.reload}>Try again</Button>}</p>}
          {cap.savedAbove && <Notice tone="warning" icon="warning">{cap.savedAbove}</Notice>}
        </form>)}
    </Panel>
  );
}

const REFUSED = [[/MORE_THAN_OWED/, "That's more than the balance due."], [/MORE_THAN_PAID/, "That's more than was paid."], [/HAS_PAYMENTS/, "This has payments, so it can't be voided. Record a refund instead."], [/NOT_PAID/, "Record the gift card as sold first."], [/ALREADY_PAID/, "This gift card is already sold."]];
const refusal = (failure) => REFUSED.find(([re]) => re.test(failure?.message ?? ""))?.[1] ?? explain(failure);

// One charge: its balance, the payments recorded against it, and recording another. Zella Voice never takes a card here: a payment is what the team took elsewhere
export function ChargePanel({ workspace, charge, today, customer, onClose, onChanged, onOpenPerson }) {
  const id = useId(), stopped = useStopped(), role = workspace.role, tz = workspace.timezone, cur = charge.currency, canPay = mayRecordPayments(role) && !stopped, canRefund = mayRefund(role);
  const [kind, setKind] = useState("payment"), [amount, setAmount] = useState(""), [method, setMethod] = useState("cash"), [note, setNote] = useState(""), [busy, setBusy] = useState(false), [error, setError] = useState(""), [key, setKey] = useState(newKey), [voiding, setVoiding] = useState(false);
  const info = useLoad(async () => {
    const [bal, pays] = await Promise.all([supabase.rpc("zella_charge_balance", { p_charge_id: charge.id }), supabase.from("customer_charge_payments").select("id, kind, amount_minor, method, source, note, created_at").eq("charge_id", charge.id).order("created_at")]);
    if (bal.error) throw bal.error;
    return { balance: bal.data, payments: orThrow(pays) };
  }, [charge.id, charge.status, charge.updated_at]);
  const payable = charge.kind !== "estimate" && charge.status !== "void", gift = charge.kind === "gift_card", [tone, label] = chargeStatus(charge, today);
  const kinds = [["payment", gift ? "Sold" : "Payment"], ...(gift ? [["redemption", "Used"]] : []), ...(canRefund ? [["refund", "Refund"]] : [])];
  async function act(work, message) {
    if (busy) return; setBusy(true); setError("");
    const { error: failure } = await work();
    setBusy(false);
    if (failure) return setError(refusal(failure));
    setAmount(""); setNote(""); setKey(newKey()); setVoiding(false); onChanged(message);
  }
  function record(event) {
    event.preventDefault();
    const minor = toMinor(amount, cur);
    if (!minor) return setError("Enter an amount, for example 120.50.");
    act(() => supabase.rpc("zella_record_charge_payment", { p_charge_id: charge.id, p_kind: kind, p_amount_minor: minor, p_method: kind === "redemption" ? "gift_card" : method, p_note: note || null, p_idempotency_key: key }),
      kind === "refund" ? "Refund recorded." : kind === "redemption" ? "Gift card use recorded." : "Payment recorded.");
  }
  const status = (s, m) => act(() => supabase.rpc("zella_set_charge_status", { p_charge_id: charge.id, p_status: s }), m);
  return (
    <Panel title={`${KIND_LABEL[charge.kind] ?? "Charge"} ${charge.number ?? ""}`.trim()} description={[customer, charge.due_on && `due ${formatMonthDay(charge.due_on)}`].filter(Boolean).join(", ") || undefined} onClose={onClose} busy={busy}
      footer={<>{payable && canPay && <Button type="submit" form={id} className={H} disabled={busy}>{busy ? "Saving…" : kind === "refund" ? "Record refund" : kind === "redemption" ? "Record use" : "Record payment"}</Button>}<Button type="button" variant="outline" className={H} onClick={onClose} disabled={busy}>Close</Button></>}>
      {error && <Notice tone="warning" icon="error" role="alert">{error}</Notice>}
      <Part state={info} what="This charge" rows={4}>{({ balance: b, payments }) => { const left = Math.max(0, Number(b?.balance_minor) || 0), paid = Number(b?.paid_minor) || 0, share = charge.amount_minor > 0 ? Math.min(100, (paid / charge.amount_minor) * 100) : 0;
        return <>
          <div className="tw:flex tw:flex-col tw:gap-4"><div className="tw:flex tw:items-start tw:justify-between tw:gap-3"><p className={BIG}>{payable && !gift ? showMoney(left, cur) : showMoney(charge.amount_minor, cur)}{payable && !gift && <Small>balance due of {showMoney(charge.amount_minor, cur)}</Small>}</p><Pill t={tone}>{label}</Pill></div>
            {payable && !gift && <Line v={share} t="success" label={`${showMoney(paid, cur)} of ${showMoney(charge.amount_minor, cur)} paid`} />}</div>
          <Facts items={[charge.description && ["For", charge.description], customer && ["Customer", onOpenPerson && charge.customer_id ? <Button key="c" type="button" variant="link" className="tw:h-auto tw:p-0" onClick={() => onOpenPerson(charge.customer_id)}>{customer}</Button> : customer],
            ["Added", formatDate(charge.created_at, tz)], b?.provider_minor > 0 && ["Confirmed by payment provider", showMoney(b.provider_minor, cur)], gift && ["Paid", showMoney(paid, cur)]]} />
          {charge.kind === "estimate" && <p className={cn("tw:m-0 tw:text-sm", MUTED)}>An estimate is a proposal, not money owed. When the work goes ahead, add an invoice.</p>}
          <div className="tw:border-t tw:border-border tw:pt-5"><h3 className="tw:m-0 tw:pb-3 tw:text-sm tw:font-semibold">Payments</h3>
            {payments.length === 0 ? <p className={cn("tw:m-0 tw:text-sm", MUTED)}>None recorded.</p> : <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-3 tw:p-0">{payments.map((p) => <li key={p.id} className="tw:flex tw:items-center tw:gap-3 tw:text-sm"><Dot icon={p.kind === "refund" ? "undo" : p.kind === "redemption" ? "redeem" : "payments"} tint={p.kind === "refund" ? "warning" : "success"} />
              <span className="tw:min-w-0 tw:flex-1">{{ payment: "Payment", refund: "Refund", redemption: "Gift card used" }[p.kind] ?? "Payment"}, {p.source === "provider" ? "confirmed by payment provider" : (METHOD_LABEL[p.method] ?? "Other").toLowerCase()}<span className={cn(NOTE, "tw:block tw:pt-0.5")}>{formatDateTime(p.created_at, tz)}{p.note ? `. ${p.note}` : ""}</span></span><span className="tw:tabular-nums">{p.kind === "refund" ? "-" : ""}{showMoney(p.amount_minor, cur)}</span></li>)}</ul>}</div>
          {payable && canPay && <form id={id} className={cn("tw:flex tw:flex-col tw:gap-4 tw:border-t tw:border-border tw:pt-5", WIDE)} onSubmit={record} noValidate><h3 className="tw:m-0 tw:text-sm tw:font-semibold">Record</h3>
            {kinds.length > 1 && <div className={FIELD}><Label htmlFor={`${id}k`}>Type</Label><NativeSelect id={`${id}k`} className={SELECT} value={kind} onChange={(e) => setKind(e.target.value)}>{kinds.map(([v, l]) => <NativeSelectOption key={v} value={v}>{l}</NativeSelectOption>)}</NativeSelect></div>}
            <div className="tw:grid tw:grid-cols-2 tw:gap-3"><div className={FIELD}><Label htmlFor={`${id}a`}>Amount ({cur})</Label><Input id={`${id}a`} className={H} inputMode="decimal" value={amount} placeholder={kind === "payment" && left ? (left / 100).toFixed(2) : undefined} onChange={(e) => setAmount(e.target.value)} /></div>
              {kind !== "redemption" && <div className={FIELD}><Label htmlFor={`${id}m`}>Paid by</Label><NativeSelect id={`${id}m`} className={SELECT} value={method} onChange={(e) => setMethod(e.target.value)}>{METHODS.map(([v, l]) => <NativeSelectOption key={v} value={v}>{l}</NativeSelectOption>)}</NativeSelect></div>}</div>
            <div className={FIELD}><Label htmlFor={`${id}n`}>Note (optional)</Label><Input id={`${id}n`} className={H} value={note} maxLength={500} onChange={(e) => setNote(e.target.value)} /></div>
            <p className={NOTE}>Never type card numbers here. Zella Voice records payments; it doesn&apos;t take them.</p></form>}
          {payable && !canPay && !stopped && <p className={cn("tw:m-0 tw:text-sm", MUTED)}>Managers, admins and owners record payments.</p>}
          {canPay && (charge.kind === "estimate" && charge.status === "proposed" || (charge.status !== "void" && payments.length === 0)) && <div className="tw:flex tw:flex-wrap tw:gap-2 tw:border-t tw:border-border tw:pt-5">
            {charge.kind === "estimate" && charge.status === "proposed" && <><Button type="button" variant="outline" className={H} disabled={busy} onClick={() => status("accepted", "Marked accepted.")}>Mark accepted</Button><Button type="button" variant="outline" className={H} disabled={busy} onClick={() => status("declined", "Marked declined.")}>Mark declined</Button></>}
            {charge.status !== "void" && payments.length === 0 && (voiding ? <><span className="tw:basis-full tw:text-sm">Void this? It stays in the list as void.</span><Button type="button" variant="destructive" className={H} disabled={busy} onClick={() => status("void", "Voided.")}>Void</Button><Button type="button" variant="outline" className={H} disabled={busy} onClick={() => setVoiding(false)}>Keep</Button></>
              : <Button type="button" variant="ghost" className={H} disabled={busy} onClick={() => setVoiding(true)}>Void</Button>)}</div>}
        </>; }}</Part>
    </Panel>
  );
}

export function NewCharge({ workspace, currency, word = "Customer", onClose, onSaved }) {
  const id = useId(), [kind, setKind] = useState("invoice"), [amount, setAmount] = useState(""), [description, setDescription] = useState(""), [person, setPerson] = useState(null), [due, setDue] = useState(""), [busy, setBusy] = useState(false), [error, setError] = useState(""), [key] = useState(newKey);
  async function save(event) {
    event.preventDefault(); if (busy) return;
    const minor = toMinor(amount, currency);
    if (!minor) return setError("Enter an amount, for example 120.50.");
    setBusy(true); setError("");
    const { error: failure } = await supabase.rpc("zella_create_charge", { p_business_id: workspace.id, p_kind: kind, p_amount_minor: minor, p_description: description || null, p_customer_id: person?.id ?? null, p_due_on: due || null, p_idempotency_key: key });
    setBusy(false);
    if (failure) return setError(explain(failure));
    onSaved(`${KIND_LABEL[kind]} added.`);
  }
  return (
    <Panel title="Add a charge" description="A record for your team. Zella Voice doesn't send it or charge anyone." onClose={onClose} busy={busy}
      footer={<><Button type="submit" form={id} className={H} disabled={busy}>{busy ? "Saving…" : `Add ${KIND_LABEL[kind].toLowerCase()}`}</Button><Button type="button" variant="outline" className={H} onClick={onClose} disabled={busy}>Cancel</Button></>}>
      <form id={id} className={cn("tw:flex tw:flex-col tw:gap-4", WIDE)} onSubmit={save} noValidate>
        {error && <Notice tone="warning" icon="error" role="alert">{error}</Notice>}
        <div className={FIELD}><Label htmlFor={`${id}k`}>Type</Label><NativeSelect id={`${id}k`} className={SELECT} value={kind} onChange={(e) => setKind(e.target.value)}>{KINDS.map(([v, l]) => <NativeSelectOption key={v} value={v}>{l}</NativeSelectOption>)}</NativeSelect></div>
        <div className="tw:grid tw:grid-cols-2 tw:gap-3"><div className={FIELD}><Label htmlFor={`${id}a`}>Amount ({currency})</Label><Input id={`${id}a`} className={H} inputMode="decimal" value={amount} onChange={(e) => setAmount(e.target.value)} autoFocus /></div>
          {kind !== "estimate" && kind !== "gift_card" && <div className={FIELD}><Label htmlFor={`${id}d`}>Due date</Label><Input id={`${id}d`} className={H} type="date" value={due} onChange={(e) => setDue(e.target.value)} /></div>}</div>
        <div className={FIELD}><Label htmlFor={`${id}w`}>Description</Label><Input id={`${id}w`} className={H} value={description} maxLength={500} onChange={(e) => setDescription(e.target.value)} /></div>
        <div className="tw:[&_:is(input,button)]:min-h-[var(--zella-tap-min)]!"><PersonPicker businessId={workspace.id} label={`${word} (optional)`} value={person} onChange={setPerson} /></div>
        {kind === "no_show_fee" && <p className={cn("tw:m-0 tw:text-sm", MUTED)}>This records a fee. Zella Voice doesn&apos;t charge it; collect it the way you normally take payment.</p>}
      </form>
    </Panel>
  );
}
