// Mock-up (built 16 Dec 2026 as layout B: ReceptionistTab and LiveSectionEdit; this page now shows the real one): editing a LIVE business from its own business page (owner, 16 Dec 2026: "if the live business setup changes so
// they should have their own screens there"; "yes"). Built on the business page approved on 13 Dec (#804, KitBusinessProfile)
// with the real AI receptionist tab (#816, ReceptionistTab). Today, every Edit opens "Edit a live business?" and then the
// whole setup wizard. Proposed: A, each section's Edit opens its own side panel (Sheet) with that section's fields only; B, the
// tab itself turns into that section's form, with the page header and tabs kept. Both say the business is live, that a save
// reaches the next call, and that it is recorded in Activity; the same database rules as the setup steps decide every save.
// Not part of the app: shown at /dev/mockups/business-live-edit.
import { useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Field, FieldDescription, FieldGroup, FieldLabel } from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Sheet, SheetContent, SheetDescription, SheetFooter, SheetHeader, SheetTitle } from "@/components/ui/sheet";
import { Switch } from "@/components/ui/switch";
import { Textarea } from "@/components/ui/textarea";
import { Icon } from "@/Icon";
import ReceptionistTab from "../business/ReceptionistTab.jsx";
import { CloseButton, Popup } from "../ui/Popup";
import { Tag, What } from "../ui/PopupParts";
import { KitBusinessProfile } from "./KitBusinessProfile.jsx";

const STATES = [["ready", "Usual"], ["saving", "Saving"], ["saved", "Saved"], ["refused", "Refused"], ["notlive", "Not live yet"]];
const OVERVIEW = 0;
const RECEPTIONIST = 4;

function Switcher({ value, onChange, options, label }) {
  return (
    <div role="group" aria-label={label} className="tw:flex tw:flex-wrap tw:gap-1.5">
      {options.map(([k, t]) => <Button key={k} size="sm" variant={value === k ? "default" : "outline"} onClick={() => onChange(k)}>{t}</Button>)}
    </div>
  );
}

const TIMES = ["6:00 AM", "7:00 AM", "8:00 AM", "9:00 AM", "12:00 PM", "1:00 PM", "5:00 PM", "6:00 PM", "8:00 PM"];
function Time({ id, value, label }) {
  return <NativeSelect id={id} aria-label={label} defaultValue={value} className="tw:w-32">{TIMES.map((t) => <NativeSelectOption key={t}>{t}</NativeSelectOption>)}</NativeSelect>;
}
const DAYS = [["Monday", "7:00 AM", "6:00 PM"], ["Tuesday", "7:00 AM", "6:00 PM"], ["Wednesday", "7:00 AM", "6:00 PM"], ["Thursday", "7:00 AM", "6:00 PM"],
  ["Friday", "7:00 AM", "6:00 PM"], ["Saturday", "8:00 AM", "12:00 PM"], ["Sunday", null, null]];

function SwitchRow({ id, label, on }) {
  return (
    <div className="tw:flex tw:min-h-11 tw:items-center tw:justify-between tw:gap-3">
      <label htmlFor={id} className="tw:text-sm">{label}</label><Switch id={id} defaultChecked={on} />
    </div>
  );
}

