// The Overview's numbers in one card, laid out like the shadcn UI Kit CRM dashboard's "Performance overview" (D-281).
// Each figure is a link only when the admin may open that page (OwnerDashboard.jsx builds `links`); a figure that
// didn't load says so in words, never a made-up 0 (the caller passes `metric()` text).
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Icon } from "@/Icon";

const CELL = "zv tw:group tw:flex tw:min-w-0 tw:flex-col tw:gap-1.5 tw:px-6 tw:py-5 tw:text-left tw:text-foreground tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-[var(--ring)]";

export function GlanceMetric({ label, value, note, href, onClick }) {
  const body = (
    <>
      <span className="tw:flex tw:items-center tw:justify-between tw:gap-2 tw:text-sm tw:text-muted-foreground">
        {label}
        {href || onClick ? <Icon name="chevron_right" size="sm" className="tw:opacity-60 tw:group-hover:opacity-100" /> : null}
      </span>
      <span className="tw:font-[family-name:var(--zella-display,var(--zella-font))] tw:text-[length:var(--zella-text-kpi)] tw:font-bold tw:leading-none tw:tracking-[-0.02em] tw:tabular-nums">{value}</span>
      {note ? <span className="tw:text-sm tw:text-muted-foreground">{note}</span> : null}
    </>
  );
  if (href) {
    return (
      <a href={href} className={`${CELL} tw:hover:bg-[var(--zella-nav-hover)]`} onClick={onClick && ((event) => {
        if (event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
        event.preventDefault();
        onClick();
      })}>{body}</a>
    );
  }
  if (onClick) return <button type="button" className={`${CELL} tw:hover:bg-[var(--zella-nav-hover)]`} onClick={onClick}>{body}</button>;
  return <div className={CELL}>{body}</div>;
}

export function GlanceCard({ title, description, children }) {
  return (
    <Card data-section="glance" className="zv tw:gap-0 tw:overflow-hidden tw:rounded-[var(--zella-radius-lg)] tw:py-0 tw:shadow-[var(--zella-shadow-md)]">
      <CardHeader className="tw:px-6 tw:pt-5 tw:pb-4">
        <CardTitle className="tw:text-lg">{title}</CardTitle>
        {description ? <CardDescription>{description}</CardDescription> : null}
      </CardHeader>
      <CardContent className="tw:grid tw:border-t tw:border-border tw:p-0 tw:sm:grid-cols-2 tw:xl:grid-cols-5 tw:[&>*]:border-border tw:[&>*:not(:last-child)]:border-b tw:xl:[&>*:not(:last-child)]:border-b-0 tw:xl:[&>*:not(:last-child)]:border-e">
        {children}
      </CardContent>
    </Card>
  );
}
