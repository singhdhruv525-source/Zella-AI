// Mock-up only (24 Dec 2026): the receptionist's page as a place to work, after seven report style drawings were turned down.
// Made from what the owner already liked: the live call on the midnight panel (sign in, 21 Dec) and the voice cards (Create Business, 16 Dec).
// Change the voice or the greeting on the left and the call on the right follows. /dev/mockups/siva-studio
// Made-up data only; nothing reads or writes the server.
import { useEffect, useState } from "react";
import { cn } from "@/lib/utils";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Textarea } from "@/components/ui/textarea";
import { Icon } from "@/Icon";
import { prefersStillMotion } from "../auth/LiveCallDemo.jsx";
import { VoiceSelect } from "../settings/VoiceSelect.jsx";
import { Shell } from "./KitCrmCommonBase.jsx";
import "../auth/authSplit.css";
import "../settings/settings.css";

const BIZ = { name: "Example Salon", customers: "Clients", group: "Salon", items: [{ id: "cards", label: "Client cards", icon: "palette" }, { id: "memberships", label: "Memberships", icon: "card_membership" }] };
const H = "tw:h-11", MUTED = "tw:text-muted-foreground", H2 = "tw:m-0 tw:text-base tw:font-semibold";
const silent = async () => ({ data: { ok: false, state: "not_available" }, error: null });   // never calls the voice sample function
const VOICES = [["a0e99841-438c-4a64-b679-ae501e7d6091", "Katie", "female"], ["b7d50908-b17c-442d-ad8d-810c63997ed9", "Burt", "male"], ["c2ac25f9-ecc4-4f56-9095-651354df60c0", "Andrea", "female"], ["d46abd1d-2d02-43e8-819f-51fb652c1c61", "Steve", "male"], ["e3c8ba4e-8d3f-4d0b-9f1c-2b7a6c1e5f10", "Marissa", "female"]].map(([id, name, gender]) => ({ id, name, gender, provider: "cartesia", language: "en" }));
const ZS = { "--zs-surface": "var(--zella-card)", "--zs-subtle": "var(--zella-alt)", "--zs-border": "var(--zella-border)", "--zs-border-strong": "var(--zella-border-strong)", "--zs-text": "var(--zella-text)", "--zs-text-2": "var(--zella-text-2)", "--zs-muted": "var(--zella-text-faint)", "--zs-accent": "var(--zella-primary)", "--zs-accent-hover": "var(--zella-primary-hover)", "--zs-accent-soft": "var(--zella-primary-soft)", "--zs-radius": "var(--zella-radius-card)", "--zs-radius-sm": "var(--zella-radius-sm)" };
const TONES = [["Warm", "Of course! I'd love to help with that."], ["Professional", "Certainly. I can arrange that for you."], ["Upbeat", "Absolutely, let's get you booked!"], ["Calm", "No problem. Let's find a time that suits you."]];
const DAYS = [["Tue", "22"], ["Wed", "23"], ["Thu", "24"], ["Fri", "25"], ["Sat", "26"]];

// ---------- the right side: the call, as the caller hears it ----------
function Call({ greeting, tone, voice }) {
  const [run, setRun] = useState(0), [step, setStep] = useState(prefersStillMotion() ? 4 : 0);
  const lines = [["siva", greeting], ["caller", "Hi, can I book a haircut this week?"], ["siva", `${tone} Saturday at 10:30 AM with Maya is open. Does that work?`], ["caller", "Yes, perfect."]];
  useEffect(() => {
    if (prefersStillMotion()) return undefined;
    let n = 0; setStep(0);
    const t = setInterval(() => { n += 1; setStep(n); if (n >= 4) clearInterval(t); }, 1300);
    return () => clearInterval(t);
  }, [run, voice, tone]);
  const done = step >= 4;
  return (
    <aside aria-label="Call preview" className="tw:flex tw:flex-col tw:gap-4 tw:self-start tw:rounded-2xl tw:bg-primary tw:p-5 tw:text-primary-foreground tw:lg:sticky tw:lg:top-20">
      <div className="tw:flex tw:items-center tw:justify-between"><h2 className={cn(H2, "tw:text-primary-foreground!")}>Call preview</h2><Button variant="ghost" className={cn(H, "tw:-me-2 tw:px-3 tw:text-primary-foreground tw:hover:bg-[var(--zella-sheen)] tw:hover:text-primary-foreground")} onClick={() => setRun(run + 1)}><Icon name="replay" size="sm" />Replay</Button></div>
      <div className="zv-call">
        <div className="zv-call-head"><span className="zv-call-status"><span className={`zv-call-dot${done ? "" : " is-live"}`} />{done ? "Call ended, booked" : `Siva, voice of ${voice}`}</span><span className="zv-call-time"><span className={`zv-call-wave${done ? "" : " is-live"}`}>{[0.5, 0.9, 0.6, 1, 0.7, 0.4, 0.8].map((h, i) => <span key={i} style={{ height: `${h * 100}%`, animationDelay: `${i * 120}ms` }} />)}</span>0:{String(8 + Math.min(step, 4) * 7).padStart(2, "0")}</span></div>
        <div className="zv-call-lines tw:min-h-76!">{lines.slice(0, step + 1).map(([who, text], i) => <div key={i} className={`zv-call-line ${who === "siva" ? "is-ava" : "is-caller"}`}><span className="zv-call-who">{who === "siva" ? "Siva" : "Caller"}</span>{text}</div>)}</div>
        <div className="zv-call-week">{DAYS.map(([d, n]) => <div key={d} className={`zv-call-day${d === "Sat" && done ? " is-booked" : ""}`}><span className="zv-call-dayname">{d}</span><span className="zv-call-daynum">{n}</span>{d === "Sat" && done && <span className="zv-call-slot">10:30</span>}</div>)}</div>
        {done ? <div className="zv-call-booked"><span className="zv-call-booked-mark"><Icon name="check" size="sm" /></span><span><strong>Booked: Saturday 10:30 AM</strong><span>Haircut with Maya</span></span></div> : <div className="zv-call-booked-space" />}
      </div>
      <Button className={cn("tw:h-12 tw:w-full tw:bg-white tw:text-black tw:hover:bg-white/90")}><Icon name="call" size="sm" />Test call</Button>
    </aside>
  );
}