// each section's own fields: the same parts and rules as its setup step, nothing else
const PARTS = {
  identity: ["Identity and voice", "How the AI receptionist introduces itself.", () => (
    <FieldGroup>
      <Field><FieldLabel htmlFor="le-name">Name</FieldLabel><Input id="le-name" defaultValue="Ava" /></Field>
      <Field><FieldLabel htmlFor="le-tone">Personality</FieldLabel><NativeSelect id="le-tone" defaultValue="Friendly"><NativeSelectOption>Professional</NativeSelectOption><NativeSelectOption>Friendly</NativeSelectOption><NativeSelectOption>Warm</NativeSelectOption></NativeSelect></Field>
      <Field><FieldLabel htmlFor="le-greet">Greeting</FieldLabel><Textarea id="le-greet" rows={3} defaultValue="Thanks for calling Example Pipe Pros, this is Ava. How can I help?" /><FieldDescription>The first thing callers hear.</FieldDescription></Field>
    </FieldGroup>
  )],
  about: ["About and hours", "What the AI receptionist may say about the business, and when it is open.", () => (
    <FieldGroup>
      <Field><FieldLabel htmlFor="le-about">Description</FieldLabel><Textarea id="le-about" rows={3} defaultValue="Family plumbing company in Austin. Drains, water heaters and leak repairs for homes and small shops." /></Field>
      <Field><FieldLabel htmlFor="le-area">Service area</FieldLabel><Input id="le-area" defaultValue="Austin and Round Rock" /></Field>
      <div className="tw:flex tw:flex-col tw:gap-1">
        <span className="tw:text-sm tw:font-medium">Hours</span>
        {DAYS.map(([d, o, c]) => (
          <div key={d} className="tw:flex tw:min-h-11 tw:flex-wrap tw:items-center tw:gap-3">
            <span className="tw:w-24 tw:text-sm">{d}</span><Switch defaultChecked={Boolean(o)} aria-label={`Open on ${d}`} />
            {o ? <><Time value={o} label={`${d} opens`} /><span className="tw:text-sm tw:text-muted-foreground">to</span><Time value={c} label={`${d} closes`} /></> : <span className="tw:text-sm tw:text-muted-foreground">Closed</span>}
          </div>
        ))}
      </div>
    </FieldGroup>
  )],
  services: ["Services", "What the AI receptionist offers and books.", () => (
    <FieldGroup>
      {[["Drain cleaning", "$149", "1 hour"], ["Water heater repair", "", "2 hours"]].map(([n, p, d], i) => (
        <div key={n} className="tw:grid tw:gap-3 tw:rounded-[var(--zella-radius-card)] tw:border tw:p-3 tw:sm:grid-cols-[2fr_1fr_1fr]">
          <Field><FieldLabel htmlFor={`le-s${i}`}>Name</FieldLabel><Input id={`le-s${i}`} defaultValue={n} /></Field>
          <Field><FieldLabel htmlFor={`le-p${i}`}>Price</FieldLabel><Input id={`le-p${i}`} defaultValue={p} placeholder="Not set" /></Field>
          <Field><FieldLabel htmlFor={`le-d${i}`}>Length</FieldLabel><Input id={`le-d${i}`} defaultValue={d} /></Field>
        </div>
      ))}
      <Button variant="outline" className="tw:self-start"><Icon name="add" size="sm" /> Add a service</Button>
    </FieldGroup>
  )],
  faqs: ["FAQs", "Approved answers the AI receptionist may give.", () => (
    <FieldGroup>
      <Field><FieldLabel htmlFor="le-q">Question</FieldLabel><Input id="le-q" defaultValue="Do you charge for a quote?" /></Field>
      <Field><FieldLabel htmlFor="le-a">Answer</FieldLabel><Textarea id="le-a" rows={2} defaultValue="No, quotes are free in our service area." /></Field>
      <Button variant="outline" className="tw:self-start"><Icon name="add" size="sm" /> Add a question</Button>
    </FieldGroup>
  )],
  policies: ["Policies", "What the AI receptionist tells callers about your terms.", () => (
    <FieldGroup>
      <Field><FieldLabel htmlFor="le-cancel">Cancellation</FieldLabel><Textarea id="le-cancel" rows={2} defaultValue="Cancel up to 2 hours before at no charge." /></Field>
    </FieldGroup>
  )],
  rules: ["Rules", "What it may do, when it hands over, and what it must never do.", () => (
    <FieldGroup>
      <div><span className="tw:text-sm tw:font-medium">It may</span>
        <SwitchRow id="le-r1" label="Answer questions" on /><SwitchRow id="le-r2" label="Book appointments" on /><SwitchRow id="le-r3" label="Take messages" on /></div>
      <div><span className="tw:text-sm tw:font-medium">It hands over to Dan when</span>
        <SwitchRow id="le-h1" label="The caller asks for a person" on /><SwitchRow id="le-h2" label="It is an emergency" on /></div>
      <Field><FieldLabel htmlFor="le-never">It must never</FieldLabel><Input id="le-never" defaultValue="Quote a price for gas work" /></Field>
    </FieldGroup>
  )],
  info: ["Business information", "The business's own details.", () => (
    <FieldGroup>
      <Field><FieldLabel htmlFor="le-legal">Legal name</FieldLabel><Input id="le-legal" defaultValue="Example Pipe Pros LLC" /></Field>
      <Field><FieldLabel htmlFor="le-email">Business email</FieldLabel><Input id="le-email" type="email" defaultValue="office@example.com" /></Field>
      <Field><FieldLabel htmlFor="le-phone">Business phone</FieldLabel><Input id="le-phone" type="tel" defaultValue="(512) 555 0100" /></Field>
      <Field><FieldLabel htmlFor="le-web">Website</FieldLabel><Input id="le-web" defaultValue="example.com" /></Field>
    </FieldGroup>
  )],
};
const INFO = [["Legal name", "Example Pipe Pros LLC"], ["Industry", "Plumbing"], ["Time zone", "America/New_York"], ["Business email", "office@example.com"],
  ["Business phone", "(512) 555 0100"], ["Website", "example.com"], ["Address", "Austin, TX"]];
