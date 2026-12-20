// Development only: the admin side of self sign-up for the owner's approval (/dev/mockups/admin-signup*). Every self
// sign-up waits here for a Zella Voice owner (owner answer b, D-320): no number is bought and nothing goes live until
// it is approved. The owner reviews the setup, chooses the business's AI setup and anything else needed, then
// approves, asks for changes or declines (a decline refunds everything, setup fee included, and sends the reason,
// D-323). Built from the owner's shadcn UI Kit: a list page (cards over a table, stacked
// rows on a phone), a review page with section cards, and a side panel (Sheet) for asking for changes. Example data
// only: made up businesses, emails partly hidden as the admin hides them.
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Field, FieldDescription, FieldGroup, FieldLabel } from "@/components/ui/field";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Sheet, SheetContent, SheetDescription, SheetFooter, SheetHeader, SheetTitle } from "@/components/ui/sheet";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { OwnerNote, TAP } from "./signup/SignupParts.jsx";

const EMPTY = "\u2013";   // an empty value (decision 317)

const SIGNUPS = [
  ["Example Pipe Pros", "Plumbing", "Nova, monthly", "Today, 2:31 PM", ["warning", "Waiting for ID"], ["info", "Waiting for review"], "Forward my number"],
  ["Example Glow Studio", "Beauty & Salon", "Core, monthly", "Today, 11:05 AM", ["success", "ID checked"], ["info", "Waiting for review"], "New number"],
  ["Example Cool Air", "HVAC", "Apex, yearly", "Yesterday, 4:48 PM", ["success", "ID checked"], ["warning", "Changes asked"], "Transfer my number"],
  ["Example Paws Care", "Pet Care & Veterinary", "Nova, yearly", "Dec 18, 9:12 AM", ["success", "ID checked"], ["success", "Approved"], "New number"],
  ["Example Fresh Clean", "Cleaning Services", "Core, monthly", "Dec 17, 3:20 PM", ["danger", "ID didn't match"], ["danger", "Declined"], "New number"],
];

