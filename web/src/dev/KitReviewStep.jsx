// Mock-up: Create a business, Review (the last step), from the owner's shadcn UI Kit. Two layouts: A, the checklist by
// the rail's groups with a Finish card beside it (what blocks finishing, what happens, the readiness ladder); B, what
// blocks finishing first, then the checklist, with the Finish bar at the bottom. Not part of the app: shown at
// /dev/mockups/create-review-kit.
import { useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Item, ItemActions, ItemContent, ItemDescription, ItemGroup, ItemTitle } from "@/components/ui/item";
import { Separator } from "@/components/ui/separator";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";

const ROWS = [
  ["Business", [["Business information", "Example Salon, Beauty and Salon, Oak Park, Illinois. Central time", "done", true], ["Plan and pricing", "Nova, $499 a month. Saved", "done", true]]],
  ["Owner", [["Owner and verification", "Maria Lopez, maria@example.com", "done", true], ["Documents", "Business registration uploaded. The owner's photo ID is missing", "todo", true]]],
  ["Phone number", [["Phone number", "New Zella Voice number, Google Calendar", "done", false], ["Fallback number", "Not saved. Where calls go when the AI receptionist can't take them", "todo", true], ["Texting registration", "Details collected, waiting for approval", "optional", false]]],
  ["AI receptionist", [["AI receptionist", "Ava, English, Professional tone", "done", true], ["Hours and services", "6 open days, 3 services", "done", true], ["Stylists", "2 people", "optional", false]]],
  ["Before calls", [["Automations", "9 turned on (paused until go live)", "done", false], ["Add ons", "Extra phone number, Call intelligence", "optional", false]]],
];
const BLOCKERS = [["Save the fallback number.", "Phone number"], ["Upload the required documents.", "Owner"]];
const RUNGS = ["Saved", "Setup complete", "Connections verified", "Ready", "Live"];
const STATES = [["blocked", "2 to do"], ["ready", "Ready to finish"], ["planFail", "Plan didn't load"], ["finishing", "Finishing"], ["done", "Invitation sent"]];
const BADGE = { done: ["success", "Done"], attention: ["warning", "Waiting for review"], todo: ["danger", "Needs attention"], optional: ["neutral", "Optional"] };

function Switcher({ value, onChange, options, label }) {
  return (
    <div role="group" aria-label={label} className="tw:flex tw:flex-wrap tw:gap-1.5">
      {options.map(([k, t]) => <Button key={k} size="sm" variant={value === k ? "default" : "outline"} onClick={() => onChange(k)}>{t}</Button>)}
    </div>
  );
}

function Checklist({ state }) {
  return (
    <Card>
      <CardHeader><CardTitle>Setup checklist</CardTitle><CardDescription>Required items must be done. Everything else can be finished later by you or the business owner.</CardDescription></CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-5">
        {ROWS.map(([group, rows]) => (
          <section key={group} aria-label={group}>
            <h4 className="tw:m-0 tw:mb-1 tw:text-[13px] tw:font-medium tw:uppercase tw:tracking-wide tw:text-muted-foreground">{group}</h4>
            <ItemGroup className="tw:gap-0">
              {rows.map(([title, detail, st, required]) => {
                const s = state === "ready" && st === "todo" ? "done" : state === "ready" && st === "attention" ? "done" : st;
                const [tone, word] = BADGE[s];
                return (
                  <Item key={title} size="sm" className="tw:rounded-none tw:border-x-0 tw:border-t-0 tw:border-b-border tw:px-0 tw:py-3 tw:last:border-b-0">
                    <ItemContent className="tw:min-w-0">
                      <ItemTitle className="tw:flex-wrap">{title}<StatusBadge tone={tone}>{word}</StatusBadge>{required && s !== "done" && <span className="tw:text-[13px] tw:font-normal tw:text-muted-foreground">Required</span>}</ItemTitle>
                      <ItemDescription className="tw:line-clamp-none">{s === "done" && st === "todo" ? "(512) 555 0170" : detail}</ItemDescription>
                    </ItemContent>
                    <ItemActions><Button variant="outline" size="sm" aria-label={`Edit ${title.toLowerCase()}`}>Edit</Button></ItemActions>
                  </Item>
                );
              })}
            </ItemGroup>
          </section>
        ))}
      </CardContent>
    </Card>
  );
}