// the order the AI receptionist tab draws its Edit buttons in, per setup step
const ORDER = { receptionist: ["identity", "faqs", "policies", "rules"], operations: ["about", "services"] };
const REFUSED = { about: "Monday closes before it opens. Pick a closing time after 7:00 AM. Nothing was saved." };

function LiveNote({ live }) {
  return live
    ? <Alert><Icon name="info" size="sm" /><AlertTitle className="tw:line-clamp-none">Example Pipe Pros is live.</AlertTitle><AlertDescription>A saved change reaches the next call. It is recorded in Activity with who made it.</AlertDescription></Alert>
    : <Alert><Icon name="info" size="sm" /><AlertTitle className="tw:line-clamp-none">Not live yet.</AlertTitle><AlertDescription>Changes are saved to the setup draft.</AlertDescription></Alert>;
}

function SaveState({ state, name, live }) {
  if (state === "saving") return <p className="tw:m-0 tw:text-sm tw:text-muted-foreground" role="status">Saving…</p>;
  if (state === "saved") return <p className="tw:m-0 tw:text-sm tw:text-muted-foreground" role="status">{live ? "Saved. The next call uses it. Recorded in Activity." : "Saved to the setup draft."}</p>;
  if (state === "refused") return <Alert variant="destructive"><Icon name="error" size="sm" /><AlertTitle className="tw:line-clamp-none">{REFUSED[name] ?? "That wasn't saved. Nothing was changed. Try again."}</AlertTitle></Alert>;
  return null;
}

function SaveButtons({ state, onCancel }) {
  return <><Button variant="outline" className="tw:min-h-11" onClick={onCancel}>Cancel</Button><Button className="tw:min-h-11" disabled={state === "saving"}>{state === "saving" ? "Saving…" : "Save changes"}</Button></>;
}

// sample data for the real AI receptionist tab (#816's ReceptionistTab): test data only
const B = { id: "20000000-0000-4000-8000-000000000009", name: "Example Pipe Pros", onboarding_status: "active" };
const R = { name: "Ava", personality: "friendly", status: "active", capabilities: ["answer_questions", "answer_calls", "book_appointments", "take_messages"] };
const KB = {
  about: "Family plumbing company in Austin. Drains, water heaters and leak repairs for homes and small shops.", service_area: "Austin and Round Rock",
  hours: { mon: { open: "07:00", close: "18:00" }, tue: { open: "07:00", close: "18:00" }, wed: { open: "07:00", close: "18:00" }, thu: { open: "07:00", close: "18:00" },
    fri: { open: "07:00", close: "18:00" }, sat: { open: "08:00", close: "12:00" }, sun: { closed: true } },
  services: [{ name: "Drain cleaning", price: "$149", duration: "1 hour", description: "Kitchen and bathroom drains." }, { name: "Water heater repair", price: "", duration: "2 hours", description: "" }],
  faqs: [{ question: "Do you charge for a quote?", answer: "No, quotes are free in our service area." }], policies: { cancellation: "Cancel up to 2 hours before at no charge." },
  restrictions: ["Never quote a price for gas work"],
};
const ESC = { triggers: ["caller_asks_for_person", "emergency"], transfer_to: { type: "owner", name: "Dan", phone: "+15125550170" } };
const VOICE = { language: "en", greeting: "Thanks for calling Example Pipe Pros, this is Ava. How can I help?" };
const TERMS = { services: "Services", service: "Service", customers: "Customers" };

