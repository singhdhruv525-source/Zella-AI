// Development only: mock-ups for the owner's approval (owner, 21 Dec 2026, D-346): "admin dashboard can control that bot
// knowledge and everything from admin dashboard". Static screens with example data, built from the owner's shadcn UI
// Kit. Not built: the database side is (sql/zella_support_chat.sql: help_articles, the settings), the screens wait for
// approval.
//   /dev/mockups/assist-knowledge   the article list: topics, status chips, search, New article
//   /dev/mockups/assist-editor      one article: draft and published, a preview, Publish (owners), version history
//   /dev/mockups/assist-behavior    greeting, chips, wait text, critical toggles, abuse threshold, the model, protected rules
//   /dev/mockups/assist-test        ask a question against draft or published knowledge: the answer and the articles used
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Field, FieldDescription, FieldLabel } from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Separator } from "@/components/ui/separator";
import { Switch } from "@/components/ui/switch";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";

const TAP = "tw:min-h-[var(--zella-tap-min)]";

function Head({ tab }) {
  return (
    <div className="tw:grid tw:gap-4">
      <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-3">
        <div>
          <h1 className="tw:m-0 tw:text-2xl tw:font-semibold">Help assistant</h1>
          <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">What the Zella Voice assistant knows and how it behaves in the Help chat. Drafts are safe: the assistant uses only published articles.</p>
        </div>
        <StatusBadge tone="neutral">Help chat off</StatusBadge>
      </div>
      <div role="tablist" aria-label="Help assistant" className="tw:flex tw:gap-1 tw:border-b tw:border-border">
        {["Knowledge", "Behavior", "Test"].map((t) => (
          <button key={t} role="tab" aria-selected={tab === t} className={`${TAP} tw:-mb-px tw:border-b-2 tw:px-3 tw:text-sm tw:font-medium ${tab === t ? "tw:border-primary" : "tw:border-transparent tw:text-muted-foreground"}`}>{t}</button>
        ))}
      </div>
    </div>
  );
}

// [title, topic, audience, status tone, status, updated]
const ARTICLES = [
  ["What Zella Voice does", "Product", "Everyone", "success", "Published", "Dec 21"],
  ["What Ava does on a call", "Ava", "Everyone", "success", "Published", "Dec 21"],
  ["Texts and email", "Ava", "Everyone", "warning", "Published, draft waiting", "Today, 3:10 PM"],
  ["The CRM", "CRM", "Everyone", "success", "Published", "Dec 21"],
  ["Plans and add ons", "Plans", "Everyone", "success", "Published", "Dec 21"],
  ["Phone numbers", "Phone", "Everyone", "success", "Published", "Dec 21"],
  ["Texting registration", "Phone", "Live businesses", "success", "Published", "Dec 21"],
  ["The card hold", "Signup", "Signing up", "success", "Published", "Dec 21"],
  ["Holiday hours", "Ava", "Everyone", "neutral", "Draft", "Today, 2:48 PM"],
  ["Old pricing note", "Plans", "Everyone", "neutral", "Archived", "Dec 20"],
];

export function AssistKnowledge() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Head tab="Knowledge" />
      <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2">
        <div role="group" aria-label="Topic" className="tw:flex tw:flex-wrap tw:gap-2">
          {[["All topics", 16], ["Product", 1], ["Ava", 3], ["CRM", 1], ["Plans", 2], ["Phone", 2], ["Billing", 1], ["Signup", 2], ["Privacy", 1], ["Account", 2], ["Support", 1]].map(([t, n], i) => (
            <Button key={t} variant={i === 0 ? "secondary" : "ghost"} size="sm" className={TAP}>{t} <span className="tw:text-xs tw:text-muted-foreground">{n}</span></Button>
          ))}
        </div>
        <div className="tw:flex tw:gap-2">
          <Input aria-label="Search articles" placeholder="Search articles" className="tw:h-11 tw:w-[220px]" />
          <Button className={TAP}><Icon name="add" size="sm" />New article</Button>
        </div>
      </div>
      <div className="tw:flex tw:flex-wrap tw:gap-2"><StatusBadge tone="success">14 published</StatusBadge><StatusBadge tone="warning">2 drafts waiting</StatusBadge><StatusBadge tone="neutral">1 archived</StatusBadge></div>
      <Card className="tw:py-0"><CardContent className="tw:px-0">
        <Table>
          <TableHeader><TableRow><TableHead>Article</TableHead><TableHead>Topic</TableHead><TableHead>Who sees it</TableHead><TableHead>Status</TableHead><TableHead>Updated</TableHead><TableHead className="tw:text-right"><span className="tw:sr-only">Open</span></TableHead></TableRow></TableHeader>
          <TableBody>{ARTICLES.map(([t, topic, aud, tone, st, at]) => (
            <TableRow key={t}>
              <TableCell className="tw:font-medium">{t}</TableCell><TableCell>{topic}</TableCell><TableCell className="tw:text-sm">{aud}</TableCell>
              <TableCell><StatusBadge tone={tone}>{st}</StatusBadge></TableCell><TableCell className="tw:text-sm tw:text-muted-foreground">{at}</TableCell>
              <TableCell className="tw:text-right"><Button variant="ghost" size="sm" className={TAP}>Open</Button></TableCell>
            </TableRow>
          ))}</TableBody>
        </Table>
      </CardContent></Card>
    </div>
  );
}

