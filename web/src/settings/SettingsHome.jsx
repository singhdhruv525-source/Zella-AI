import { useEffect, useMemo, useRef, useState } from "react";
import { Icon } from "../BusinessUI";
import IndustryArt from "../admin/spaces/IndustryArt";
import { industryTheme } from "../industryTheme";
import { orThrow } from "../BusinessShared";
import { supabase } from "../supabase";
import { PillNav } from "../ui/TopTabs";
import { Card, Loading, Pill, useAsync } from "./SettingsKit";
import { HOME_GROUPS, PERSONAL, resolveSettings, searchSettings, sectionLabel, sectionsFor, settingsPath, waitingForTables } from "./settingsMap";
import { attentionRows, pageStatus, sectionStatus } from "./settingsHealth";
import "./settings.css";
import "./settingsHome.css";

// The business Settings (CRM redesign, settings batch 1; spec docs/superpowers/specs/2026-12-09-crm-settings-design.md).
// The home: search, "Needs your attention" (only from the workspace and zella_integration_summary) and the section
// cards in four groups, My profile apart. A section: its pages on the left and the open page on the right; on a phone
// one at a time, with a back button. A merged page shows its old pages as tabs (the top tabs' PillNav), each drawn by
// its unchanged component from the registry (byId, keyed by the old "<section>/<page>"). Built from the settings kit
// (Card, Pill) and the .zs look; rows are whole links (no small buttons in a phone list).
//
// Phone references (UXKIN, D-82, patterns only; docs/superpowers/specs/2026-12-09-crm-phone-design.md): Asana
// "Settings" (the home as grouped lists under short group names), Revolut "Settings" (a section as rows: icon, name,
// status on the right; a tap opens the page on its own screen with a back arrow), Arc Search "Manage settings" journey
// (search above the lists, results as title and where; the back button names where it goes), DailyArt and Bump
// account settings (the person's own settings apart, at the end).

const plainClick = (e) => e.button === 0 && !e.metaKey && !e.ctrlKey && !e.shiftKey && !e.altKey;

export default function SettingsHome({ w, byId, context, section, page, tab, tables, term, base, description, onGo, onRedirect }) {
  const r = resolveSettings(section, page, tab, { tables: tables !== false });
  const sections = useMemo(() => sectionsFor({ tables: tables === true }), [tables]);
  useEffect(() => { if (r.kind === "redirect") onRedirect(r.to, r.notice); }, [r.kind, r.to, r.notice]);   // eslint-disable-line react-hooks/exhaustive-deps
  if (r.kind === "redirect") return null;
  if (waitingForTables(r, tables)) return <Loading />;
  const link = (path) => ({
    href: `${base}/${path}`,
    onClick: (e) => { if (!plainClick(e)) return; e.preventDefault(); onGo(path); },
  });
  if (r.kind === "home") return <Home w={w} byId={byId} sections={sections} term={term} link={link} description={description} wrong={r.wrong} />;
  return <SectionView w={w} r={r} byId={byId} context={context} sections={sections} term={term} link={link} onGo={onGo} />;
}