export function AdminSignups() {
  return (
    <>
      <div className="tw:mb-6 tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-3">
        <div><h1 className="tw:text-[length:var(--zella-text-page)] tw:font-semibold">New signups</h1><p className="tw:mt-1 tw:text-muted-foreground">Businesses that signed themselves up. Nothing goes live and no number is bought until a Zella Voice owner approves.</p></div>
        <NativeSelect defaultValue="waiting" aria-label="Show"><NativeSelectOption value="waiting">Waiting for review</NativeSelectOption><NativeSelectOption value="changes">Changes asked</NativeSelectOption><NativeSelectOption value="all">All</NativeSelectOption></NativeSelect>
      </div>
      <div className="tw:mb-6 tw:grid tw:gap-4 tw:sm:grid-cols-4">
        {[["Waiting for review", "2"], ["Waiting for ID", "1"], ["Changes asked", "1"], ["Approved this month", "1"]].map(([l, v]) => (
          <Card key={l} className="tw:gap-1 tw:py-4"><CardContent><div className="tw:text-sm tw:text-muted-foreground">{l}</div><div className="tw:text-[length:var(--zella-text-kpi)] tw:font-semibold">{v}</div></CardContent></Card>
        ))}
      </div>
      <Card>
        <CardContent className="tw:hidden tw:md:block">
          <Table>
            <TableHeader><TableRow><TableHead>Business</TableHead><TableHead>Plan</TableHead><TableHead>Phone</TableHead><TableHead>Signed up</TableHead><TableHead>ID check</TableHead><TableHead>Status</TableHead><TableHead><span className="tw:sr-only">Open</span></TableHead></TableRow></TableHeader>
            <TableBody>
              {SIGNUPS.map(([b, ind, plan, when, id, st, phone]) => (
                <TableRow key={b}>
                  <TableCell><div className="tw:font-medium">{b}</div><div className="tw:text-sm tw:text-muted-foreground">{ind}</div></TableCell>
                  <TableCell>{plan}</TableCell><TableCell>{phone}</TableCell><TableCell>{when}</TableCell>
                  <TableCell><StatusBadge tone={id[0]}>{id[1]}</StatusBadge></TableCell><TableCell><StatusBadge tone={st[0]}>{st[1]}</StatusBadge></TableCell>
                  <TableCell className="tw:text-right"><Button variant="outline" className={TAP}>Review</Button></TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table>
        </CardContent>
        <CardContent className="tw:divide-y tw:divide-border tw:md:hidden">
          {SIGNUPS.map(([b, ind, plan, when, id, st]) => (
            <div key={b} className="tw:grid tw:gap-2 tw:py-3">
              <div className="tw:flex tw:items-start tw:justify-between tw:gap-2"><div><div className="tw:font-medium">{b}</div><div className="tw:text-sm tw:text-muted-foreground">{ind}, {plan}</div></div><StatusBadge tone={st[0]}>{st[1]}</StatusBadge></div>
              <div className="tw:flex tw:items-center tw:justify-between tw:gap-2"><span className="tw:text-sm tw:text-muted-foreground">{when}</span><StatusBadge tone={id[0]}>{id[1]}</StatusBadge></div>
              <Button variant="outline" className={TAP}>Review</Button>
            </div>
          ))}
        </CardContent>
      </Card>
      <OwnerNote>A signup waiting more than one business day raises an alert in the bell. Only the two Zella Voice owners approve; other admins can open and read a signup.</OwnerNote>
    </>
  );
}

const SECTIONS = [
  ["Business", [["Name", "Example Pipe Pros"], ["Industry", "Plumbing"], ["Location", "Austin, Texas, Central Time (from the device)"], ["Website", "examplepipepros.com"], ["Locations", "One"]]],
  ["Owner", [["Name", "Alex Rivera"], ["Email", "a•••@example.com, confirmed with a code"], ["Calls and recording", "Agreed Today, 2:12 PM"], ["Photo ID", "Driver's license, uploaded Today, 2:40 PM"], ["Name on ID", "Matches the account"]]],
  ["AI receptionist", [["Name and voice", "Ava, Marissa's voice"], ["Hours", "Suggested for plumbing: Mon to Fri 8 AM to 6 PM, Sat 9 AM to 1 PM"], ["Services", "5, from their website"], ["Urgent calls", "To the person on call"]]],
  ["Phone, from the setup checklist", [["Option", "Keep my number and forward calls"], ["Their number", "Partly hidden: •••0142"], ["Set up", "Today, 2:44 PM, after payment and the ID"], ["Zella Voice number", "Bought only after approval"]]],
  ["Plan and payment", [["Plan", "Nova, monthly, $499"], ["Setup fee", "$349"], ["Add ons", "Two way AI texting, Call recordings and transcripts"], ["Paid", "$886 today, card ending 4242"], ["Test call", "1 call, 1:12, Today, 2:47 PM, after payment"]]],
  ["After go live", [["Messaging", "Defaults: callbacks on, summary texts to the owner"], ["Integrations", EMPTY], ["Common questions and service area", "5 suggested answers; finished in their app"]]],
];

export function AdminSignupReview({ changes = false, decline = false }) {
  return (
    <>
      <div className="tw:mb-6 tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-3">
        <div>
          <Button variant="ghost" className={`tw:-ml-3 ${TAP}`}><Icon name="arrow_back" size="sm" />New signups</Button>
          <h1 className="tw:mt-1 tw:text-[length:var(--zella-text-page)] tw:font-semibold">Example Pipe Pros</h1>
          <p className="tw:mt-1 tw:text-muted-foreground">Signed up today at 2:31 PM, Central Time. Paid, ID uploaded, phone set up, test call made.</p>
        </div>
        <StatusBadge tone="info">Waiting for review</StatusBadge>
      </div>
      <div className="tw:grid tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_360px]">
        <div className="tw:grid tw:gap-4">
          {SECTIONS.map(([t, rows]) => (
            <Card key={t} className="tw:gap-3">
              <CardHeader><CardTitle>{t}</CardTitle>{t === "Owner" ? <CardAction><Button variant="outline" className={TAP}><Icon name="badge" size="sm" />View ID</Button></CardAction> : null}</CardHeader>
              <CardContent><dl className="tw:grid tw:gap-2 tw:text-sm">{rows.map(([k, v]) => <div key={k} className="tw:grid tw:grid-cols-[160px_minmax(0,1fr)] tw:gap-2"><dt className="tw:text-muted-foreground">{k}</dt><dd>{v}</dd></div>)}</dl></CardContent>
            </Card>
          ))}
        </div>
        <div className="tw:grid tw:h-fit tw:gap-4 tw:lg:sticky tw:lg:top-24">
          <Card>
            <CardHeader><CardTitle>Before approving</CardTitle><CardDescription>Your choices for this business.</CardDescription></CardHeader>
            <CardContent>
              <FieldGroup>
                <Field><FieldLabel htmlFor="ai-setup">AI setup</FieldLabel>
                  <NativeSelect id="ai-setup" defaultValue="standard" className="tw:w-full"><NativeSelectOption value="standard">Standard AI setup (the plan's default)</NativeSelectOption><NativeSelectOption value="enhanced">Enhanced AI setup</NativeSelectOption></NativeSelect>
                  <FieldDescription>Which AI setup answers this business's calls.</FieldDescription></Field>
                <Field><FieldLabel htmlFor="ad-num">Zella Voice number</FieldLabel><NativeSelect id="ad-num" defaultValue="512" className="tw:w-full"><NativeSelectOption value="512">Buy a 512 number at approval</NativeSelectOption><NativeSelectOption value="737">Buy a 737 number at approval</NativeSelectOption></NativeSelect></Field>
                <div className="tw:grid tw:gap-2 tw:text-sm">
                  {["ID matches the owner's name", "Business is real and in a launched industry", "Answers are safe to say on calls"].map((c) => (
                    <label key={c} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-3"><Checkbox defaultChecked={c.startsWith("ID")} />{c}</label>
                  ))}
                </div>
              </FieldGroup>
            </CardContent>
            <CardFooter className="tw:grid tw:gap-2">
              <Button className={TAP}><Icon name="check_circle" size="sm" />Approve and set up</Button>
              <Button variant="outline" className={TAP}><Icon name="edit_note" size="sm" />Ask for changes</Button>
              <Button variant="ghost" className={`tw:text-[var(--zella-danger)] ${TAP}`}><Icon name="block" size="sm" />Decline</Button>
            </CardFooter>
          </Card>
          <p className="tw:text-sm tw:text-muted-foreground">Approving buys the number, files the text registration, turns the receptionist on and shows the business its welcome screen. Declining refunds everything they paid, setup fee included, and sends them your reason.</p>
        </div>
      </div>
      <OwnerNote title="Notes for the owner">
        <p>Declining refunds everything, setup fee included, and the reason is sent to the business (owner, 20 Dec 2026, decision 323).</p>
        <p>Approve, ask for changes and decline each need a reason in the audit log; approval also needs a fresh two step code, like other owner approvals.</p>
      </OwnerNote>
      <Sheet open={changes}>
        <SheetContent side="right" className="tw:w-full tw:sm:max-w-[480px]">
          <SheetHeader><SheetTitle>Ask Example Pipe Pros for changes</SheetTitle><SheetDescription>They get an email and see your message at the top of their setup. The signup stays paused until they send it back.</SheetDescription></SheetHeader>
          <div className="tw:grid tw:gap-4 tw:px-4">
            <div className="tw:grid tw:gap-2 tw:text-sm">
              <div className="tw:font-semibold">What needs changing</div>
              {[["Photo ID", false], ["Business information", false], ["AI receptionist answers", true], ["Phone setup", false], ["Text registration details", true]].map(([c, on]) => (
                <label key={c} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-3"><Checkbox defaultChecked={on} />{c}</label>
              ))}
            </div>
            <Field><FieldLabel htmlFor="chg-msg">Message to the business</FieldLabel><Textarea id="chg-msg" rows={5} defaultValue="Please add your hours for emergencies after 6 PM, and the legal name on your business registration for text messaging." /><FieldDescription>10 to 1,000 characters. Kept in the audit log.</FieldDescription></Field>
          </div>
          <SheetFooter className="tw:grid tw:grid-cols-2 tw:gap-2"><Button variant="outline" className={TAP}>Cancel</Button><Button className={TAP}>Send</Button></SheetFooter>
        </SheetContent>
      </Sheet>
      <Sheet open={decline}>
        <SheetContent side="right" className="tw:w-full tw:sm:max-w-[480px]">
          <SheetHeader><SheetTitle>Decline Example Pipe Pros?</SheetTitle><SheetDescription>The signup ends. Nothing is set up, no number is bought, and they can't sign in to a workspace.</SheetDescription></SheetHeader>
          <div className="tw:grid tw:gap-4 tw:px-4">
            <div className="tw:rounded-[var(--zella-radius-md)] tw:border tw:border-[var(--zella-warning-border)] tw:bg-[var(--zella-warning-bg)] tw:p-3 tw:text-sm">
              <div className="tw:font-semibold">Full refund: $886</div>
              <div className="tw:text-[var(--zella-text-2)]">Everything they paid comes back to the card ending 4242, the $349 setup fee included. It usually shows in 5 to 10 business days.</div>
            </div>
            <Field><FieldLabel htmlFor="dec-why">Reason, sent to the business</FieldLabel><Textarea id="dec-why" rows={5} defaultValue="We couldn't confirm that the photo ID matches the business owner. You're welcome to sign up again with a matching ID." /><FieldDescription>10 to 1,000 characters. Emailed to them and kept in the audit log.</FieldDescription></Field>
          </div>
          <SheetFooter className="tw:grid tw:grid-cols-2 tw:gap-2"><Button variant="outline" className={TAP}>Cancel</Button><Button variant="destructive" className={TAP}>Decline and refund</Button></SheetFooter>
        </SheetContent>
      </Sheet>
    </>
  );
}
