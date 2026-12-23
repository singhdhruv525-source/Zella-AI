import { useMemo, useState } from "react";
import { Icon as UIIcon } from "../BusinessUI";
import TopTabs, { PillNav } from "../ui/TopTabs";
import "./settings.css";

// The Settings workspace shared by the admin dashboard and the business app.
// Categories and their subsettings come from a registry, so new settings only
// need a registry entry. Address: <base>/<category>/<subsetting>.
//
// registry: [{ key, label, icon, items: [{ key, label, keywords?, render(ctx) }] }]
//
// layout "tabs" (the admin's Settings, owner decision MA6, the top tabs mock-up): the categories as one row of tabs, the
// open category's pages as a second row, the search in the header band, and the page at the full width. Without it (the
// business app) the tree stays on the left.

// "read-only" and "read only" find the same pages: hyphens count as spaces on both sides
const plain = (s) => s.toLowerCase().replace(/-/g, " ").replace(/\s+/g, " ");
function matches(text, words) {
  const hay = plain(text);
  return words.every((w) => hay.includes(plain(w)));
}

export default function SettingsWorkspace({ title = "Settings", description, registry, category, item, base, go, Icon, context, layout = "tree", refused = false }) {
  const [query, setQuery] = useState("");
  const [open, setOpen] = useState(() => new Set(category ? [category] : []));

  const cat = registry.find((c) => c.key === category) ?? registry[0];
  const sub = cat.items.find((i) => i.key === item) ?? cat.items[0];
  const wrongAddress = (category && !registry.some((c) => c.key === category)) || (item && !cat.items.some((i) => i.key === item));
  const href = (c, i) => `${base}/${c.key}/${i.key}`;
  const pick = (c, i) => { setQuery(""); go(href(c, i)); };

  const results = useMemo(() => {
    const words = plain(query).trim().split(" ").filter(Boolean);
    if (!words.length) return null;
    return registry.flatMap((c) => c.items
      .filter((i) => matches(`${c.label} ${i.label} ${i.keywords ?? ""}`, words))
      .map((i) => ({ c, i })));
  }, [query, registry]);

  const toggle = (key) => setOpen((s) => {
    const next = new Set(s);
    if (next.has(key)) next.delete(key); else next.add(key);
    return next;
  });
  const isOpen = (key) => open.has(key) || key === cat.key;

  const searchBox = (
    <label className="zs-search">
      <Icon name="search" />
      <input type="search" value={query} placeholder="Search settings" aria-label="Search settings"
        onChange={(e) => setQuery(e.target.value)}
        onKeyDown={(e) => { if (e.key === "Enter" && results?.[0]) pick(results[0].c, results[0].i); if (e.key === "Escape") setQuery(""); }} />
    </label>
  );
  const resultList = results && (
    <ul className="zs-results" aria-label="Search results">
      {!results.length && <li className="zs-empty">No settings match "{query.trim()}".</li>}
      {results.map(({ c, i }) => (
        <li key={`${c.key}/${i.key}`}>
          <button type="button" onClick={() => pick(c, i)}>
            <strong>{i.label}</strong><small>{c.label}</small>
          </button>
        </li>
      ))}
    </ul>
  );
  const page = (
    <>
      {wrongAddress && <div className="zs-banner warn" role="status">{refused ? "Your role can't open that settings page" : "That settings page doesn't exist"}, so here is {sub.label}.</div>}
      <div key={`${cat.key}/${sub.key}`} className="zs-page">
        <h2 className="zs-title">{sub.label}</h2>
        {sub.description && <p className="zs-desc">{sub.description}</p>}
        {sub.render(context)}
      </div>
    </>
  );

  if (layout === "tabs") {
    return (
      <section className="zs zs-tabs">
        <TopTabs tint="calm" label={title} mark={<Icon name={cat.icon} />} eyebrow={description} title={title}
          actions={[{ key: "search", node: searchBox }]}
          tabs={{
            label: `${title} categories`, idPrefix: "zs-cat", current: cat.key, controls: () => "zs-cat-panel",
            onSelect: (key) => { const c = registry.find((x) => x.key === key); if (c) pick(c, c.items[0]); },
            groups: [{ key: "all", label: "", tabs: registry.map((c) => ({ key: c.key, label: c.label })) }],
          }}
          below={cat.items.length > 1 && (
            <PillNav label={`${cat.label} pages`} className="zt-sub" current={sub.key} onGo={(key) => pick(cat, cat.items.find((i) => i.key === key))}
              items={cat.items.map((i) => ({ key: i.key, label: i.label, href: href(cat, i) }))} />
          )} />
        {resultList && <div className="zs-results-box">{resultList}</div>}
        <div className="zs-body" id="zs-cat-panel" role="tabpanel" aria-labelledby={`zs-cat-tab-${cat.key}`}>{page}</div>
      </section>
    );
  }

  return (
    <section className="zs">
      <header className="zs-head">
        <div>
          <h1>{title}</h1>
          {description && <p>{description}</p>}
        </div>
      </header>

      <div className="zs-layout">
        <nav className="zs-nav" aria-label="Settings">
          {searchBox}

          {/* Small screens: one menu instead of the tree. */}
          <select className="zs-mobile" aria-label="Choose a setting" value={`${cat.key}/${sub.key}`}
            onChange={(e) => { const [c, i] = e.target.value.split("/"); go(`${base}/${c}/${i}`); }}>
            {registry.map((c) => (
              <optgroup key={c.key} label={c.label}>
                {c.items.map((i) => <option key={i.key} value={`${c.key}/${i.key}`}>{i.label}</option>)}
              </optgroup>
            ))}
          </select>

          {results ? (
            resultList
          ) : (
            <ul className="zs-tree">
              {registry.map((c) => (
                <li key={c.key} className={c.key === cat.key ? "current" : ""}>
                  <button type="button" className="zs-cat" aria-expanded={isOpen(c.key)} onClick={() => toggle(c.key)}>
                    <Icon name={c.icon} />
                    <span className="zs-cat-label" title={c.label}>{c.label}</span>
                    <span className={`zs-chev${isOpen(c.key) ? " open" : ""}`} aria-hidden="true"><UIIcon name="chevron_right" size="sm" /></span>
                  </button>
                  {isOpen(c.key) && (
                    <ul>
                      {c.items.map((i) => {
                        const active = c.key === cat.key && i.key === sub.key;
                        return (
                          <li key={i.key}>
                            <a href={href(c, i)} className={active ? "active" : ""} title={i.label} aria-current={active ? "page" : undefined}
                              onClick={(e) => { if (e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return; e.preventDefault(); pick(c, i); }}>{i.label}</a>
                          </li>
                        );
                      })}
                    </ul>
                  )}
                </li>
              ))}
            </ul>
          )}
        </nav>

        <div className="zs-body">
          <div className="zs-crumbs" aria-label="Breadcrumb">
            <a href={base} onClick={(e) => { if (e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return; e.preventDefault(); go(href(registry[0], registry[0].items[0])); }}>{title}</a>
            <span>/</span>
            <a href={href(cat, cat.items[0])} onClick={(e) => { if (e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return; e.preventDefault(); go(href(cat, cat.items[0])); }}>{cat.label}</a>
            <span>/</span>
            <strong>{sub.label}</strong>
          </div>
          {page}
        </div>
      </div>
    </section>
  );
}
