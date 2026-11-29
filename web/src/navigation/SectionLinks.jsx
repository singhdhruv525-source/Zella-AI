// The row of links at the top of an admin page to the other pages of its menu section (navigation/adminSections.js),
// for example Platform operations | Automations | Integrations. Plain links between pages, each with its own address:
// aria-current marks the open one. On a phone the row scrolls sideways inside itself.
import "./sectionLinks.css";

export function SectionLinks({ section, pages, active, onPick }) {
  return (
    <nav className="zs-section-links" aria-label={`${section} pages`}>
      {pages.map(({ page, title }) => (
        <button key={page} type="button" className="zs-section-link" aria-current={page === active ? "page" : undefined}
          onClick={() => page !== active && onPick(page)}>
          {title}
        </button>
      ))}
    </nav>
  );
}
