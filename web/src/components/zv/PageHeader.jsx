import { Button } from "@/components/ui/button";
import { Icon } from "@/Icon";

// A page title, an optional one line summary and at most one primary action (UX-7). action.phoneBar: the phone's
// bottom bar holds the same action, so on a phone this button hides there (phone-nav.css). titleRef: a page that moves
// focus to its title after an action (the title then takes focus from code only, tabIndex -1).
export function PageHeader({ title, summary, action, titleRef }) {
  return (
    <header className="zv tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-4 tw:pb-6">
      <div className="tw:min-w-0">
        <h1 ref={titleRef} tabIndex={titleRef ? -1 : undefined} className="tw:m-0 tw:font-[family-name:var(--zella-display,var(--zella-font))] tw:text-[length:var(--zella-text-page)] tw:font-bold tw:leading-tight tw:tracking-[-0.02em] tw:text-foreground">{title}</h1>
        {summary ? <p className="tw:mt-2 tw:mb-0 tw:text-[length:var(--zella-text-md)] tw:text-muted-foreground">{summary}</p> : null}
      </div>
      {action ? (
        <Button onClick={action.onClick} disabled={action.disabled} data-pn-page-action={action.phoneBar ? "" : undefined}>
          {action.icon ? <Icon name={action.icon} size="sm" /> : null}
          {action.label}
        </Button>
      ) : null}
    </header>
  );
}
