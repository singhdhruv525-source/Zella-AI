// Steps 2, 3 and 5 of self sign-up (ARCHITECTURE §10.21, D-333): how the receptionist handles your calls (consent), the business,
// and the receptionist's voice. Each saves through its applicant function; the server checks every value again.
import { useEffect, useMemo, useState } from "react";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { Field, FieldDescription, FieldGroup, FieldLabel } from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Textarea } from "@/components/ui/textarea";
import { Spinner } from "@/components/ui/spinner";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { VoiceSelect } from "../settings/VoiceSelect";
import { legalCurrent, saveBusiness, saveConsent, saveVoice } from "./signupApi";
import { GREETING_MAX, LANGUAGE_CHOICES, NAME_MAX, STATES, defaultGreeting, TIME_ZONES, cleanWebsite, errorCode, languageList, languageValue, nameFromWebsite, sha256Hex, signupError, zoneForState, zoneLabel } from "./signupModel";
import { SignupFrame, TalkLink, TAP } from "./SignupFrame";
import { RECEPTIONIST } from "../receptionistName";

/* ---------------- 2. How the receptionist handles your calls ---------------- */

const KNOW = [
  ["support_agent", `${RECEPTIONIST} answers for you`, "She listens to each caller, answers from what you teach her, books or takes a message, and writes you a short summary."],
  ["mic", "What is recorded and kept", "Recordings and transcripts only if your plan includes them, kept for the time your plan says, then deleted."],
  ["campaign", "Callers hear a notice", "Before anything is recorded, every caller hears a short notice that the call may be recorded."],
  ["lock", "Your data stays yours", "We never sell it or use it to advertise. You can download it or delete your account at any time."],
];

function Agree({ id, checked, onChange, required, children }) {
  return (
    <label htmlFor={id} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:items-start tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:p-4">
      <Checkbox id={id} checked={checked} onCheckedChange={(v) => onChange(v === true)} className="tw:mt-0.5" />
      <span className="tw:flex-1 tw:text-sm">{children}</span>
      <StatusBadge tone={required ? "neutral" : "info"}>{required ? "Required" : "Optional"}</StatusBadge>
    </label>
  );
}

