import {
  Sidebar, SidebarContent, SidebarFooter, SidebarGroup, SidebarGroupContent, SidebarGroupLabel, SidebarHeader,
  SidebarInset, SidebarMenu, SidebarMenuBadge, SidebarMenuButton, SidebarMenuItem, SidebarMenuSub, SidebarMenuSubButton,
  SidebarMenuSubItem, SidebarProvider, SidebarTrigger,
} from "@/components/ui/sidebar";
import { Icon } from "@/Icon";

// The page frame for the admin dashboard and the CRM, built on the shadcn sidebar: a sidebar from 1024px, a sheet
// below that, and a skip link to the content (UX-17). The menu is data: nav = [{ label?, items: [{ id, label, icon,
// href?, onSelect?, badge?, children?: [{ id, label, href?, onSelect? }] }] }]. An item with children opens them under
// it while one of them is the current page. Callers build it from the business's effective configuration, never from an
// industry check in code (BIZ-10).
export function AppShell({ nav = [], current, brand, header, footer, children }) {
  return (
      <SidebarProvider>
        <a
          href="#zv-main"
          className="zv tw:sr-only tw:focus:not-sr-only tw:focus:fixed tw:focus:top-2 tw:focus:left-2 tw:focus:z-50 tw:focus:rounded-md tw:focus:bg-card tw:focus:px-4 tw:focus:py-2 tw:focus:text-foreground tw:focus:ring-[3px] tw:focus:ring-[var(--ring)]"
        >
          Skip to main content
        </a>
        <Sidebar collapsible="icon">
          {brand ? <SidebarHeader>{brand}</SidebarHeader> : null}
          <SidebarContent>
            {nav.map((group, gi) => (
              <SidebarGroup key={group.label ?? gi}>
                {group.label ? <SidebarGroupLabel>{group.label}</SidebarGroupLabel> : null}
                <SidebarGroupContent>
                  <SidebarMenu>
                    {group.items.map((item) => (
                      <SidebarMenuItem key={item.id}>
                        <SidebarMenuButton
                          asChild={Boolean(item.href)}
                          isActive={item.id === current || Boolean(item.children?.some((c) => c.id === current))}
                          tooltip={item.label}
                          aria-current={item.id === current ? "page" : undefined}
                          onClick={item.href ? undefined : item.onSelect}
                        >
                          {item.href ? (
                            <a href={item.href}><Icon name={item.icon} size="sm" /><span>{item.label}</span></a>
                          ) : (
                            <><Icon name={item.icon} size="sm" /><span>{item.label}</span></>
                          )}
                        </SidebarMenuButton>
                        {item.badge ? <SidebarMenuBadge>{item.badge}</SidebarMenuBadge> : null}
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
        <SidebarInset>
          <header className="tw:sticky tw:top-0 tw:z-10 tw:flex tw:min-h-16 tw:items-center tw:gap-3 tw:border-b tw:border-border tw:bg-background/90 tw:px-4 tw:backdrop-blur tw:lg:px-8">
            <SidebarTrigger className="tw:lg:hidden" />
            <div className="tw:min-w-0 tw:flex-1">{header}</div>
          </header>
          <main id="zv-main" tabIndex={-1} className="tw:min-w-0 tw:flex-1 tw:px-4 tw:py-8 tw:outline-none tw:lg:px-10">
            {children}
          </main>
        </SidebarInset>
      </SidebarProvider>
  );
}