export function KitLiveEdit() {
  const [layout, setLayout] = useState("A");
  const [state, setState] = useState("ready");
  const [tab, setTab] = useState(RECEPTIONIST);
  const [panel, setPanel] = useState(null);
  const [warn, setWarn] = useState(false);
  const live = state !== "notlive";
  const now = layout === "now";
  const part = panel ? PARTS[panel] : null;
  const close = () => setPanel(null);
  const open = (name) => (now ? setWarn(true) : setPanel(name));
  const pickTab = (i) => { setTab(i); setPanel(null); };

  // the tab's own Edit buttons, in the order it draws them; Today they say Edit in setup and lead to the live warning
  const seen = { receptionist: 0, operations: 0 };
  const edit = (step, text = "Edit", kit = false) => {
    const list = ORDER[step] ?? ["identity"];
    const name = list[seen[step]++ % list.length];
    return <Button type="button" variant={kit ? "outline" : "ghost"} size="sm" className="tw:min-h-11" onClick={() => open(name)}>{now ? text : "Edit"}</Button>;
  };

  // B: the section's form takes the tab's place, under the same header and tabs
  const formCard = part && (
    <Card>
      <CardHeader>
        <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">{part[0]}</h2></CardTitle>
        <CardDescription>{part[1]}</CardDescription>
        <CardAction><Button variant="ghost" size="sm" className="tw:min-h-11" onClick={close}><Icon name="arrow_back" size="sm" /> Back</Button></CardAction>
      </CardHeader>
      <CardContent className="tw:flex tw:max-w-2xl tw:flex-col tw:gap-5">
        <LiveNote live={live} />
        {part[2]()}
        <SaveState state={state} name={panel} live={live} />
      </CardContent>
      <CardFooter className="tw:justify-end tw:gap-2 tw:border-t"><SaveButtons state={state} onCancel={close} /></CardFooter>
    </Card>
  );

  const infoCard = layout === "B" && panel === "info" ? formCard : (
    <Card>
      <CardHeader>
        <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">Business information</h2></CardTitle>
        <CardAction><Button variant="ghost" size="sm" className="tw:min-h-11" onClick={() => open("info")}>{now ? "Edit in setup" : "Edit"}</Button></CardAction>
      </CardHeader>
      <CardContent>
        <dl className="tw:m-0 tw:grid tw:grid-cols-[auto_1fr] tw:gap-x-4 tw:gap-y-2 tw:text-sm">
          {INFO.map(([k, v]) => <div key={k} className="tw:contents"><dt className="tw:text-muted-foreground">{k}</dt><dd className="tw:m-0">{v}</dd></div>)}
        </dl>
      </CardContent>
    </Card>
  );

  let body;
  if (tab === RECEPTIONIST) {
    body = layout === "B" && part ? formCard : (
      <ReceptionistTab data={{}} b={live ? B : { ...B, onboarding_status: "ai_setup" }} r={R} kb={KB} esc={ESC} voice={VOICE} term={(k) => TERMS[k] ?? k}
        businessId={B.id} checks={[]} canManage isCancelled={false} setupDone onOpenSetup={() => null} edit={edit} />
    );
  } else if (tab !== OVERVIEW) {
    body = <Card><CardHeader><CardDescription>This tab isn't part of the mockup. Open Overview or AI receptionist.</CardDescription></CardHeader></Card>;
  }

  // Today the header keeps Edit setup; proposed, a live business edits each section where it is shown
  const headerAction = now
    ? <Button variant="outline" className="tw:min-h-11" onClick={() => setWarn(true)}><Icon name="edit" size="sm" /> Edit setup</Button>
    : live ? null : <Button className="tw:min-h-11"><Icon name="edit" size="sm" /> Continue setup</Button>;

  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-4 tw:rounded-[var(--zella-radius-card)] tw:border tw:border-dashed tw:border-border tw:p-3">
        <span className="tw:text-sm tw:font-medium">Mockup</span>
        <Switcher label="Layout" value={layout} onChange={(v) => { setLayout(v); setPanel(null); }} options={[["now", "Today"], ["A", "A: side panel"], ["B", "B: in the tab"]]} />
        <Switcher label="State" value={state} onChange={setState} options={STATES} />
      </div>
      <KitBusinessProfile live={live} tab={tab} onTab={pickTab} body={body} headerAction={headerAction} infoCard={infoCard} />

      {warn && (
        <Popup size="narrow" tint="calm" icon="task_alt" title="Edit a live business?" onClose={() => setWarn(false)}
          eyebrow={<span>{B.name}</span>} sub={<Tag tone="on">Live now</Tag>}
          footer={<><CloseButton>Go back</CloseButton><span className="zp-sp" /><button type="button" className="zp-btn" onClick={() => setWarn(false)}>Open setup</button></>}>
          <What items={[["info", "This business is live. What you save in setup, including the AI receptionist, applies from its next call."]]} />
        </Popup>
      )}
      <Sheet open={layout === "A" && Boolean(part)} onOpenChange={(o) => { if (!o) close(); }}>
        <SheetContent className="tw:w-full tw:overflow-y-auto tw:sm:max-w-xl">
          {part && (<>
            <SheetHeader><SheetTitle>{part[0]}</SheetTitle><SheetDescription>{part[1]}</SheetDescription></SheetHeader>
            <div className="tw:flex tw:flex-col tw:gap-5 tw:px-4">
              <LiveNote live={live} />
              {part[2]()}
              <SaveState state={state} name={panel} live={live} />
            </div>
            <SheetFooter className="tw:flex-row tw:justify-end"><SaveButtons state={state} onCancel={close} /></SheetFooter>
          </>)}
        </SheetContent>
      </Sheet>
    </div>
  );
}