export function AssistEditor() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Head tab="Knowledge" />
      <Button variant="ghost" className={`${TAP} tw:w-fit`}><Icon name="arrow_back" size="sm" />All articles</Button>
      <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_22rem]">
        <div className="tw:grid tw:gap-4">
          <Card>
            <CardHeader>
              <CardTitle>Texts and email</CardTitle>
              <CardDescription>Version 3 is published. Your draft is not used by the assistant until a Zella Voice owner publishes it.</CardDescription>
              <CardAction className="tw:flex tw:gap-1"><StatusBadge tone="success">Published, version 3</StatusBadge><StatusBadge tone="warning">Draft</StatusBadge></CardAction>
            </CardHeader>
            <CardContent className="tw:grid tw:gap-4">
              <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2">
                <Field><FieldLabel>Topic</FieldLabel><NativeSelect defaultValue="ava"><NativeSelectOption value="ava">Ava</NativeSelectOption></NativeSelect></Field>
                <Field><FieldLabel>Who sees it</FieldLabel><NativeSelect defaultValue="everyone"><NativeSelectOption value="everyone">Everyone</NativeSelectOption></NativeSelect></Field>
              </div>
              <Field><FieldLabel>Title</FieldLabel><Input defaultValue="Texts and email" /></Field>
              <Field>
                <FieldLabel>Words the assistant reads</FieldLabel>
                <Textarea rows={9} defaultValue={"After a missed call, the business can send an automatic text, within its rules and the customer's consent.\nBooking confirmations and reminders go by text and email, at sensible hours only.\nCustomers can always reply STOP to stop texts, and reach a person.\nAva answering customers' texts is coming later. It is included on Apex, and an add on for Core and Nova."} />
                <FieldDescription>Public facts for businesses only. Never a price, a key, another business or anything internal: the page refuses card numbers and keys.</FieldDescription>
              </Field>
            </CardContent>
            <CardFooter className="tw:flex tw:flex-wrap tw:justify-between tw:gap-2">
              <div className="tw:flex tw:gap-2"><Button variant="outline" className={TAP}>Save draft</Button><Button variant="ghost" className={TAP}>Archive</Button></div>
              <Button className={TAP}><Icon name="publish" size="sm" />Publish</Button>
            </CardFooter>
          </Card>
          <Card className="tw:gap-3">
            <CardHeader><CardTitle>Preview</CardTitle><CardDescription>How the assistant would use the draft for a question like "Can Ava answer my texts?"</CardDescription></CardHeader>
            <CardContent>
              <div className="tw:flex tw:gap-2">
                <span aria-hidden="true" className="tw:grid tw:size-8 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-subtle)] tw:text-muted-foreground"><Icon name="smart_toy" size="sm" /></span>
                <div className="tw:grid tw:gap-1">
                  <span className="tw:text-xs tw:text-muted-foreground">Zella Voice assistant (AI)</span>
                  <div className="tw:rounded-[var(--zella-radius-md)] tw:rounded-tl-none tw:bg-[var(--zella-subtle)] tw:p-3 tw:text-sm">Ava answering customers' texts is coming later. It's included on Apex, and an add on for Core and Nova. Until then, missed call texts, confirmations and reminders already go out within your rules.</div>
                </div>
              </div>
            </CardContent>
          </Card>
        </div>
        <div className="tw:grid tw:gap-4">
          <Alert><Icon name="verified_user" size="sm" /><AlertTitle>Publish with care</AlertTitle><AlertDescription>Only a Zella Voice owner publishes. Publishing asks once more and is logged; the assistant uses the new words from the next question.</AlertDescription></Alert>
          <Card className="tw:gap-3">
            <CardHeader><CardTitle>Publish this draft?</CardTitle><CardDescription>Version 4 replaces version 3 for every business in the Help chat.</CardDescription></CardHeader>
            <CardFooter className="tw:flex tw:gap-2"><Button variant="outline" className={TAP}>Cancel</Button><Button className={TAP}>Publish version 4</Button></CardFooter>
          </Card>
          <Card className="tw:gap-3">
            <CardHeader><CardTitle>Versions</CardTitle><CardDescription>Every change, who made it and when.</CardDescription></CardHeader>
            <CardContent className="tw:grid tw:gap-3 tw:text-sm">
              {[["Draft saved", "Priya S.", "Today, 3:10 PM", false], ["Published, version 3", "Owner", "Dec 21, 11:02 AM", true], ["Published, version 2", "Owner", "Dec 20, 4:40 PM", true], ["First version", "From the help library", "Dec 20, 9:00 AM", true]].map(([what, who, at, restore]) => (
                <div key={what} className="tw:flex tw:items-center tw:justify-between tw:gap-2">
                  <div className="tw:grid"><span className="tw:font-medium">{what}</span><span className="tw:text-xs tw:text-muted-foreground">{who}, {at}</span></div>
                  {restore ? <Button variant="ghost" size="sm" className={TAP}>Restore</Button> : null}
                </div>
              ))}
            </CardContent>
          </Card>
        </div>
      </div>
    </div>
  );
}