export function SignupConsent({ status, refresh, go, catalog }) {
  const given = status?.application?.consents ?? {};
  const [docs, setDocs] = useState(null);
  const [loadError, setLoadError] = useState("");
  const [agreeLegal, setAgreeLegal] = useState(Boolean(given.terms && given.privacy));
  const [agreeCalls, setAgreeCalls] = useState(Boolean(given.calls));
  const [news, setNews] = useState(Boolean(given.marketing?.on));
  const [details, setDetails] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [attempt, setAttempt] = useState(0);
  const calls = catalog?.calls_consent ?? null;

  useEffect(() => {
    let live = true;
    Promise.all([legalCurrent("terms"), legalCurrent("privacy")])
      .then(([terms, privacy]) => { if (live) setDocs({ terms, privacy }); })
      .catch(() => { if (live) setLoadError("The Terms and Privacy Policy couldn't be loaded."); });
    return () => { live = false; };
  }, [attempt]);

  const ready = docs?.terms?.body && docs?.privacy?.body && calls?.text;
  // loaded but a text is missing: say so (CodeAnt #919), never "Loading…" forever
  const missing = (docs && (!docs.terms?.body || !docs.privacy?.body)) || (catalog && !calls?.text);
  const cantLoad = loadError || (missing ? "Some of the texts to agree to aren't available right now." : "");
  const agree = async () => {
    setError(""); setBusy(true);
    try {
      for (const [kind, version, text] of [["terms", docs.terms.version, docs.terms.body], ["privacy", docs.privacy.version, docs.privacy.body], ["calls", calls.version, calls.text]]) {
        await saveConsent(kind, version, await sha256Hex(text), true);
      }
      await saveConsent("marketing", null, null, news);
      await refresh();
      go("business");
    } catch (e) {
      setError(signupError(e));
      // a text changed while the page was open: untick, and load and show the new text to agree to
      if (errorCode(e) === "CONSENT_CHANGED") { setAgreeLegal(false); setAgreeCalls(false); setAttempt((n) => n + 1); }
    } finally { setBusy(false); }
  };
  return (
    <SignupFrame step="consent" title={`How ${RECEPTIONIST} handles your calls`} lead="Four things to know before we start." next="Agree and continue" onNext={agree}
      onBack={() => go("account")} busy={busy} error={error || cantLoad}
      hint={!ready ? (cantLoad ? "This page couldn't load. Try again below." : "Loading…") : !(agreeLegal && agreeCalls) ? "Tick both required boxes to continue." : undefined}>
      {cantLoad ? (
        <Button variant="outline" className={`tw:mb-4 ${TAP}`} onClick={() => { setLoadError(""); setDocs(null); setAttempt((n) => n + 1); }}>Try again</Button>
      ) : null}
      <div className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
        {KNOW.map(([icon, t, d]) => (
          <div key={t} className="tw:flex tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:p-4">
            <span aria-hidden="true" className="tw:grid tw:size-9 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-primary-soft)]"><Icon name={icon} size="sm" /></span>
            <span><span className="tw:block tw:font-semibold">{t}</span><span className="tw:text-sm tw:text-muted-foreground">{d}</span></span>
          </div>
        ))}
      </div>
      <div className="tw:mt-6 tw:grid tw:gap-3">
        <Agree id="c-legal" checked={agreeLegal} onChange={setAgreeLegal} required>
          I agree to the Zella Voice <a href="/terms" target="_blank" rel="noreferrer" className="tw:font-semibold tw:underline">Terms of Service</a> and <a href="/privacy" target="_blank" rel="noreferrer" className="tw:font-semibold tw:underline">Privacy Policy</a>.
        </Agree>
        <Agree id="c-calls" checked={agreeCalls} onChange={setAgreeCalls} required>
          {calls?.text ?? (catalog ? "This text isn't available right now." : "Loading…")}{" "}
          <button type="button" className="tw:font-semibold tw:underline" onClick={(e) => { e.preventDefault(); setDetails((v) => !v); }}>{details ? "Hide the details" : "Read the details"}</button>
        </Agree>
        {details ? <div className="tw:rounded-[var(--zella-radius-lg)] tw:bg-[var(--zella-subtle)] tw:p-4 tw:text-sm tw:text-muted-foreground">{KNOW.map(([, t, d]) => <p key={t} className="tw:mb-2"><span className="tw:font-semibold tw:text-foreground">{t}.</span> {d}</p>)}</div> : null}
        <Agree id="c-news" checked={news} onChange={setNews}>Send me product news and tips by email. You can stop them at any time.</Agree>
      </div>
      <p className="tw:mt-3 tw:text-sm tw:text-muted-foreground">We save which version you agreed to and when.</p>
    </SignupFrame>
  );
}

/* ---------------- 3. First, the basics ---------------- */

