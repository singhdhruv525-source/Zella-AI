// Mock-up: Create a business, Add ons, from the owner's shadcn UI Kit (Checkout Page and Shopping Cart blocks: item rows
// with Add or a quantity stepper, and an order summary with the total). Two layouts: A, every group on the page with the
// summary beside it; B, the groups as tabs with the summary on top. Prices and plan rules are the live price list's
// (read only, 16 Dec 2026). Not part of the app: shown at /dev/mockups/create-addons-kit.
import { useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Item, ItemActions, ItemContent, ItemDescription, ItemGroup, ItemTitle } from "@/components/ui/item";
import { Separator } from "@/components/ui/separator";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";

const $ = (c) => `$${(c / 100).toFixed(c % 100 ? 2 : 0)}`;
// [code, name, cents, per plan: "inc" | "na" | max (number, 0 = no limit)]
const SERVICES = [
  ["extra_phone_number", "Extra phone number", 1500, { core: 2, nova: 5, apex: 10 }, "A number from Zella Voice, chosen in the step"],
  ["extra_user", "Extra user", 1500, { core: 3, nova: 10, apex: "inc" }, "Another person who can sign in to the CRM"],
  ["call_recordings", "Call recordings and transcripts", 1900, { core: 1, nova: "inc", apex: "inc" }, "Kept 30 days; switched on by the Recording policy"],
  ["advanced_spam_protection", "Advanced spam protection", 900, { core: 1, nova: "inc", apex: "inc" }, ""],
  ["extra_call_line", "Extra call line", 2500, { core: 2, nova: 5, apex: 10 }, "One more call at the same time"],
  // no Extra location: locations aren't offered yet (the built step shows it as "Not offered yet", addonsRules.js; review nit on #855)
  ["call_intelligence", "Call intelligence", 2500, { core: 1, nova: 1, apex: "inc" }, ""],
  ["toll_free_number", "Toll free number", 1900, { core: 1, nova: 1, apex: 1 }, ""],
];
const AUTOMATION = [
  ["follow_up_plus_pack", "Follow up Plus pack (6 automations)", 1900, { core: 1, nova: "inc", apex: "inc" }, ""],
  ["win_back_recall_pack", "Win back and recall pack (7 automations)", 2900, { core: 1, nova: "inc", apex: "inc" }, ""],
  ["single_automation", "Single automation", 700, { core: 0, nova: 0, apex: "inc" }, ""],
];
const PACKS = [
  ["minutes_100", "100 minutes", 3000, { core: 0, nova: 0, apex: 0 }, ""], ["minutes_250", "250 minutes", 7000, { core: 0, nova: 0, apex: 0 }, ""],
  ["texts_500", "500 texts", 1800, { core: 0, nova: 0, apex: 0 }, ""], ["emails_10000", "10,000 emails", 1000, { core: 0, nova: 0, apex: 0 }, ""],
];
const GROUPS = [["service", "Service add ons", "Monthly", SERVICES], ["automation", "Automation packs", "Monthly", AUTOMATION], ["packs", "Usage packs", "Paid once. Each pack lasts 90 days and never carries over.", PACKS]];
const PLANS = { core: ["Core", 23900], nova: ["Nova", 49900], apex: ["Apex", 109900] };
const STATES = [["ready", "Usual"], ["loading", "Working out the total"], ["quoteFail", "Total didn't load"], ["refused", "Refused"], ["saved", "Saved"]];

function Switcher({ value, onChange, options, label }) {
  return (
    <div role="group" aria-label={label} className="tw:flex tw:flex-wrap tw:gap-1.5">
      {options.map(([k, t]) => <Button key={k} size="sm" variant={value === k ? "default" : "outline"} onClick={() => onChange(k)}>{t}</Button>)}
    </div>
  );
}