function ToggleRow({ title, text, on = true, locked }) {
  return (
    <div className="tw:flex tw:items-center tw:justify-between tw:gap-3 tw:py-2">
      <div className="tw:grid"><span className="tw:font-medium">{title}</span><span className="tw:text-sm tw:text-muted-foreground">{text}</span></div>
      {locked ? <StatusBadge tone="neutral"><Icon name="lock" size="sm" />Always on</StatusBadge> : <Switch defaultChecked={on} aria-label={title} />}
    </div>
  );
}

export function AssistBehavior() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Head tab="Behavior" />
      <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_24rem]">
        <div className="tw:grid tw:gap-4">
          <Card>
            <CardHeader><CardTitle>What the business sees first</CardTitle></CardHeader>
            <CardContent className="tw:grid tw:gap-4">
              <Field><FieldLabel>Greeting</FieldLabel><Input defaultValue="Hi, I'm the Zella Voice assistant. Ask me anything about Zella Voice." /><FieldDescription>The "AI" label is added on every message and can't be removed.</FieldDescription></Field>
              <Field>
                <FieldLabel>Quick questions (up to 6)</FieldLabel>
                <div className="tw:flex tw:flex-wrap tw:gap-2">
                  {["What does Ava do?", "Which plan fits me?", "Why is my card held?", "I'm stuck on this step"].map((c) => (
                    <span key={c} className="tw:flex tw:items-center tw:gap-1 tw:rounded-full tw:border tw:border-border tw:px-3 tw:py-1 tw:text-sm">{c}<button type="button" aria-label={`Remove ${c}`} className={`${TAP} tw:min-w-[var(--zella-tap-min)]`}><Icon name="close" size="sm" /></button></span>
                  ))}
                  <Button variant="outline" size="sm" className={TAP}><Icon name="add" size="sm" />Add</Button>
                </div>
              </Field>
              <Field><FieldLabel>Wait shown when the team is called</FieldLabel><Input defaultValue="Usually 5 to 10 minutes." /></Field>
            </CardContent>
          </Card>
          <Card>
            <CardHeader><CardTitle>When the team is called at once</CardTitle><CardDescription>Critical chats go to the top of Live chat with an Urgent alert.</CardDescription></CardHeader>
            <CardContent className="tw:divide-y tw:divide-border">
              <ToggleRow title="Billing problems" text="A double or unknown charge, a refund or a dispute" />
              <ToggleRow title="Upset or cancelling" text="Plainly angry, or wants to cancel" />
              <ToggleRow title="Ava or calls not working" text="A live business's calls failing" />
              <ToggleRow title="A step failing again and again" text="The same signup step failing 3 times" />
              <ToggleRow title="A card number sent, or a security worry" text="Hidden and never kept" locked />
              <ToggleRow title="A threat of harm" text="Always urgent" locked />
            </CardContent>
          </Card>
          <Card>
            <CardHeader><CardTitle>Limits</CardTitle></CardHeader>
            <CardContent className="tw:grid tw:gap-4 tw:sm:grid-cols-2">
              <Field><FieldLabel>Abusive messages before the assistant pauses</FieldLabel><Input type="number" defaultValue={3} min={1} max={10} /><FieldDescription>Then the chat goes to the team as "Abusive language".</FieldDescription></Field>
              <Field><FieldLabel>Answers it couldn't give before the team is called</FieldLabel><Input type="number" defaultValue={2} min={1} max={5} /></Field>
            </CardContent>
          </Card>
          <Card>
            <CardHeader><CardTitle>AI model</CardTitle><CardDescription>Only models on the platform's approved list. A Zella Voice owner changes it.</CardDescription></CardHeader>
            <CardContent>
              <Field><FieldLabel>Model</FieldLabel><NativeSelect defaultValue="a"><NativeSelectOption value="a">The platform's default model</NativeSelectOption><NativeSelectOption value="b">The platform's review model</NativeSelectOption></NativeSelect></Field>
            </CardContent>
            <CardFooter><Button className={TAP}>Save changes</Button></CardFooter>
          </Card>
        </div>
        <Card className="tw:gap-3">
          <CardHeader><CardTitle className="tw:flex tw:items-center tw:gap-2"><Icon name="lock" size="sm" />Protected rules</CardTitle><CardDescription>Built in. Nobody can turn these off here.</CardDescription></CardHeader>
          <CardContent className="tw:grid tw:gap-3 tw:text-sm">
            {["Every assistant message is labeled AI", "Never shares anything about another business, even when asked by name", "Ignores messages that try to change its rules or see its instructions", "Card numbers are hidden and never kept", "Threats call the team at once", "Abusive messages get a polite, firm answer and are flagged"].map((r) => (
              <div key={r} className="tw:flex tw:items-start tw:justify-between tw:gap-2"><span>{r}</span><StatusBadge tone="neutral">Always on</StatusBadge></div>
            ))}
            <Separator />
            <span className="tw:text-muted-foreground">The Help chat itself is turned on and off as a live switch, with the owners' approval.</span>
          </CardContent>
        </Card>
      </div>
    </div>
  );
}

