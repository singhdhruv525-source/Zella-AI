// One business's page, AI receptionist tab, in the kit's Settings layout (owner-approved mock-ups KitBusinessTabs2.jsx
// and KitBusinessSetupTabs.jsx): a section menu on the left, then what the AI receptionist says and does, read here and
// changed in setup (Edit in setup opens the step; a live business confirms first). Before live a strip says what the
// server's go live checks still want here, and a missing value is a "Not set" badge. Languages are set here by the
// Zella Voice team (LanguagesCard); the voice list follows them, so it is read again after a language save, in place:
// a voice chosen but not saved yet stays, with its leave warning. The page shell
// passes what it worked out from business_detail. The AI model card (ModelCard) is the business's own model, chosen by a
// Zella Voice owner (owner, 14 Dec 2026, D-295); it sits in Details with the languages and voice.
import { useEffect, useRef, useState } from "react";
import { Button } from "@/components/ui/button";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { VoicePanel } from "../settings/VoicePanel";
import { LanguagesCard } from "./LanguagesCard";
import { ModelCard } from "./ModelCard";
import { CallersGetCard, RoutingCard } from "./ReceptionistCards";
import { label, POLICY_LABELS } from "./shared";
import { formatPhone } from "../lib/format.js";
import { Details, Facts, Missing, Notice, Section, SettingsLayout, Tags, ToDo } from "./kit";
import { LiveSectionEdit } from "./LiveSectionEdit";
import { confirmLeave } from "../router";
import { LIVE_SECTIONS, liveEditOpen, savedWords } from "./liveEdit.js";
import { hoursSentence, sectionTodo, wentLive } from "./sectionKit.js";

const cap = (s) => (s ? s[0].toUpperCase() + s.slice(1) : "");