function Qty({ name, value, max, onChange }) {
  return (
    <div className="tw:flex tw:items-center tw:gap-1" role="group" aria-label={`${name}, quantity`}>
      <Button variant="outline" size="icon" aria-label={`One fewer ${name}`} disabled={value <= 0} onClick={() => onChange(value - 1)}><Icon name="remove" size="sm" /></Button>
      <output className="tw:w-8 tw:text-center tw:text-sm tw:font-medium">{value}</output>
      <Button variant="outline" size="icon" aria-label={`One more ${name}`} disabled={max > 0 && value >= max} onClick={() => onChange(value + 1)}><Icon name="add" size="sm" /></Button>
    </div>
  );
}

function Group({ items, plan, sel, setSel, once }) {
  return (
    <ItemGroup className="tw:gap-0">
      {items.map(([code, name, cents, per, about]) => {
        const rule = per[plan]; const q = sel[code] ?? 0;
        const stepper = typeof rule === "number" && rule !== 1;
        return (
          <Item key={code} size="sm" className="tw:rounded-none tw:border-x-0 tw:border-t-0 tw:border-b-border tw:px-0 tw:py-3 tw:last:border-b-0">
            <ItemContent className="tw:min-w-0">
              <ItemTitle className="tw:flex-wrap">{name}</ItemTitle>
              <ItemDescription className="tw:line-clamp-none">
                {rule === "inc" ? "Included in the plan" : rule === "na" ? "Not on this plan" : `${$(cents)}${once ? " each" : " a month"}${typeof rule === "number" && rule > 1 ? `, up to ${rule}` : ""}`}{about ? `. ${about}` : ""}
              </ItemDescription>
            </ItemContent>
            <ItemActions>
              {rule === "inc" ? <StatusBadge tone="success">Included</StatusBadge>
                : rule === "na" ? <StatusBadge tone="neutral">Not on {PLANS[plan][0]}</StatusBadge>
                  : stepper ? <Qty name={name} value={q} max={rule} onChange={(n) => setSel({ ...sel, [code]: Math.max(0, n) })} />
                    : <Button variant={q ? "default" : "outline"} size="sm" aria-pressed={q > 0} onClick={() => setSel({ ...sel, [code]: q ? 0 : 1 })}>{q ? "Added" : "Add"}</Button>}
            </ItemActions>
          </Item>
        );
      })}
    </ItemGroup>
  );
}

// what the chosen plan charges for: never an add on it includes or doesn't offer, and never past its limit, also when
// the plan changes after something was added (CodeAnt on #855) [name, quantity, cents]
const charged = (items, plan, sel) => items.flatMap(([c, n, cents, per]) => {
  const rule = per[plan];
  if (rule === "inc" || rule === "na") return [];
  const q = Math.min(sel[c] ?? 0, rule > 0 ? rule : Infinity);
  return q > 0 ? [[n, q, cents * q]] : [];
});

function Summary({ plan, sel, state }) {
  const monthly = charged([...SERVICES, ...AUTOMATION], plan, sel);
  const once = charged(PACKS, plan, sel);
  const [planName, fee] = PLANS[plan];
  const m = fee + monthly.reduce((s, l) => s + l[2], 0);
  const o = once.reduce((s, l) => s + l[2], 0);
  return (
    <Card className="tw:lg:sticky tw:lg:top-4">
      <CardHeader><CardTitle>Each month</CardTitle><CardDescription>From the price list. Nothing is charged: payments aren't connected yet.</CardDescription></CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-3">
        {state === "loading" ? <p className="tw:m-0 tw:text-sm tw:text-muted-foreground" role="status">Working out the total…</p>
          : state === "quoteFail" ? <Alert variant="destructive"><AlertTitle>The total couldn't be worked out.</AlertTitle><AlertDescription>The add ons can still be saved. <Button variant="link" size="sm" className="tw:h-auto tw:p-0">Try again</Button></AlertDescription></Alert>
            : (<>
              <dl className="tw:m-0 tw:grid tw:gap-2 tw:text-sm">
                <div className="tw:flex tw:justify-between tw:gap-4"><dt>{planName} plan</dt><dd className="tw:m-0">{$(fee)}</dd></div>
                {monthly.map(([n, q, c]) => <div key={n} className="tw:flex tw:justify-between tw:gap-4"><dt className="tw:text-muted-foreground">{n}{q > 1 ? ` x ${q}` : ""}</dt><dd className="tw:m-0">{$(c)}</dd></div>)}
              </dl>
              <Separator />
              <div className="tw:flex tw:items-baseline tw:justify-between"><span className="tw:text-sm tw:font-medium">Monthly total</span><span className="tw:text-2xl tw:font-semibold">{$(m)}</span></div>
              {once.length > 0 && (<>
                <Separator />
                <dl className="tw:m-0 tw:grid tw:gap-2 tw:text-sm">
                  {once.map(([n, q, c]) => <div key={n} className="tw:flex tw:justify-between tw:gap-4"><dt className="tw:text-muted-foreground">{n}{q > 1 ? ` x ${q}` : ""}, paid once</dt><dd className="tw:m-0">{$(c)}</dd></div>)}
                </dl>
                <div className="tw:flex tw:items-baseline tw:justify-between"><span className="tw:text-sm tw:font-medium">First month</span><span className="tw:text-lg tw:font-semibold">{$(m + o)}</span></div>
              </>)}
            </>)}
      </CardContent>
      <CardFooter><p className="tw:m-0 tw:text-[13px] tw:text-muted-foreground">Add ons can be changed later from the business page.</p></CardFooter>
    </Card>
  );
}

