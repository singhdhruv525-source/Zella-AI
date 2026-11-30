// The row of links at the top of an admin page to the other pages of its menu section (navigation/adminSections.js),
// for example Platform operations | Automations | Integrations. Plain links between pages, each with its own address:
// aria-current marks the open one. On a phone the row scrolls sideways inside itself.
import "./sectionLinks.css";

export function SectionLinks({ section, pages, active, onPick }) {
  return (
    <nav className="zs-section-links" aria-label={`${section} pages`}>
      {pages.map(({ page, title, href }) => (
        <a key={page} href={href} className="zs-section-link" aria-current={page === active ? "page" : undefined}
          onClick={(event) => {
            if (!onPick || event.defaultPrevented || event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
            event.preventDefault();
            if (page !== active) onPick(page);
          }}>
          {title}
        </a>
      ))}
    </nav>
  );
}