export function SignupBusiness({ status, refresh, go, catalog }) {
  const saved = status?.application?.business ?? null;
  const [f, setF] = useState(() => ({
    website: saved?.website ?? "", name: saved?.name ?? "", industry_id: saved?.industry_id ?? "", phone: saved?.phone ?? "",
    address_line_1: saved?.address_line_1 ?? "", city: saved?.city ?? "", state: saved?.state ?? "", postal_code: saved?.postal_code ?? "",
    timezone: saved?.timezone ?? "", locations: status?.application?.locations ?? "one",
  }));
  const [key] = useState(() => globalThis.crypto.randomUUID());
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [needsTeam, setNeedsTeam] = useState(false);
  const set = (k) => (e) => setF((x) => ({ ...x, [k]: e?.target ? e.target.value : e }));
  const industries = useMemo(() => [...(catalog?.industries ?? [])].sort((a, b) => a.name.localeCompare(b.name)), [catalog]);
  const closed = industries.filter((i) => !i.open).map((i) => i.name);
  const zone = f.timezone || zoneForState(f.state) || "";

  const save = async () => {
    setError(""); setNeedsTeam(false);
    const site = cleanWebsite(f.website);
    if (site === null) { setError("That website doesn't look right. Use something like yourbusiness.com, or leave it empty."); return; }
    setBusy(true);
    try {
      await saveBusiness({ ...f, website: site, timezone: zone }, key);
      await refresh();
      go("teach");
    } catch (e) {
      if (errorCode(e) === "INDUSTRY_NEEDS_TEAM") setNeedsTeam(true);
      setError(signupError(e));
    } finally { setBusy(false); }
  };
  const missing = !f.name.trim() ? "Add your business name to continue." : !f.industry_id ? "Choose your industry to continue." : undefined;
  return (
    <SignupFrame step="business" title="First, the basics" lead="Tell us where you work and what you do." onBack={() => go("consent")} onNext={save} busy={busy}
      hint={!catalog ? "Loading…" : missing} error={error} saved={saved ? "stored" : undefined}>
      <FieldGroup>
        <Field>
          <FieldLabel htmlFor="biz-web">Your website</FieldLabel>
          <Input id="biz-web" inputMode="url" value={f.website} onChange={set("website")} className="tw:h-11"
            onBlur={() => { if (!f.name.trim() && f.website) setF((x) => ({ ...x, name: nameFromWebsite(x.website) })); }} />
          <FieldDescription>Optional. {RECEPTIONIST} learns from it in the next step. No website? You can add one later.</FieldDescription>
        </Field>
        <Field><FieldLabel htmlFor="biz-name">Business name</FieldLabel><Input id="biz-name" value={f.name} onChange={set("name")} autoComplete="organization" className="tw:h-11" /></Field>
        <Field>
          <FieldLabel htmlFor="biz-industry">Industry</FieldLabel>
          <Select value={f.industry_id || undefined} onValueChange={(v) => setF((x) => ({ ...x, industry_id: v }))}>
            <SelectTrigger id="biz-industry" className="tw:h-11 tw:w-full"><SelectValue placeholder="Choose your industry" /></SelectTrigger>
            <SelectContent position="popper" className="tw:max-h-[360px]">
              {industries.map((i) => (
                <SelectItem key={i.id} value={i.id} disabled={!i.open} className="tw:min-h-[var(--zella-tap-min)]">
                  {i.name}{!i.open ? <span className="tw:ml-2 tw:text-xs tw:text-muted-foreground">Talk to Zella Voice</span> : null}
                </SelectItem>
              ))}
            </SelectContent>
          </Select>
          {closed.length ? <FieldDescription>{closed.join(", ")} need a few extra checks, so our team sets them up with you. <TalkLink /></FieldDescription> : null}
          {needsTeam ? <FieldDescription><TalkLink /></FieldDescription> : null}
        </Field>
        <Field><FieldLabel htmlFor="biz-phone">Business phone</FieldLabel><Input id="biz-phone" type="tel" autoComplete="tel" value={f.phone} onChange={set("phone")} className="tw:h-11" /><FieldDescription>Optional. The number your customers call today.</FieldDescription></Field>
        <Field><FieldLabel htmlFor="biz-addr">Street address</FieldLabel><Input id="biz-addr" autoComplete="address-line1" value={f.address_line_1} onChange={set("address_line_1")} className="tw:h-11" /></Field>
        <div className="tw:grid tw:gap-4 tw:sm:grid-cols-[minmax(0,1fr)_120px_140px]">
          <Field><FieldLabel htmlFor="biz-city">City</FieldLabel><Input id="biz-city" autoComplete="address-level2" value={f.city} onChange={set("city")} className="tw:h-11" /></Field>
          <Field>
            <FieldLabel htmlFor="biz-state">State</FieldLabel>
            <NativeSelect id="biz-state" value={f.state} onChange={(e) => setF((x) => ({ ...x, state: e.target.value, timezone: zoneForState(e.target.value) ?? x.timezone }))} className="tw:w-full">
              <NativeSelectOption value="">Choose</NativeSelectOption>
              {STATES.map((s) => <NativeSelectOption key={s} value={s}>{s}</NativeSelectOption>)}
            </NativeSelect>
          </Field>
          <Field><FieldLabel htmlFor="biz-zip">ZIP code</FieldLabel><Input id="biz-zip" inputMode="numeric" autoComplete="postal-code" value={f.postal_code} onChange={set("postal_code")} className="tw:h-11" /></Field>
        </div>
        <Field>
          <FieldLabel htmlFor="biz-zone">Time zone</FieldLabel>
          <NativeSelect id="biz-zone" value={zone} onChange={set("timezone")} className="tw:w-full">
            <NativeSelectOption value="">Choose</NativeSelectOption>
            {TIME_ZONES.map(([z, l]) => <NativeSelectOption key={z} value={z}>{l}</NativeSelectOption>)}
          </NativeSelect>
          <FieldDescription>{zone ? `${zoneLabel(zone)}, from your address. Change it if it's wrong.` : "We fill this in from your state."}</FieldDescription>
        </Field>
        <Field>
          <FieldLabel id="biz-loc-label">Locations</FieldLabel>
          <RadioGroup value={f.locations} onValueChange={(v) => setF((x) => ({ ...x, locations: v }))} aria-labelledby="biz-loc-label" className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
            {[["one", "One location", "Everything runs from one place."], ["several", "Several locations", "Each location gets its own number and hours."]].map(([v, t, d]) => (
              <label key={v} htmlFor={`loc-${v}`} className={`tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:bg-card tw:p-4 ${f.locations === v ? "tw:border-[var(--zella-live)] tw:ring-1 tw:ring-[var(--zella-live)]" : "tw:border-border"}`}>
                <span className="tw:flex tw:min-w-0 tw:flex-1 tw:flex-col tw:gap-1">
                  <span className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:font-semibold">{t}{v === "several" ? <StatusBadge tone="info">Included in Apex</StatusBadge> : null}</span>
                  <span className="tw:text-sm tw:text-muted-foreground">{d}</span>
                </span>
                <RadioGroupItem id={`loc-${v}`} value={v} className="tw:mt-1" />
              </label>
            ))}
          </RadioGroup>
        </Field>
      </FieldGroup>
    </SignupFrame>
  );
}