export function KitAddonsStep() {
  const [layout, setLayout] = useState("A");
  const [plan, setPlan] = useState("core");
  const [state, setState] = useState("ready");
  const [sel, setSel] = useState({ extra_phone_number: 1, call_recordings: 1, texts_500: 2 });
  const groups = GROUPS.map(([key, title, note, items]) => (
    <Card key={key}>
      <CardHeader><CardTitle>{title}</CardTitle><CardDescription>{note}</CardDescription></CardHeader>
      <CardContent><Group items={items} plan={plan} sel={sel} setSel={setSel} once={key === "packs"} /></CardContent>
    </Card>
  ));
  return (
    <div className="tw:flex tw:flex-col tw:gap-6">
      <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-4 tw:rounded-[var(--zella-radius-card)] tw:border tw:border-dashed tw:border-border tw:p-3">
        <span className="tw:text-sm tw:font-medium">Mockup</span>
        <Switcher label="Layout" value={layout} onChange={setLayout} options={[["A", "A: list and summary"], ["B", "B: tabs"]]} />
        <Switcher label="Plan" value={plan} onChange={setPlan} options={[["core", "Core"], ["nova", "Nova"], ["apex", "Apex"]]} />
        <Switcher label="State" value={state} onChange={setState} options={STATES} />
      </div>
      <header className="tw:flex tw:flex-col tw:gap-1">
        <h2 className="tw:m-0 tw:text-xl tw:font-semibold">Add ons</h2>
        <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">What Example Salon wants on top of {PLANS[plan][0]}. Only what {PLANS[plan][0]} allows can be added; what it includes is marked.</p>
      </header>
      {state === "refused" && <Alert variant="destructive"><AlertTitle>Core allows up to 2 extra phone numbers. Remove one to save. Nothing was saved.</AlertTitle></Alert>}
      {state === "saved" && <Alert><AlertTitle>Saved. Nothing is charged until payments are connected.</AlertTitle></Alert>}
      {layout === "A" ? (
        <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_320px]">
          <div className="tw:flex tw:flex-col tw:gap-6">{groups}</div>
          <Summary plan={plan} sel={sel} state={state} />
        </div>
      ) : (
        <>
          <Summary plan={plan} sel={sel} state={state} />
          <Tabs defaultValue="service" className="tw:gap-4">
            <TabsList className="tw:h-auto tw:flex-wrap">{GROUPS.map(([k, t]) => <TabsTrigger key={k} value={k}>{t}</TabsTrigger>)}</TabsList>
            {GROUPS.map(([k], i) => <TabsContent key={k} value={k}>{groups[i]}</TabsContent>)}
          </Tabs>
        </>
      )}
      <div className="tw:flex tw:justify-end tw:gap-2"><Button variant="outline">Back</Button><Button>Save and continue</Button></div>
    </div>
  );
}