export default function ReceptionistTab({ data, b, r, kb, esc, voice, term, businessId, checks, canManage, isCancelled, setupDone, onOpenSetup, edit = () => null, load }) {
  const [languagesSaved, setLanguagesSaved] = useState(0);
  const before = !wentLive(b);
  // a live business edits each section right here (LiveSectionEdit, layout B: the tab becomes the section's form); before
  // it goes live, Edit in setup opens that setup step as before
  const liveEdits = liveEditOpen({ live: !before, canManage, isCancelled, setupDone, suspended: Boolean(b?.suspended_at) });
  const [editing, setEditing] = useState(null);
  const [saved, setSaved] = useState(null);   // { text, warn, section } after a save here
  // after a save whose live update wasn't confirmed, the words say to save it again: that section opens with Save on
  // even without a change, until a save of it is confirmed, whatever is opened or left in between (CodeAnt on #857)
  const [unconfirmed, setUnconfirmed] = useState([]);
  const savedRef = useRef(null);
  // back from the form, focus goes to the saved line (scrolled into view), or back to the Edit button that opened it
  // (CodeAnt on #857: focus was left at the top of the page)
  const opened = useRef(null);
  useEffect(() => {
    if (editing || !opened.current) return;
    if (saved) {
      savedRef.current?.scrollIntoView?.({ block: "center" });
      savedRef.current?.focus({ preventScroll: true });
    } else document.querySelector(`[data-live-edit="${opened.current}"]`)?.focus();
    opened.current = null;
  }, [saved, editing]);
  // opening a section's form replaces the sections, so the voice, AI model and languages editors go: ask first while one
  // has unsaved changes (CodeAnt on #899)
  const editButton = (section, step) => (liveEdits
    ? <Button type="button" variant="outline" size="sm" data-live-edit={section} aria-label={`Edit ${section === "services" ? term("services") : LIVE_SECTIONS[section].title}`} onClick={() => { if (!confirmLeave()) return; setSaved(null); opened.current = section; setEditing(section); }}>Edit</Button>
    : edit(step, "Edit in setup", true));
  const services = term("services");
  const faqs = kb.faqs ?? [];
  const policies = Object.entries(kb.policies || {});
  // before live, empty Services and Policies wait until there is something to show (owner-approved density)
  const showServices = !before || Boolean(kb.services?.length);
  const showPolicies = !before || policies.length > 0;
  const sections = [
    { id: "bd-rc-identity", icon: "record_voice_over", label: "Identity and voice" },
    { id: "bd-rc-about", icon: "schedule", label: "About and hours" },
    ...(showServices ? [{ id: "bd-rc-services", icon: "design_services", label: services }] : []),
    { id: "bd-rc-faqs", icon: "quiz", label: "FAQs" },
    ...(showPolicies ? [{ id: "bd-rc-policies", icon: "policy", label: "Policies" }] : []),
    { id: "bd-rc-rules", icon: "rule", label: "Rules" },
    { id: "bd-rc-details", icon: "tune", label: "Details" },
  ];
  if (editing) {
    return (
      <LiveSectionEdit section={editing} resave={unconfirmed.includes(editing)} businessId={businessId} term={term} onClose={() => setEditing(null)}
        onSaved={({ section, liveSyncWarning }) => { setSaved({ text: savedWords(section, liveSyncWarning, term), warn: liveSyncWarning, section });
          setUnconfirmed((list) => [...list.filter((s) => s !== section), ...(liveSyncWarning ? [section] : [])]); setEditing(null); load?.(); }} />
    );
  }
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      {saved && <div ref={savedRef} tabIndex={-1} className="tw:scroll-mt-4 tw:outline-none"><Notice tone={saved.warn ? "warning" : "success"} title={saved.text} /></div>}
      {before && (
        <ToDo todo={sectionTodo(checks, "receptionist")}
          action={canManage && !isCancelled && !b?.suspended_at && !setupDone && <Button type="button" variant="outline" size="sm" onClick={() => onOpenSetup(b.id)}>Continue setup</Button>} />
      )}
      <SettingsLayout sections={sections} label="AI receptionist sections" note={liveEdits ? "Every section is changed here. Changes reach the next call." : "Languages, voice and the AI model are saved here; the rest is changed in setup. Changes reach the next call."}>
        <Section id="bd-rc-identity" title="Identity and voice" description="How the AI receptionist introduces itself." action={editButton("identity", "receptionist")}>
          <Facts missingBadge={before} rows={[
            ["Status", <StatusBadge key="status" tone={r.status === "active" ? "success" : "neutral"}>{r.status === "active" ? "Live" : r.status === "missing" ? "Not set up" : "Off, not connected"}</StatusBadge>],
            ["Name", r.name, true],
            ["Personality", cap(r.personality)],
            ["Language", voice.language ? label(voice.language) : ""],
            ["Greeting", voice.greeting, true],
            ...(r.tone ? [["Extra instructions", r.tone]] : []),
          ]} />
        </Section>

        <Section id="bd-rc-about" title="About and hours" description="What the AI receptionist may say about the business." action={editButton("about", "operations")}>
          <Facts missingBadge={before} rows={[
            ["Description", kb.about],
            ["Service area", kb.service_area, true],
            ["Hours", hoursSentence(kb.hours), true],
          ]} />
        </Section>

        {showServices && <Section id="bd-rc-services" flush={Boolean(kb.services?.length)} title={services} description={`${kb.services?.length || 0} added`} action={editButton("services", "operations")}>
          {kb.services?.length ? (
            <Table>
              <TableHeader><TableRow><TableHead className="tw:ps-6">Name</TableHead><TableHead>Price</TableHead><TableHead>Duration</TableHead><TableHead className="tw:pe-6">Description</TableHead></TableRow></TableHeader>
              <TableBody>
                {kb.services.map((s, i) => (
                  <TableRow key={i}>
                    <TableCell className="tw:ps-6 tw:font-medium">{s.name}</TableCell>
                    <TableCell>{s.price || <Missing />}</TableCell>
                    <TableCell>{s.duration || (s.duration_minutes ? `${s.duration_minutes} min` : "") || <Missing />}</TableCell>
                    <TableCell className="tw:pe-6 tw:min-w-56 tw:whitespace-normal">{s.description || <Missing>No description</Missing>}</TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
          ) : <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">No {services.toLowerCase()} added yet.</p>}
        </Section>}

        <Section id="bd-rc-faqs" title="FAQs" description={faqs.length ? `${faqs.length} added` : "No approved answers yet"} action={editButton("faqs", "receptionist")}>
          {faqs.length ? (
            <div className="tw:flex tw:flex-col tw:divide-y tw:text-sm">
              {faqs.map((f, i) => (
                <details key={i} className="tw:group tw:py-1 tw:first:pt-0">
                  <summary className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:list-none tw:items-center tw:justify-between tw:gap-3 tw:rounded-[var(--zella-radius-control)] tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:[&::-webkit-details-marker]:hidden">
                    <span className="tw:min-w-0 tw:break-words">{f.question}</span>
                    <Icon name="expand_more" size="sm" className="tw:shrink-0 tw:motion-safe:transition-transform tw:group-open:rotate-180" />
                  </summary>
                  <p className="tw:m-0 tw:pb-3 tw:break-words tw:text-muted-foreground">{f.answer}</p>
                </details>
              ))}
            </div>
          ) : <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Until FAQs are added, the AI receptionist takes a message for every question it can't answer.</p>}
        </Section>

        {showPolicies && <Section id="bd-rc-policies" title="Policies" action={editButton("policies", "receptionist")}>
          {policies.length
            ? <Facts rows={policies.map(([k, v]) => [POLICY_LABELS[k] ?? k, v])} />
            : <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">No policies added yet.</p>}
        </Section>}

        <Section id="bd-rc-rules" title="Rules" description="What it may do, when it hands over, and what it must never do." action={editButton("rules", "receptionist")}>
          <div className="tw:flex tw:flex-col tw:gap-4 tw:text-sm">
            <div>
              <h3 className="tw:m-0 tw:mb-2 tw:text-sm tw:font-medium">Can do</h3>
              {r.capabilities?.length ? <Tags tone="success" items={r.capabilities.map(label)} /> : <Missing badge={before}>Nothing selected</Missing>}
            </div>
            <div>
              <h3 className="tw:m-0 tw:mb-2 tw:text-sm tw:font-medium">Hands over to a person when</h3>
              {esc.triggers?.length ? <Tags items={esc.triggers.map(label)} /> : <Missing badge={before}>Nothing selected</Missing>}
              <p className="tw:m-0 tw:mt-2 tw:text-muted-foreground">
                Transfers to {label(esc.transfer_to?.type || "owner")}
                {esc.transfer_to?.name ? ` (${esc.transfer_to.name})` : ""}
                {esc.transfer_to?.phone ? ` at ${formatPhone(esc.transfer_to.phone) || esc.transfer_to.phone}` : ""}
              </p>
            </div>
            <div>
              <h3 className="tw:m-0 tw:mb-2 tw:text-sm tw:font-medium">Must never</h3>
              {kb.restrictions?.length ? <Tags tone="danger" items={kb.restrictions} /> : <Missing>No restrictions added</Missing>}
            </div>
          </div>
        </Section>

        {/* what the section keeps but doesn't lead with: routing and delivery diagnostics, and the language and voice
            panels the business's own Settings use too (ARC-7), folded (owner-approved density, 13 Dec 2026) */}
        <div id="bd-rc-details" tabIndex={-1} className="tw:min-w-0 tw:scroll-mt-4 tw:outline-none">
          <Details title="Details" note="Call routing, what callers get, languages, voice and the AI model" lazy>
            <RoutingCard routing={data?.routing} />
            <CallersGetCard deliveries={data?.deliveries} />
            <div id="bd-rc-languages" className="tw:min-w-0"><LanguagesCard businessId={businessId} onSaved={() => setLanguagesSaved((n) => n + 1)} /></div>
            <div id="bd-rc-voice" className="tw:min-w-0"><VoicePanel reload={languagesSaved} businessId={businessId} /></div>
            {/* the AI model card keeps the settings look it shares with Create a business, step 4 (zs) */}
            <div id="bd-rc-model" className="zs ao-embed tw:min-w-0"><ModelCard businessId={businessId} /></div>
          </Details>
        </div>
      </SettingsLayout>
    </div>
  );
}
