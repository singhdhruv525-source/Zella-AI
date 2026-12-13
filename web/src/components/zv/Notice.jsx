import { Icon } from "@/Icon";
import { cn } from "@/lib/utils";

// A notice inside a card: stale data, a filter that is on, what a decision did. tone "warning" for something that may
// be out of date or failed, "info" otherwise. role, tabIndex and ref pass through (a notice that receives focus after
// an action, or an alert). Moved from the Businesses list (BusinessesPage.jsx) so pages share one notice.
const NOTICE_TONES = {
  warning: "tw:border-[var(--zella-warning-border)] tw:bg-[var(--zella-warning-bg)]",
  info: "tw:border-border tw:bg-[var(--zella-alt)]",
};
export function Notice({ tone = "info", icon, title, children, action, className, ...rest }) {
  return (
    <div role="status" {...rest} className={cn("zv tw:flex tw:flex-wrap tw:items-start tw:gap-3 tw:rounded-[var(--zella-radius-control)] tw:border tw:px-4 tw:py-3 tw:text-sm tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring", NOTICE_TONES[tone], className)}>
      <Icon name={icon} size="sm" className={tone === "warning" ? "tw:text-[var(--zella-warning)]" : "tw:text-muted-foreground"} />
      <div className="tw:min-w-0 tw:flex-1 tw:basis-48">
        {title && <strong className="tw:block tw:font-semibold tw:text-foreground">{title}</strong>}
        {children}
      </div>
      {action}
    </div>
  );
}
