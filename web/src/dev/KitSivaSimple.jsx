// Mock-up only (24 Dec 2026): the receptionist's page kept simple (owner: "make it simple with shadcnui kit component").
// One UI Kit form card (form layout 14: label on the left, control on the right, a save footer); no custom graphics.
// /dev/mockups/siva-simple. Made-up data only; nothing reads or writes the server.
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Switch } from "@/components/ui/switch";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Textarea } from "@/components/ui/textarea";
import { Icon } from "@/Icon";
import { Shell } from "./KitCrmCommonBase.jsx";

const BIZ = { name: "Example Salon", customers: "Clients", group: "Salon", items: [{ id: "cards", label: "Client cards", icon: "palette" }, { id: "memberships", label: "Memberships", icon: "card_membership" }] };
const H = "tw:h-11";
const Row = ({ id, label, note, children, group }) => (
  <div className="tw:grid tw:gap-3 tw:py-5 tw:first:pt-0 tw:last:pb-0 tw:md:grid-cols-[minmax(0,1fr)_minmax(0,2fr)] tw:md:gap-10">
    <div className={id === "si-on" ? "" : "tw:md:pt-3"}>{group ? <p id={id} className="tw:m-0 tw:text-sm tw:font-medium">{label}</p> : <Label htmlFor={id}>{label}</Label>}{note && <p className="tw:m-0 tw:pt-1.5 tw:text-sm tw:text-muted-foreground">{note}</p>}</div>
    <div className="tw:min-w-0">{children}</div>
  </div>
);
const Simple = () => (
  <Shell current="ava" biz={BIZ}>
    <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-4">
      <div><h1 className="tw:m-0 tw:text-2xl tw:font-semibold tw:tracking-tight">Siva</h1><p className="tw:m-0 tw:pt-1 tw:text-sm tw:text-muted-foreground">AI receptionist on (555) 555-0142</p></div>
      <Button variant="outline" className={H}><Icon name="call" size="sm" />Test call</Button>
    </div>
    <Tabs defaultValue="Voice" className="tw:w-full tw:overflow-x-auto tw:border-b tw:border-border"><TabsList variant="line" className="tw:h-11! tw:gap-6 tw:border-0! tw:p-0">{["Voice", "Call rules", "Knowledge base", "Results", "Versions"].map((t) => <TabsTrigger key={t} value={t} className="tw:h-11 tw:flex-none tw:px-0 tw:text-sm tw:after:bottom-0! tw:after:bg-[var(--zella-live)]!">{t}{t === "Knowledge base" && <Badge variant="secondary" aria-label="3 unanswered questions">3</Badge>}</TabsTrigger>)}</TabsList></Tabs>
    <Card className="tw:pb-0">
      <CardHeader><CardTitle className="tw:text-base">Voice and greeting</CardTitle><CardDescription>How Siva sounds to callers</CardDescription></CardHeader>
      <CardContent className="tw:divide-y tw:divide-border">
        <Row id="si-on" label="Answer calls" note="When off, calls go to your own number"><Switch id="si-on" defaultChecked /></Row>
        <Row id="si-name" label="Name"><Input id="si-name" defaultValue="Siva" className={H} /></Row>
        <Row id="si-voice" label="Voice"><div className="tw:flex tw:gap-2"><Select defaultValue="katie"><SelectTrigger id="si-voice" className="tw:h-11! tw:min-w-0 tw:flex-1"><SelectValue /></SelectTrigger><SelectContent>{["Katie", "Burt", "Andrea", "Steve"].map((v) => <SelectItem key={v} value={v.toLowerCase()} className={H}>{v}</SelectItem>)}</SelectContent></Select><Button variant="outline" className={H}><Icon name="play_arrow" size="sm" />Play</Button></div></Row>
        <Row id="si-tone" label="Tone" group><RadioGroup defaultValue="warm" aria-labelledby="si-tone" className="tw:flex tw:flex-wrap tw:gap-x-6 tw:gap-y-0 tw:max-md:-my-2">{["Warm", "Professional", "Upbeat", "Calm"].map((t) => <Label key={t} className="tw:flex tw:h-11 tw:cursor-pointer tw:items-center tw:gap-2 tw:font-normal"><RadioGroupItem value={t.toLowerCase()} />{t}</Label>)}</RadioGroup></Row>
        <Row id="si-greet" label="Greeting" note="The first thing callers hear"><Textarea id="si-greet" rows={3} defaultValue="Thank you for calling Example Salon. This is Siva, an AI receptionist. How can I help you today?" className="tw:min-h-24" /></Row>
      </CardContent>
      <CardFooter className="tw:justify-end tw:gap-2 tw:border-t tw:border-border tw:py-4!"><Button variant="ghost" className={H}>Discard</Button><Button className={H}>Publish changes</Button></CardFooter>
    </Card>
  </Shell>
);
export const SIVA_SIMPLE = { "siva-simple": Simple };
