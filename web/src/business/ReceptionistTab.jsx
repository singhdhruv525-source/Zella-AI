// One business's page, AI receptionist tab. Moved from BusinessDetails.jsx unchanged (BIZ-30); the page shell passes
// what it worked out from business_detail. Languages are set here by the Zella Voice team (LanguagesCard); the voice
// list follows them, so it reloads after a language save. The AI model card (ModelCard) is the business's own model,
// chosen by a Zella Voice owner (owner, 14 Dec 2026, D-295).
import { useState } from "react";
import { VoicePanel } from "../settings/VoicePanel";
import { LanguagesCard } from "./LanguagesCard";
import { ModelCard } from "./ModelCard";
import { CallersGetCard, RoutingCard } from "./ReceptionistCards";
import { Card, Facts, Empty, Grid, KitTable, Stack, label, DAYS, POLICY_LABELS } from "./shared";

export default function ReceptionistTab({ data, r, kb, esc, voice, term, businessId, edit = () => null }) {
  const [languagesSaved, setLanguagesSaved] = useState(0);
  const muted = (t) => <span className="tw:text-muted-foreground">{t}</span>;
  const TAGS = "tw:m-0 tw:flex tw:list-none tw:flex-wrap tw:gap-1.5 tw:p-0";
  const TAG = "tw:rounded-full tw:border tw:border-border tw:px-2 tw:py-0.5 tw:text-sm";
  const H3 = ({ children }) => <h3 className="tw:m-0 tw:mb-2 tw:text-sm tw:font-semibold">{children}</h3>;
  return (
    <Stack>
      <Grid>
        <Card title="Identity and voice" action={edit("receptionist")}>
          <Facts items={[
            ["Status", r.status === "active" ? "Live" : "Off (not connected)"],
            ["Name", r.name],
            ["Personality", r.personality ? r.personality[0].toUpperCase() + r.personality.slice(1) : ""],
            ["Language at setup", voice.language ? label(voice.language) : ""],
            ["Greeting", voice.greeting],
            ["Extra instructions", r.tone],
          ]} />
        </Card>
        <Card title="About and hours" action={edit("operations")}>
          <Facts items={[
            ["Description", kb.about],
            ["Service area", kb.service_area],
            ...DAYS.map(([day, name]) => {
              const h = kb.hours?.[day];
              return [name, h?.closed ? "Closed" : h?.open ? `${h.open} to ${h.close}` : ""];
            }),
          ]} />
        </Card>
      </Grid>

      <Grid>
        <RoutingCard routing={data?.routing} />
        <CallersGetCard deliveries={data?.deliveries} />
      </Grid>

      {/* the language, voice and model settings keep their own save bars (settings panels; listed as old look) */}
      <div className="zs ao-embed"><LanguagesCard businessId={businessId} onSaved={() => setLanguagesSaved((n) => n + 1)} /></div>
      <div className="zs ao-embed"><VoicePanel key={languagesSaved} businessId={businessId} /></div>
      <div className="zs ao-embed"><ModelCard businessId={businessId} /></div>

      <Card title={term("services")} description={`${kb.services?.length || 0} added`} action={edit("operations")}>
        {kb.services?.length ? (
          <KitTable rows={kb.services} rowKey={(x) => kb.services.indexOf(x)} columns={[
            ["Name", (x) => <strong className="tw:font-medium">{x.name}</strong>],
            ["Price", (x) => x.price || muted("Not set")],
            ["Duration", (x) => x.duration || muted("Not set")],
            ["Description", (x) => x.description || muted("No description"), "tw:whitespace-normal"],
          ]} />
        ) : <Empty>No {term("services").toLowerCase()} added yet.</Empty>}
      </Card>

      <Card title="FAQs" description={`${kb.faqs?.length || 0} added`} action={edit("receptionist")}>
        {kb.faqs?.length ? (
          <div className="tw:flex tw:flex-col tw:divide-y tw:divide-border">
            {kb.faqs.map((f, i) => (
              <details key={i} className="tw:py-2">
                <summary className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:items-center tw:font-medium">{f.question}</summary>
                <p className="tw:m-0 tw:pb-2 tw:text-sm tw:text-muted-foreground">{f.answer}</p>
              </details>
            ))}
          </div>
        ) : <Empty>No FAQs added yet.</Empty>}
      </Card>

      <Grid>
        <Card title="Policies" action={edit("receptionist")}>
          {Object.keys(kb.policies || {}).length ? (
            <Facts items={Object.entries(kb.policies).map(([k, v]) => [POLICY_LABELS[k] ?? k, v])} />
          ) : <Empty>No policies added yet.</Empty>}
        </Card>
        <Card title="Rules" description="When it books, hands a call to a person, and what it never does.">
          <div className="tw:flex tw:flex-col tw:gap-4">
            <div>
              <H3>Can do</H3>
              {r.capabilities?.length ? (
                <ul className={TAGS}>{r.capabilities.map((c) => <li key={c} className={TAG}>{label(c)}</li>)}</ul>
              ) : muted("Nothing selected")}
            </div>
            <div>
              <H3>Hands over to a person when</H3>
              {esc.triggers?.length ? (
                <ul className={TAGS}>{esc.triggers.map((t) => <li key={t} className={TAG}>{label(t)}</li>)}</ul>
              ) : muted("Nothing selected")}
              <p className="tw:m-0 tw:mt-2 tw:text-sm tw:text-muted-foreground">
                Transfers to {label(esc.transfer_to?.type || "owner")}
                {esc.transfer_to?.name ? ` (${esc.transfer_to.name})` : ""}
                {esc.transfer_to?.phone ? ` at ${esc.transfer_to.phone}` : ""}
              </p>
            </div>
            <div>
              <H3>Must never</H3>
              {kb.restrictions?.length ? (
                <ul className="tw:m-0 tw:list-disc tw:ps-5 tw:text-sm">{kb.restrictions.map((x, i) => <li key={i}>{x}</li>)}</ul>
              ) : muted("No restrictions added")}
            </div>
          </div>
        </Card>
      </Grid>
    </Stack>
  );
}
