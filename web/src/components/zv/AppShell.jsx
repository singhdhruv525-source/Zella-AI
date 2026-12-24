import {
  Sidebar, SidebarContent, SidebarFooter, SidebarGroup, SidebarGroupContent, SidebarGroupLabel, SidebarHeader,
  SidebarInset, SidebarMenu, SidebarMenuBadge, SidebarMenuButton, SidebarMenuItem, SidebarMenuSub, SidebarMenuSubButton,
  SidebarMenuSubItem, SidebarProvider, SidebarTrigger, useSidebar,
} from "@/components/ui/sidebar";
import { Icon } from "@/Icon";

// The page frame for the admin dashboard and the CRM, built on the shadcn sidebar: a sidebar from 1024px, a sheet
// below that, and a skip link to the content (UX-17). The menu is data: nav = [{ label?, items: [{ id, label, icon,
// href?, onSelect?, badge?, children?: [{ id, label, href?, onSelect? }] }] }]. An item with children opens them under
// it while one of them is the current page. A group's notice is a line of words under its label. An item with an href is a
// link, so it opens in a new tab the usual ways; onSelect gets the click (call preventDefault to open it in place).
// menu replaces the list while it loads or when it couldn't. collapsible ("icon" | "offcanvas") and variant ("sidebar" |
// "floating" | "inset") are the kit's own sidebar choices; open and onOpenChange hold it folded or not from outside. Callers build it from the business's effective configuration, never from an
// industry check in code (BIZ-10).
// One row's link or button. On a phone or tablet, choosing a page closes the sheet it was in.
function ItemButton({ item, active, current }) {
  const { isMobile, setOpenMobile } = useSidebar();
  const click = (event) => { item.onSelect?.(event); if (isMobile) setOpenMobile(false); };
  const inner = <><Icon name={item.icon} size="sm" /><span>{item.label}</span></>;
  return (
    <SidebarMenuButton asChild isActive={active} tooltip={item.label} aria-current={current ? "page" : undefined} onClick={click}>
      {item.href ? <a href={item.href}>{inner}</a> : <button type="button">{inner}</button>}
    </SidebarMenuButton>
  );
}

export function AppShell({ nav = [], current, brand, header, footer, menu, collapsible = "icon", variant = "sidebar", open, onOpenChange, contentClassName = "tw:px-4 tw:py-8 tw:lg:px-10", children }) {
  return (
      <SidebarProvider open={open} onOpenChange={onOpenChange}>
        <a
          href="#zv-main"
          className="zv tw:sr-only tw:focus:not-sr-only tw:focus:fixed tw:focus:top-2 tw:focus:left-2 tw:focus:z-50 tw:focus:rounded-md tw:focus:bg-card tw:focus:px-4 tw:focus:py-2 tw:focus:text-foreground tw:focus:ring-[3px] tw:focus:ring-[var(--ring)]"
        >
          Skip to main content
        </a>
        <Sidebar collapsible={collapsible} variant={variant}>
          {brand ? <SidebarHeader>{brand}</SidebarHeader> : null}
          <SidebarContent role="navigation" aria-label="Main navigation">
            {menu ?? nav.map((group, gi) => (
              <SidebarGroup key={group.label ?? gi}>
                {group.label ? <SidebarGroupLabel>{group.label}</SidebarGroupLabel> : null}
                {group.notice ? <p className="tw:px-3 tw:py-1 tw:text-xs tw:text-muted-foreground tw:group-data-[collapsible=icon]:hidden">{group.notice}</p> : null}
                <SidebarGroupContent>
                  <SidebarMenu>
                    {group.items.map((item) => (
                      <SidebarMenuItem key={item.id}>
                        <ItemButton item={item} current={item.id === current}
                          active={item.id === current || Boolean(item.children?.some((c) => c.id === current))} />
                        {item.badge ? <SidebarMenuBadge>{item.badge}<span className="tw:sr-only"> {item.badgeLabel ?? "waiting"}</span></SidebarMenuBadge> : null}
                        {item.children && (item.id === current || item.children.some((c) => c.id === current)) ? (
                          <SidebarMenuSub>
                            {item.children.map((c) => (
                              <SidebarMenuSubItem key={c.id}>
                                <SidebarMenuSubButton asChild isActive={c.id === current}>
                                  {c.href ? (
                                    <a href={c.href} onClick={c.onSelect} aria-current={c.id === current ? "page" : undefined}>{c.label}</a>
                                  ) : (
                                    <button type="button" onClick={c.onSelect} aria-current={c.id === current ? "page" : undefined}>{c.label}</button>
                                  )}
                                </SidebarMenuSubButton>
                              </SidebarMenuSubItem>
                            ))}
                          </SidebarMenuSub>
                        ) : null}
                      </SidebarMenuItem>
                    ))}
                  </SidebarMenu>
                </SidebarGroupContent>
              </SidebarGroup>
            ))}
          </SidebarContent>
          {footer ? <SidebarFooter>{footer}</SidebarFooter> : null}
        </Sidebar>
        <SidebarInset className="tw:min-w-0">
          <header className="tw:sticky tw:top-0 tw:z-10 tw:flex tw:min-h-16 tw:items-center tw:gap-1.5 tw:border-b tw:border-border tw:bg-background/90 tw:px-2 tw:sm:gap-3 tw:sm:px-4 tw:backdrop-blur tw:lg:px-8">
            <SidebarTrigger className="tw:lg:hidden" />
            <div className="tw:min-w-0 tw:flex-1">{header}</div>
          </header>
          {/* the frame around it is already the page's <main> */}
          <div id="zv-main" tabIndex={-1} className={`tw:min-w-0 tw:flex-1 tw:outline-none ${contentClassName}`}>
            {children}
          </div>
        </SidebarInset>
      </SidebarProvider>
  );
}
