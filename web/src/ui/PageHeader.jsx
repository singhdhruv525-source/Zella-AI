// The page heading: the menu group as a small eyebrow, the page title in the industry's words, one line on what the
// page is for, and the page's actions.
export function PageHeader({ eyebrow, title, description, actions }) {
  return (
    <header className="zb-head">
      <div>
        {eyebrow && <p className="zb-head-eyebrow">{eyebrow}</p>}
        <h1 className="zb-head-title">{title}</h1>
        {description && <p className="zb-head-desc">{description}</p>}
      </div>
      {actions && <div className="zb-head-actions">{actions}</div>}
    </header>
  );
}