// ---------- the left side: what the owner changes ----------
const Part = ({ title, note, children }) => <section className="tw:flex tw:flex-col tw:gap-4 tw:px-6 tw:py-6 tw:max-sm:px-4"><div><h2 className={H2}>{title}</h2>{note && <p className={cn("tw:m-0 tw:pt-1 tw:text-sm", MUTED)}>{note}</p>}</div>{children}</section>;
function Studio() {
  const [voice, setVoice] = useState(VOICES[0].id), [tone, setTone] = useState(0);
  const [greeting, setGreeting] = useState("Thank you for calling Example Salon. This is Siva, an AI receptionist. How can I help you today?");
  return (
    <Shell current="ava" biz={BIZ}>
      <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-4">
        <div><div className="tw:flex tw:items-center tw:gap-3"><h1 className="tw:m-0 tw:text-2xl tw:font-semibold tw:tracking-tight">Siva</h1><Badge variant="outline" className="tw:gap-2"><span aria-hidden="true" className="tw:size-2 tw:rounded-full tw:bg-[var(--zella-success)]" />Answering</Badge></div><p className={cn("tw:m-0 tw:pt-1 tw:text-sm", MUTED)}>AI receptionist on (555) 555-0142</p></div>
        <div className="tw:flex tw:items-center tw:gap-2"><Button variant="ghost" className={H}>Discard</Button><Button className={H}>Publish changes</Button></div>
      </div>
      <Tabs defaultValue="Voice" className="tw:w-full tw:overflow-x-auto tw:border-b tw:border-border"><TabsList variant="line" className="tw:h-11! tw:gap-6 tw:border-0! tw:p-0">{["Voice", "Call rules", "Knowledge base", "Results", "Versions"].map((t) => <TabsTrigger key={t} value={t} className="tw:h-11 tw:flex-none tw:px-0 tw:text-sm tw:after:bottom-0! tw:after:bg-[var(--zella-live)]!">{t}{t === "Knowledge base" && <Badge variant="secondary" aria-label="3 unanswered questions">3</Badge>}</TabsTrigger>)}</TabsList></Tabs>
      <div className="tw:grid tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_380px]">
        <Card className="tw:min-w-0 tw:gap-0 tw:divide-y tw:divide-border tw:p-0">
          <Part title={<span id="sv-voice">Voice</span>}><div className="zs tw:min-w-0" style={ZS}><VoiceSelect value={voice} onChange={(e) => setVoice(e.target.value)} choices={VOICES} languages={["en"]} defaultName="Katie" defaultId={VOICES[0].id} labelledBy="sv-voice" loadSample={silent} /></div></Part>
          <Part title={<label htmlFor="sv-greet">Greeting</label>}><Textarea id="sv-greet" rows={3} value={greeting} onChange={(e) => setGreeting(e.target.value)} className="tw:min-h-24 tw:text-base" /></Part>
          <Part title="Tone"><div role="radiogroup" aria-label="Tone" className="tw:grid tw:gap-3 tw:sm:grid-cols-2">{TONES.map(([t, says], i) => <button key={t} type="button" role="radio" aria-checked={tone === i} onClick={() => setTone(i)} className={cn("tw:flex tw:cursor-pointer tw:flex-col tw:gap-1 tw:rounded-xl tw:border tw:bg-card tw:p-4 tw:text-left tw:font-[inherit] tw:text-foreground tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring/50", tone === i ? "tw:border-primary tw:bg-[var(--zella-primary-soft)] tw:shadow-[inset_0_0_0_1px_var(--zella-primary)]" : "tw:border-[var(--zella-border-strong)] tw:hover:bg-muted")}><b className="tw:text-sm tw:font-semibold">{t}</b><span className={cn("tw:text-sm", MUTED)}>{says}</span></button>)}</div></Part>
        </Card>
        <Call greeting={greeting} tone={TONES[tone][1]} voice={VOICES.find((v) => v.id === voice)?.name ?? "Katie"} />
      </div>
    </Shell>
  );
}
export const SIVA_STUDIO = { "siva-studio": Studio };