/* ---------------- 5. Give the receptionist a voice ---------------- */

// VoiceSelect's own colour names, mapped to the Zella Voice tokens (settings.css reads --zs-*)
const ZS = { "--zs-surface": "var(--zella-card)", "--zs-subtle": "var(--zella-alt)", "--zs-border": "var(--zella-border)", "--zs-border-strong": "var(--zella-border-strong)",
  "--zs-text": "var(--zella-text)", "--zs-text-2": "var(--zella-text-2)", "--zs-muted": "var(--zella-text-faint)", "--zs-accent": "var(--zella-primary)",
  "--zs-accent-hover": "var(--zella-primary-hover)", "--zs-accent-soft": "var(--zella-primary-soft)", "--zs-success": "var(--zella-success)",
  "--zs-success-bg": "var(--zella-success-bg)", "--zs-warning": "var(--zella-warning)", "--zs-warning-bg": "var(--zella-warning-bg)",
  "--zs-danger": "var(--zella-danger)", "--zs-danger-bg": "var(--zella-danger-bg)", "--zs-radius": "var(--zella-radius-card)", "--zs-radius-sm": "var(--zella-radius-sm)" };

// "Write your own" previews: the voice-sample function reads `line` and `text` since D-335 (merged with #918)
const CUSTOM_PREVIEWS = "on";