function Home({ w, byId, sections, term, link, description, wrong }) {
  const [query, setQuery] = useState("");
  const results = useMemo(() => (query.trim() ? searchSettings(query, sections, (id) => byId[id]?.keywords ?? "", term) : null), [query, sections, byId, term]);
  const bySection = Object.fromEntries(sections.map((s) => [s.key, s]));
  const me = bySection[PERSONAL];
  const firstResult = useRef(null);
  // Identity places (docs/DESIGN_SYSTEM.md "Industry themes"): the title block and the Your industry card carry the
  // industry tint and picture, as Today's title does; Glass keeps its own surface.
  const theme = industryTheme(w);
  return (
    <section className="zs zh">
      <header className={`zh-head${theme.themed ? " zh-head--industry" : ""}`}>
        <div className="zh-head-title">
          {theme.themed && <IndustryArt identity={theme.identity} className="zh-head-art" />}
          <h1>Settings</h1>
          {description && <p>{description}</p>}
        </div>
        <label className="zs-search zh-search">
          <Icon name="search" size="sm" />
          <input type="search" value={query} placeholder="Search settings" aria-label="Search settings"
            onChange={(e) => setQuery(e.target.value)}
            onKeyDown={(e) => { if (e.key === "Enter" && firstResult.current) firstResult.current.click(); if (e.key === "Escape") setQuery(""); }} />
        </label>
      </header>
      {wrong && <div className="zs-banner warn" role="status">That settings page doesn't exist, so here are all your settings.</div>}

      {results ? (
        <ul className="zh-list zh-results" aria-label="Search results">
          {!results.length && <li className="zh-none">No settings match "{query.trim()}".</li>}
          {results.map((x, i) => (
            <li key={x.path}>
              <a className="zh-row" ref={i === 0 ? firstResult : undefined} {...link(x.path)}>
                <span className="zh-row-text"><strong>{x.title}</strong><small>{x.where}</small></span>
                <Icon name="chevron_right" size="sm" />
              </a>
            </li>
          ))}
        </ul>
      ) : (
        <>
          <Attention w={w} link={link} />
          {HOME_GROUPS.map((g) => (
            <section key={g.key} className="zh-group" aria-labelledby={`zh-group-${g.key}`}>
              <h2 id={`zh-group-${g.key}`}>{g.label}</h2>
              <ul className="zh-cards">
                {g.sections.map((key) => bySection[key] && <SectionCard key={key} s={bySection[key]} title={sectionLabel(bySection[key], term)} status={sectionStatus(w, key)} link={link}
                  theme={key === "industry" && theme.themed ? theme : null} />)}
              </ul>
            </section>
          ))}
          {me && (
            <section className="zh-group zh-apart" aria-labelledby="zh-group-me">
              <h2 id="zh-group-me">Your account</h2>
              <ul className="zh-cards zh-cards-one"><SectionCard s={me} title={me.label} status={null} link={link} /></ul>
            </section>
          )}
        </>
      )}
    </section>
  );
}

function SectionCard({ s, title, status, link, theme }) {
  return (
    <li>
      <a className={`zh-card${theme ? " zh-card--industry" : ""}`} {...link(settingsPath(s.key))}>
        {theme && <IndustryArt identity={theme.identity} className="zh-card-art" />}
        <span className="zh-icon" aria-hidden="true"><Icon name={s.icon} size="sm" /></span>
        <span className="zh-card-text">
          <span className="zh-card-top"><strong>{title}</strong>{status && <Pill tone={status.tone}>{status.text}</Pill>}</span>
          <small>{s.blurb}</small>
        </span>
        <span className="zh-chev" aria-hidden="true"><Icon name="chevron_right" size="sm" /></span>
      </a>
    </li>
  );
}

// "Needs your attention": hidden when nothing needs attention. A check that didn't load is a small note with Try again.
function Attention({ w, link }) {
  const state = useAsync(() => supabase.rpc("zella_integration_summary", { p_business_id: w.id }).then(orThrow), [w.id]);
  const rows = attentionRows(w, state.error ? null : state.data);
  if (!rows.length && !state.error) return null;
  return (
    <div className="zh-attention">
      <Card title="Needs your attention">
        {rows.length > 0 && (
          <ul className="zh-list">
            {rows.map((row) => (
              <li key={row.key}>
                <a className="zh-row" {...link(row.to)}>
                  <span className="zh-row-text"><strong>{row.title}</strong><small>{row.detail}</small></span>
                  <Icon name="chevron_right" size="sm" />
                </a>
              </li>
            ))}
          </ul>
        )}
        {state.error && <p className="zs-muted zh-note">Some checks didn't load. <button type="button" className="zs-link" onClick={state.reload}>Try again</button></p>}
      </Card>
    </div>
  );
}

function SectionView({ w, r, byId, context, sections, term, link, onGo }) {
  const s = sections.find((x) => x.key === r.section);
  const sLabel = sectionLabel(s, term);
  const title = (p) => (p.term ? p.term(term) : p.label);
  const p = s.pages.find((x) => x.key === r.page) ?? s.pages[0];
  const tabs = p.tabs ?? null;
  const t = tabs ? tabs.find((x) => x.key === r.tab) ?? tabs[0] : null;
  const id = t ? t.from[0] : p.from[0] ?? p.own;
  const shown = byId[id];
  return (
    <section className={`zs zh-section ${r.kind === "section" && !r.wrong ? "at-list" : "at-page"}`}>
      <nav className="zh-rail" aria-label={`${sLabel} pages`}>
        <a className="zh-back" {...link("settings")}><Icon name="chevron_left" size="sm" />Settings</a>
        <h1 className="zh-rail-title"><span className="zh-icon" aria-hidden="true"><Icon name={s.icon} size="sm" /></span>{sLabel}</h1>
        <ul className="zh-pages">
          {s.pages.map((x) => {
            const here = x.key === p.key;
            return (
              <li key={x.key} className={x.apart ? "apart" : undefined}>
                <a {...link(settingsPath(s.key, x.key))} aria-current={here && r.kind === "page" ? "page" : undefined} className={here ? "here" : undefined}>
                  <span className="zh-icon" aria-hidden="true"><Icon name={x.icon} size="sm" /></span>
                  <span className="zh-page-name">{title(x)}</span>
                  {(() => { const st = pageStatus(w, s.key, x.key); return st && <Pill tone={st.tone}>{st.text}</Pill>; })()}
                  <Icon name="chevron_right" size="sm" />
                </a>
              </li>
            );
          })}
        </ul>
      </nav>
      <div className="zh-main">
        <a className="zh-back zh-back-phone" {...link(settingsPath(s.key))}><Icon name="chevron_left" size="sm" />{sLabel}</a>
        {r.wrong && <div className="zs-banner warn" role="status">That settings page doesn't exist, so here is {title(p)}.</div>}
        <h2 className="zs-title zh-title">{title(p)}</h2>
        {tabs && (
          <PillNav label={`${title(p)} tabs`} className="zh-tabs" current={t.key} onGo={(key) => onGo(settingsPath(s.key, p.key, key))}
            items={tabs.map((x) => ({ key: x.key, label: x.term ? x.term(term) : x.label, href: link(settingsPath(s.key, p.key, x.key)).href }))} />
        )}
        <div key={`${s.key}/${p.key}/${t?.key ?? ""}`} className="zs-page">
          {shown?.render(context)}
        </div>
      </div>
    </section>
  );
}
