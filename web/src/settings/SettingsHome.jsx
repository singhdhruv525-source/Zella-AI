import { useEffect, useMemo, useRef, useState } from "react";
import { Icon } from "../BusinessUI";
import { orThrow } from "../BusinessShared";
import { supabase } from "../supabase";
import { StatusBadge } from "../ui/StatusBadge";
import { useAsync } from "./SettingsKit";
import { HOME_GROUPS, PERSONAL, resolveSettings, searchSettings, sectionLabel, sectionsFor, settingsPath } from "./settingsMap";
import { attentionRows, sectionStatus } from "./settingsHealth";
import "./settings.css";
import "./settingsHome.css";

// The business Settings (CRM redesign, settings batch 1; spec docs/superpowers/specs/2026-12-09-crm-settings-design.md).
// The home: search, "Needs your attention" (only from the workspace and zella_integration_summary) and the section
// cards in four groups, My profile apart. A section: its pages on the left and the open page on the right; on a phone
// one at a time, with a back button. A merged page shows its old pages as tabs, each drawn by its unchanged component
// from the registry (byId, keyed by the old "<section>/<page>").
//
// Phone references (UXKIN, D-82, patterns only): Asana "Settings" (grouped cards under small headings), Clearful
// "Settings" (subpage with a back button and a large title), ElevenMusic "Settings" (a status pill at a row's end),
// Arc Search "Manage settings" (search first).

const plainClick = (e) => e.button === 0 && !e.metaKey && !e.ctrlKey && !e.shiftKey && !e.altKey;

export default function SettingsHome({ w, byId, context, section, page, tab, tables, term, base, description, onGo, onRedirect }) {
  const r = resolveSettings(section, page, tab, { tables: tables !== false });
  const sections = useMemo(() => sectionsFor({ tables: tables === true }), [tables]);
  useEffect(() => { if (r.kind === "redirect") onRedirect(r.to, r.notice); }, [r.kind, r.to, r.notice]);   // eslint-disable-line react-hooks/exhaustive-deps
  if (r.kind === "redirect") return null;
  const link = (path) => ({
    href: `${base}/${path}`,
    onClick: (e) => { if (!plainClick(e)) return; e.preventDefault(); onGo(path); },
  });
  if (r.kind === "home") return <Home w={w} byId={byId} sections={sections} term={term} link={link} description={description} wrong={r.wrong} />;
  return <SectionView r={r} byId={byId} context={context} sections={sections} term={term} link={link} onGo={onGo} />;
}

function Home({ w, byId, sections, term, link, description, wrong }) {
  const [query, setQuery] = useState("");
  const results = useMemo(() => (query.trim() ? searchSettings(query, sections, (id) => byId[id]?.keywords ?? "", term) : null), [query, sections, byId, term]);
  const bySection = Object.fromEntries(sections.map((s) => [s.key, s]));
  const me = bySection[PERSONAL];
  const firstResult = useRef(null);
  return (
    <section className="zs zh">
      <header className="zh-head">
        <div>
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
                {g.sections.map((key) => bySection[key] && <SectionCard key={key} s={bySection[key]} title={sectionLabel(bySection[key], term)} status={sectionStatus(w, key)} link={link} />)}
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

function SectionCard({ s, title, status, link }) {
  return (
    <li>
      <a className="zh-card" {...link(settingsPath(s.key))}>
        <span className="zh-icon" aria-hidden="true"><Icon name={s.icon} size="sm" /></span>
        <span className="zh-card-text">
          <span className="zh-card-top"><strong>{title}</strong>{status && <StatusBadge tone={status.tone}>{status.text}</StatusBadge>}</span>
          <small>{s.blurb}</small>
        </span>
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
    <section className="zh-attention" aria-labelledby="zh-attention-title">
      <h2 id="zh-attention-title">Needs your attention</h2>
      {rows.length > 0 && (
        <ul className="zh-list">
          {rows.map((row) => (
            <li key={row.key}>
              <a className="zh-row" {...link(row.to)}>
                <span className="zh-dot" aria-hidden="true" />
                <span className="zh-row-text"><strong>{row.title}</strong><small>{row.detail}</small></span>
                <Icon name="chevron_right" size="sm" />
              </a>
            </li>
          ))}
        </ul>
      )}
      {state.error && (
        <p className="zh-note">Some checks didn't load. <button type="button" className="zh-link" onClick={state.reload}>Try again</button></p>
      )}
    </section>
  );
}

function SectionView({ r, byId, context, sections, term, link, onGo }) {
  const s = sections.find((x) => x.key === r.section);
  const sLabel = sectionLabel(s, term);
  const title = (p) => (p.term ? p.term(term) : p.label);
  const p = s.pages.find((x) => x.key === r.page) ?? s.pages[0];
  const tabs = p.tabs ?? null;
  const t = tabs ? tabs.find((x) => x.key === r.tab) ?? tabs[0] : null;
  const id = t ? t.from[0] : p.from[0] ?? p.own;
  const shown = byId[id];
  const tabRefs = useRef({});
  const pickTab = (key) => onGo(settingsPath(s.key, p.key, key));
  const onTabKey = (e, i) => {
    const step = e.key === "ArrowRight" ? 1 : e.key === "ArrowLeft" ? -1 : 0;
    const to = e.key === "Home" ? 0 : e.key === "End" ? tabs.length - 1 : step ? (i + step + tabs.length) % tabs.length : null;
    if (to === null) return;
    e.preventDefault();
    tabRefs.current[tabs[to].key]?.focus();
    pickTab(tabs[to].key);
  };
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
                  <span>{title(x)}</span><Icon name="chevron_right" size="sm" />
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
          <div className="zh-tabs" role="tablist" aria-label={`${title(p)} tabs`}>
            {tabs.map((x, i) => (
              <button key={x.key} type="button" role="tab" id={`zh-tab-${x.key}`} aria-selected={x.key === t.key} aria-controls="zh-tabpanel"
                tabIndex={x.key === t.key ? 0 : -1} ref={(el) => { tabRefs.current[x.key] = el; }}
                onClick={() => pickTab(x.key)} onKeyDown={(e) => onTabKey(e, i)}>
                {x.term ? x.term(term) : x.label}
              </button>
            ))}
          </div>
        )}
        <div key={`${s.key}/${p.key}/${t?.key ?? ""}`} className="zs-page" {...(tabs ? { role: "tabpanel", id: "zh-tabpanel", "aria-labelledby": `zh-tab-${t.key}` } : {})}>
          {shown?.render(context)}
        </div>
      </div>
    </section>
  );
}