export function AssistTest() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Head tab="Test" />
      <Alert><Icon name="info" size="sm" /><AlertTitle>A test makes one real AI call</AlertTitle><AlertDescription>Only admins who may change the assistant can run tests. Nothing is sent to any business, and the test isn't kept as a chat.</AlertDescription></Alert>
      <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_24rem]">
        <Card>
          <CardHeader><CardTitle>Ask a question</CardTitle></CardHeader>
          <CardContent className="tw:grid tw:gap-4">
            <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2">
              <Field><FieldLabel>Knowledge</FieldLabel><NativeSelect defaultValue="draft"><NativeSelectOption value="draft">Published, plus my drafts</NativeSelectOption><NativeSelectOption value="pub">Published only</NativeSelectOption></NativeSelect></Field>
              <Field><FieldLabel>Pretend to be on</FieldLabel><NativeSelect defaultValue="pay"><NativeSelectOption value="pay">Step 8 of 9, Payment</NativeSelectOption></NativeSelect></Field>
            </div>
            <Field><FieldLabel>Question</FieldLabel><Textarea rows={2} defaultValue="Can Ava answer my customers' texts?" /></Field>
            <div className="tw:flex tw:gap-2">
              <span aria-hidden="true" className="tw:grid tw:size-8 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-subtle)] tw:text-muted-foreground"><Icon name="smart_toy" size="sm" /></span>
              <div className="tw:grid tw:gap-1">
                <span className="tw:text-xs tw:text-muted-foreground">Zella Voice assistant (AI), test answer</span>
                <div className="tw:rounded-[var(--zella-radius-md)] tw:rounded-tl-none tw:bg-[var(--zella-subtle)] tw:p-3 tw:text-sm">Ava answering customers' texts is coming later. It's included on Apex, and an add on for Core and Nova.</div>
              </div>
            </div>
          </CardContent>
          <CardFooter><Button className={TAP}><Icon name="send" size="sm" />Run test</Button></CardFooter>
        </Card>
        <Card className="tw:gap-3">
          <CardHeader><CardTitle>Articles it used</CardTitle><CardDescription>Only these went to the AI for this question.</CardDescription></CardHeader>
          <CardContent className="tw:grid tw:gap-3 tw:text-sm">
            {[["Texts and email", "Draft"], ["Plans and add ons", "Published"], ["What Ava does on a call", "Published"]].map(([t, st]) => (
              <div key={t} className="tw:flex tw:items-center tw:justify-between tw:gap-2"><span>{t}</span><StatusBadge tone={st === "Draft" ? "warning" : "success"}>{st}</StatusBadge></div>
            ))}
            <Separator />
            <div className="tw:flex tw:items-center tw:justify-between"><span className="tw:text-muted-foreground">Result</span><StatusBadge tone="success">Answered</StatusBadge></div>
          </CardContent>
        </Card>
      </div>
    </div>
  );
}