export function SignupVoice({ status, refresh, go, catalog }) {
  const saved = status?.application?.voice ?? null;
  const voices = catalog?.voices ?? [];
  const [lang, setLang] = useState(languageValue(saved?.languages));
  const [picked, setVoice] = useState(saved?.voice_id ?? "");
  // a saved voice that's no longer on the approved list is replaced by the first one, and the owner is told (CodeAnt #919)
  const gone = Boolean(catalog && picked && !voices.some((v) => v.id === picked));
  const voice = (gone ? "" : picked) || voices[0]?.id || "";
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const name = status?.application?.business?.name ?? "your business";
  const [ava, setAva] = useState(saved?.receptionist_name ?? RECEPTIONIST);
  const [greeting, setGreeting] = useState(saved?.greeting ?? "");
  const shownGreeting = greeting || defaultGreeting(status?.application?.business?.name, ava);
  const save = async () => {
    setError(""); setBusy(true);
    try { await saveVoice(voice, languageList(lang), ava.trim(), shownGreeting.trim()); await refresh(); go("plan"); }
    catch (e) { setError(signupError(e)); }
    finally { setBusy(false); }
  };
  const labelId = "su-voice-label";
  return (
    <SignupFrame step="voice" title={`Give ${RECEPTIONIST} a voice`} lead="Pick the one that sounds like your front desk." onBack={() => go("teach")} onNext={save} busy={busy} error={error}
      hint={!catalog ? "Loading…" : !voice ? "Choose a voice to continue." : !ava.trim() ? "Give your receptionist a name to continue." : undefined} saved={saved ? "stored" : undefined}>
      <FieldGroup>
        <Field>
          <FieldLabel htmlFor="su-ava">Her name</FieldLabel>
          <Input id="su-ava" value={ava} maxLength={NAME_MAX} onChange={(e) => setAva(e.target.value)} className="tw:h-11" />
          <FieldDescription>What she calls herself on the phone.</FieldDescription>
        </Field>
        <Field>
          <FieldLabel htmlFor="su-lang">Languages</FieldLabel>
          <NativeSelect id="su-lang" value={lang} onChange={(e) => setLang(e.target.value)} className="tw:w-full">
            {LANGUAGE_CHOICES.map(([v, l]) => <NativeSelectOption key={v} value={v}>{l}</NativeSelectOption>)}
          </NativeSelect>
          <FieldDescription>Included in every plan.</FieldDescription>
        </Field>
        <Field>
          <FieldLabel id={labelId}>Voice</FieldLabel>
          {gone ? <p role="status" className="tw:text-sm tw:text-muted-foreground">The voice you chose before isn't offered any more, so we picked {voices[0]?.name ?? "another one"} for now. Choose any voice you like.</p> : null}
          {catalog ? (
            <div className="zs" style={ZS}>
              <VoiceSelect value={voice} onChange={(e) => setVoice(e.target.value)} choices={voices} languages={languageList(lang)}
                defaultName={voices[0]?.name} defaultId={voices[0]?.id} labelledBy={labelId}
                preview={{ business: name === "your business" ? "" : name, custom: CUSTOM_PREVIEWS }} />
            </div>
          ) : <div className="tw:flex tw:justify-center tw:p-6" role="status" aria-label="Loading voices"><Spinner /></div>}
          <FieldDescription>Press play to hear a sample. Voices in your languages come first. You can change it later in Settings.</FieldDescription>
        </Field>
        <Field>
          <FieldLabel htmlFor="su-greet">How she answers</FieldLabel>
          <Textarea id="su-greet" rows={2} maxLength={GREETING_MAX} value={shownGreeting} onChange={(e) => setGreeting(e.target.value)} />
          <FieldDescription>{shownGreeting.length}/{GREETING_MAX}. You can change it any time in Settings.</FieldDescription>
        </Field>
      </FieldGroup>
    </SignupFrame>
  );
}
