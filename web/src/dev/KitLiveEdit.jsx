// Mock-up: editing a LIVE business from its business page (owner, 16 Dec 2026: "lets suppose ... if the live business
// setup changes so they should have their own screens there"; "yes start"). On the business page sections in #816's kit
// look, Edit no longer reopens the setup wizard. Two layouts: A, each section's Edit opens its own side panel (Sheet) with
// that section's fields and Save changes; B, the section card turns into a form in place, with Save and Cancel. Both say
// the business is live, that a save reaches the next call, and that it is recorded in Activity. The same database rules as
// the setup steps decide every save. Not part of the app: shown at /dev/mockups/business-live-edit.
import { useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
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

const STATES = [["ready", "Usual"], ["saving", "Saving"], ["saved", "Saved"], ["refused", "Refused"], ["notlive", "Not live yet"]];

function Switcher({ value, onChange, options, label }) {
  return (
    <div role="group" aria-label={label} className="tw:flex tw:flex-wrap tw:gap-1.5">
      {options.map(([k, t]) => <Button key={k} size="sm" variant={value === k ? "default" : "outline"} onClick={() => onChange(k)}>{t}</Button>)}
    </div>
  );
}

// the fields each section edits: the same parts and rules as its setup step
const FORMS = {
  identity: () => (
    <FieldGroup>
      <Field><FieldLabel htmlFor="le-name">Receptionist name</FieldLabel><Input id="le-name" defaultValue="Ava" /></Field>
      <Field><FieldLabel htmlFor="le-tone">Tone</FieldLabel><NativeSelect id="le-tone" defaultValue="Friendly"><NativeSelectOption>Professional</NativeSelectOption><NativeSelectOption>Friendly</NativeSelectOption><NativeSelectOption>Warm</NativeSelectOption></NativeSelect></Field>
      <Field><FieldLabel htmlFor="le-greet">Greeting</FieldLabel><Textarea id="le-greet" rows={3} defaultValue="Thanks for calling Example Pipe Pros, this is Ava. How can I help?" /><FieldDescription>The first thing callers hear.</FieldDescription></Field>
    </FieldGroup>
  ),
  hours: () => (
    <FieldGroup>
      {[["Monday", "7:00 AM", "6:00 PM", true], ["Saturday", "8:00 AM", "12:00 PM", true], ["Sunday", "", "", false]].map(([d, o, c, on]) => (
        <div key={d} className="tw:flex tw:flex-wrap tw:items-center tw:gap-3">
          <span className="tw:w-24 tw:text-sm tw:font-medium">{d}</span><Switch defaultChecked={on} aria-label={`${d} open`} />
          {on ? <span className="tw:text-sm">{o} to {c}</span> : <span className="tw:text-sm tw:text-muted-foreground">Closed</span>}
        </div>
      ))}
      <FieldDescription>Every day of the week, as on the Hours and services step.</FieldDescription>
    </FieldGroup>
  ),
  phone: () => (
    <FieldGroup>
      <Field><FieldLabel htmlFor="le-fb">Fallback number</FieldLabel><Input id="le-fb" defaultValue="(512) 555 0182" /><FieldDescription>Where calls go when the AI receptionist can't take them. A US number, not the line that forwards to Zella Voice.</FieldDescription></Field>
      <Field><FieldLabel htmlFor="le-tr">Transfer to</FieldLabel><Input id="le-tr" defaultValue="(512) 555 0170" /></Field>
    </FieldGroup>
  ),
};
const SECTIONS = [
  ["identity", "Identity and voice", "How the AI receptionist introduces itself.", [["Name", "Ava"], ["Tone", "Friendly"], ["Greeting", "Thanks for calling Example Pipe Pros, this is Ava. How can I help?"]]],
  ["hours", "Opening hours", "When the AI receptionist books and says the business is open.", [["Monday to Friday", "7:00 AM to 6:00 PM"], ["Saturday", "8:00 AM to 12:00 PM"], ["Sunday", "Closed"]]],
  ["phone", "Call routing", "Where calls go when a person is needed.", [["Fallback number", "(512) 555 0182"], ["Transfer to", "(512) 555 0170"]]],
];

function LiveNote({ live }) {
  return live
    ? <Alert><Icon name="info" size="sm" /><AlertTitle>Example Pipe Pros is live.</AlertTitle><AlertDescription>A saved change reaches the next call. It is recorded in Activity with who made it.</AlertDescription></Alert>
    : <Alert><AlertTitle>Not live yet.</AlertTitle><AlertDescription>Changes are saved to the setup draft; Continue setup opens the setup steps.</AlertDescription></Alert>;
}

function SaveState({ state, name }) {
  if (state === "saving") return <p className="tw:m-0 tw:text-sm tw:text-muted-foreground" role="status">Saving…</p>;
  if (state === "saved") return <p className="tw:m-0 tw:text-sm tw:text-muted-foreground" role="status">Saved. The next call uses it. Recorded in Activity.</p>;
  if (state === "refused") return <Alert variant="destructive"><AlertTitle className="tw:line-clamp-none">{name === "phone" ? "The fallback number must be a different line from the number that forwards to Zella Voice, or calls would loop. Nothing was saved." : "That wasn't saved. Nothing was changed."}</AlertTitle></Alert>;
  return null;
}

// sample data for the real AI receptionist page (#816's ReceptionistTab): test data only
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
// which of the mock-up's panels each section's Edit opens (the setup step it used to open, made a live panel)
const PANEL_OF = { receptionist: "identity", operations: "hours", integrations: "phone" };

export function KitLiveEdit() {
  const [layout, setLayout] = useState("A");
  const [state, setState] = useState("ready");
  const [panel, setPanel] = useState(null);
  const live = state !== "notlive";
  const part = SECTIONS.find(([k]) => k === panel);
  const b = live ? B : { ...B, onboarding_status: "ai_setup" };
  // the page's own Edit buttons: live, they open the section's panel here; not live yet, they stay Edit in setup
  const [warn, setWarn] = useState(false);
  // Today (layout "now"): the page as it is, Edit in setup, and the real live pop-up before the setup step opens
  const edit = (step, text = "Edit", kit = false) => layout === "now"
    ? <Button type="button" variant={kit ? "outline" : "ghost"} size="sm" onClick={() => setWarn(true)}>{text}</Button>
    : <Button type="button" variant={kit ? "outline" : "ghost"} size="sm" onClick={() => setPanel(PANEL_OF[step] ?? "identity")}>{live ? "Edit" : text}</Button>;
  return (
    <div className="tw:flex tw:flex-col tw:gap-6">
      <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-4 tw:rounded-[var(--zella-radius-card)] tw:border tw:border-dashed tw:border-border tw:p-3">
        <span className="tw:text-sm tw:font-medium">Mockup</span>
        <Switcher label="Layout" value={layout} onChange={setLayout} options={[["now", "Today"], ["A", "A: side panel"], ["B", "B: edit in place"]]} />
        <Switcher label="State" value={state} onChange={setState} options={STATES} />
      </div>
      <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">The real AI receptionist page from the business page (#816), with sample data. Only the Edit buttons change.</p>
      <ReceptionistTab data={{}} b={b} r={R} kb={KB} esc={ESC} voice={VOICE} term={(k) => TERMS[k] ?? k} businessId={B.id} checks={[]}
        canManage isCancelled={false} setupDone onOpenSetup={() => null} edit={edit} />
      {layout === "B" && panel && part && (
        <div className="tw:fixed tw:inset-x-4 tw:bottom-4 tw:z-50 tw:mx-auto tw:max-w-3xl tw:rounded-[var(--zella-radius-card)] tw:border tw:border-border tw:bg-card tw:p-4 tw:shadow-lg">
          <p className="tw:m-0 tw:mb-3 tw:text-sm tw:font-medium">{part[1]}: edited in place inside its card (shown here below the page for the mockup)</p>
          {FORMS[part[0]]()}
          <div className="tw:mt-3 tw:flex tw:justify-end tw:gap-2"><Button variant="outline" onClick={() => setPanel(null)}>Cancel</Button><Button>Save changes</Button></div>
        </div>
      )}
      {warn && (
        <Popup size="narrow" tint="calm" icon="task_alt" title="Edit a live business?" onClose={() => setWarn(false)}
          eyebrow={<span>{B.name}</span>} sub={<Tag tone="on">Live now</Tag>}
          footer={<><CloseButton>Go back</CloseButton><span className="zp-sp" /><button type="button" className="zp-btn" onClick={() => setWarn(false)}>Open setup</button></>}>
          <What items={[["info", "This business is live. What you save in setup, including the AI receptionist, applies from its next call."]]} />
        </Popup>
      )}
      <Sheet open={layout === "A" && Boolean(part)} onOpenChange={(o) => { if (!o) setPanel(null); }}>
        <SheetContent className="tw:w-full tw:overflow-y-auto tw:sm:max-w-xl">
          {part && (<>
            <SheetHeader><SheetTitle>{part[1]}</SheetTitle><SheetDescription>{part[2]}</SheetDescription></SheetHeader>
            <div className="tw:flex tw:flex-col tw:gap-5 tw:px-4">
              <LiveNote live={live} />
              {FORMS[part[0]]()}
              <SaveState state={state} name={part[0]} />
            </div>
            <SheetFooter><Button variant="outline" onClick={() => setPanel(null)}>Cancel</Button><Button disabled={state === "saving"}>{state === "saving" ? "Saving…" : "Save changes"}</Button></SheetFooter>
          </>)}
        </SheetContent>
      </Sheet>
    </div>
  );
}