function FinishCard({ state, bar = false }) {
  const blocked = state === "blocked" || state === "planFail";
  const button = (
    <Button className="tw:w-full tw:sm:w-auto" disabled={blocked || state === "finishing" || state === "done"} aria-describedby={blocked ? "mk-why" : undefined}>
      {state === "finishing" ? "Finishing…" : state === "done" ? "Invitation sent" : "Finish and send invitation"}
    </Button>
  );
  if (bar) return <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:rounded-[var(--zella-radius-card)] tw:border tw:border-border tw:bg-card tw:p-4"><span className="tw:text-sm">{blocked ? "Finish when the 2 items above are done." : "Everything required is done."}</span>{button}</div>;
  return (
    <Card className="tw:lg:sticky tw:lg:top-4">
      <CardHeader><CardTitle>{blocked ? "2 to do before finishing" : state === "done" ? "Setup finished" : "Ready to finish"}</CardTitle>
        <CardDescription>Finishing sends Maria Lopez the invitation email. The workspace then opens with its industry's modules and words.</CardDescription></CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-4">
        {state === "planFail" && <Alert variant="destructive"><AlertTitle>The saved plan couldn't be checked, so the owner can't be invited yet.</AlertTitle><AlertDescription><Button variant="link" size="sm" className="tw:h-auto tw:p-0">Try again</Button></AlertDescription></Alert>}
        {state === "blocked" && (
          <ul id="mk-why" className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0">
            {BLOCKERS.map(([t, step]) => <li key={t} className="tw:flex tw:items-center tw:justify-between tw:gap-3 tw:text-sm"><span className="tw:flex tw:items-center tw:gap-2"><Icon name="priority_high" size="sm" />{t}</span><Button variant="outline" size="sm">Open {step}</Button></li>)}
          </ul>
        )}
        {state === "done" && <Alert><AlertTitle>The invitation was sent to maria@example.com.</AlertTitle></Alert>}
        <Separator />
        <div>
          <p className="tw:m-0 tw:mb-2 tw:text-sm tw:font-medium">Readiness</p>
          <ol className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-1.5 tw:p-0">
            {RUNGS.map((r, i) => {
              const at = state === "done" ? 1 : 0;
              return <li key={r} className={`tw:flex tw:items-center tw:gap-2 tw:text-sm ${i <= at ? "" : "tw:text-muted-foreground"}`}>{i <= at ? <Icon name="check" size="sm" /> : <span className="tw:inline-block tw:size-4" />}{r}</li>;
            })}
          </ol>
          <p className="tw:m-0 tw:mt-2 tw:text-[13px] tw:text-muted-foreground">Read from the business's real records. The AI receptionist stays off until its number and voice are set up and tested, and automations stay paused until the business goes live.</p>
        </div>
      </CardContent>
      <CardFooter>{button}</CardFooter>
    </Card>
  );
}

export function KitReviewStep() {
  const [layout, setLayout] = useState("A");
  const [state, setState] = useState("blocked");
  return (
    <div className="tw:flex tw:flex-col tw:gap-6">
      <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-4 tw:rounded-[var(--zella-radius-card)] tw:border tw:border-dashed tw:border-border tw:p-3">
        <span className="tw:text-sm tw:font-medium">Mockup</span>
        <Switcher label="Layout" value={layout} onChange={setLayout} options={[["A", "A: checklist and finish card"], ["B", "B: to do first"]]} />
        <Switcher label="State" value={state} onChange={setState} options={STATES} />
      </div>
      <header className="tw:flex tw:flex-col tw:gap-1">
        <h2 className="tw:m-0 tw:text-xl tw:font-semibold">Review</h2>
        <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Check Example Salon's setup, then send the owner the invitation.</p>
      </header>
      {layout === "A" ? (
        <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_340px]">
          <Checklist state={state} />
          <FinishCard state={state} />
        </div>
      ) : (
        <>
          {state === "blocked" && (
            <Alert variant="destructive">
              <AlertTitle>2 to do before the owner can be invited</AlertTitle>
              <AlertDescription>
                <ul className="tw:m-0 tw:mt-2 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0">
                  {BLOCKERS.map(([t, step]) => <li key={t} className="tw:flex tw:items-center tw:justify-between tw:gap-3"><span>{t}</span><Button variant="outline" size="sm">Open {step}</Button></li>)}
                </ul>
              </AlertDescription>
            </Alert>
          )}
          <Checklist state={state} />
          <FinishCard state={state} bar />
        </>
      )}
    </div>
  );
}
