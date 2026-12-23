// One of the Overview's numbers, as the shadcn UI Kit's Website Analytics stat card (D-283). The whole card is a link
// only when the admin may open that page (OwnerDashboard.jsx builds `links`); a figure that didn't load says so in
// words, never a made-up 0 (the caller passes metric() text).
import { Card, CardAction, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Icon } from "@/Icon";

export function StatCard({ label, value, note, href, onClick }) {
  const body = (
    <Card className="zv tw:h-full tw:gap-3 tw:py-5 tw:shadow-[var(--zella-shadow-md)] tw:group-hover:border-[var(--zella-border-strong)]">
      <CardHeader className="tw:px-5">
        <CardTitle className="tw:text-sm tw:font-normal tw:text-muted-foreground">{label}</CardTitle>
        {href || onClick ? <CardAction><Icon name="chevron_right" size="sm" className="tw:text-muted-foreground" /></CardAction> : null}
      </CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-1 tw:px-5">
        <span data-stat-value className="tw:font-[family-name:var(--zella-display,var(--zella-font))] tw:text-[28px] tw:font-semibold tw:leading-none tw:tracking-[-0.02em] tw:tabular-nums">{value}</span>
        {note ? <span className="tw:text-sm tw:text-muted-foreground">{note}</span> : null}
      </CardContent>
    </Card>
  );
  const cls = "zv tw:group tw:block tw:rounded-[var(--zella-radius-lg)] tw:text-left tw:text-foreground tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-[var(--ring)]";
  if (href) {
    return (
      <a href={href} className={cls} onClick={onClick && ((event) => {
        if (event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
        event.preventDefault();
        onClick();
      })}>{body}</a>
    );
  }
  if (onClick) return <button type="button" className={cls} onClick={onClick}>{body}</button>;
  return <div className="zv">{body}</div>;
}

// The row of numbers: one column on phones, two on tablets, all five side by side on wide screens.
export function StatRow({ children }) {
  return <div data-section="stats" className="zv tw:grid tw:grid-cols-1 tw:gap-4 tw:sm:grid-cols-2 tw:lg:grid-cols-3 tw:xl:grid-cols-5">{children}</div>;
}
