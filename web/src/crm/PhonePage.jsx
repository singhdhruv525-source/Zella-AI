// The CRM's phone pages in the admin dashboard's approved design (owner, 9 Dec 2026: "Create it like the Zella Voice
// admin dashboard"; docs/DESIGN_SYSTEM.md "Phone pages"). Only the admin's own components: the top tabs header band
// (TopTabs, tint="ind" in the business's industry identity, IndustryArt as the mark, sticky and compacting), its pill
// tabs, the stat card (Metric), DotText and the pop-up's phone sheet (Popup). Used only while the phone layout is drawn
// (usePhoneUi().phone), so tablets and desktops keep their pages exactly as they were.
import TopTabs from "../ui/TopTabs";
import { Popup, CloseButton } from "../ui/Popup";
import { IconRow, IconRows } from "../ui/PopupParts";
import IndustryArt from "../admin/spaces/IndustryArt";
import { DotText, Metric } from "../admin/adminOps";
import { industryTheme } from "../industryTheme";
import { Icon } from "../BusinessUI";
import { dotTone, statCards } from "./phonePages";

// The header band: eyebrow (the business), the page's name in the industry's word, one line, status chips (each on
// the band's surface), actions; tabs: PillTabs props (the week on Today, the page's own filter elsewhere).
export function PhoneHead({ workspace, title, line, chips = [], actions = [], menu, tabs, label, className = "" }) {
  const theme = industryTheme(workspace);
  const id = theme.identity;
  return (
    <TopTabs
      className={`crm-zt ${className}`.trim()}
      tint="ind"
      tintStyle={{ "--zt-t": id.tint, "--zt-k": id.ink, "--zt-d": id.deep }}
      label={label ?? title}
      mark={<IndustryArt identity={id} className="zt-art" />}
      eyebrow={workspace.name}
      title={title}
      line={line}
      chips={chips}
      actions={actions}
      menu={menu}
      tabs={tabs}
    />
  );
}

// The figures as the admin's stat cards, two to a row as on the admin's phone pages (owner-stat-grid).
// children: cards with their own load (Today's spam card), after the others.
export function PhoneStats({ items, label, children }) {
  return (
    <div className="owner-stat-grid ao-stats crm-stats" role="group" aria-label={label}>
      {statCards(items).map((c) => {
        const src = items.find((i) => i.key === c.key);
        return <Metric key={c.key} label={c.label} value={c.value} note={c.note} tone={c.tone || undefined} onClick={src.onClick} />;
      })}
      {children}
    </div>
  );
}

// A state in words with its dot (DotText); tone: the page's own tone, else the badge table.
export function PhoneState({ word, tone }) {
  return <DotText tone={dotTone(word, tone)}>{word}</DotText>;
}

// One row of a phone list: a lead (icon or initials in the neutral box), the name with a time on the right, one line,
// a state with its dot. The whole row is the button.
// time: the lead is a time column (Today's bookings) instead of the neutral box.
export function PhoneRow({ lead, time = false, name, meta, line, state, onOpen, label }) {
  return (
    <li>
      <button type="button" className="crm-row" onClick={onOpen} aria-label={label}>
        <span className={time ? "crm-row-time" : "crm-row-lead"} aria-hidden={time ? undefined : "true"}>{lead}</span>
        <span className="crm-row-main">
          <span className="crm-row-top"><strong>{name}</strong>{meta && <small className="crm-row-meta">{meta}</small>}</span>
          {line && <small className="crm-row-line">{line}</small>}
          {state && <span className="crm-row-state">{state}</span>}
        </span>
        <Icon name="chevron_right" size="sm" className="crm-row-chev" />
      </button>
    </li>
  );
}

// A record's actions in the admin pop-up's phone sheet: the business tint, an icon tile, eyebrow, the name, a state
// line, facts as icon rows, the actions as large buttons, and Close with one primary in the sticky footer.
// actions: [{ key, label, icon, run, href }]; primary: the same shape.
// drawer: on a desktop the same details open as the pop-up's right-side panel (the CRM page system's record drawer).
export function PhoneSheet({ icon, eyebrow, title, sub, facts = [], actions = [], primary, onClose, busy = false, drawer = false }) {
  return (
    <Popup size={drawer ? "narrow" : "dialog"} tint="biz" className={drawer ? "crm-drawer" : ""} icon={icon} eyebrow={eyebrow} title={title} sub={sub} onClose={onClose} busy={busy}
      footer={<>
        <CloseButton>Close</CloseButton>
        <span className="zp-sp" />
        {primary && (primary.href
          ? <a className="zp-btn" href={primary.href}><Icon name={primary.icon} />{primary.label}</a>
          : <button type="button" className="zp-btn" disabled={busy} onClick={primary.run}><Icon name={primary.icon} />{primary.label}</button>)}
      </>}>
      {facts.length > 0 && <IconRows>{facts.map((f) => <IconRow key={f.label} icon={f.icon} label={f.label} value={f.value} />)}</IconRows>}
      {actions.length > 0 && (
        <div className="crm-sheet-acts">
          {actions.map((a) => (a.href
            ? <a key={a.key} className="zp-btn ghost" href={a.href}><Icon name={a.icon} />{a.label}</a>
            : <button key={a.key} type="button" className="zp-btn ghost" disabled={busy} onClick={a.run}><Icon name={a.icon} />{a.label}</button>))}
        </div>
      )}
    </Popup>
  );
}
