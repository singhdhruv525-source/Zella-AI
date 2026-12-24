// The CRM's header and sidebar top, as the UI Kit's Dashboard Shell has them (owner approved 22 Dec 2026): the business
// switcher, notifications, light and dark (when ready), Customize and the account menu; the search sits in the sidebar.
import { hasBusinessSettings } from "../settings/settingsAccess.js";
import { useEffect, useState } from "react";
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Button } from "@/components/ui/button";
import { CommandDialog, CommandEmpty, CommandGroup, CommandInput, CommandItem, CommandList } from "@/components/ui/command";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuLabel, DropdownMenuSeparator, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { SidebarTrigger } from "@/components/ui/sidebar";
import { Icon } from "@/Icon";
import { CustomizePanel, ModeButton } from "@/customize/CustomizePanel";
import { SidebarBrand } from "./SidebarBrand";

const initialsOf = (name) => (name || "?").split(/[\s@]+/).filter(Boolean).slice(0, 2).map((w) => w[0].toUpperCase()).join("");
const ROW = "tw:min-h-[var(--zella-tap-min)] tw:gap-2";

function BusinessLogo({ name, url, small }) {
  const size = small ? "tw:size-6 tw:text-[length:var(--zella-text-xs)]" : "tw:size-7 tw:text-xs";
  return url
    ? <img src={url} alt="" className={`${size} tw:shrink-0 tw:rounded-full tw:object-cover`} />
    : <span aria-hidden="true" className={`${size} tw:grid tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-primary tw:font-semibold tw:text-primary-foreground`}>{initialsOf(name)}</span>;
}

// Switch business, or open this one's settings.
export function BusinessSwitcher({ workspace, workspaces, config, onSwitch, onGo, canManage }) {
  const about = [config?.industry?.name ?? workspace.industry, config?.location].filter(Boolean).join(", ");
  const settings = !hasBusinessSettings(workspace.role) ? [] : [["storefront", "Business profile", "settings/profile/info"], ["widgets", "Modules and industry", "settings/industry/modules"],
    ...(canManage ? [["group_add", "Team members", "settings/team/members"]] : []), ["credit_card", "Plan and billing", "settings/billing/plan"]];
  return (
    <DropdownMenu modal={false}>
      <DropdownMenuTrigger asChild>
        <Button variant="ghost" className="tw:min-w-0 tw:max-w-72 tw:shrink tw:gap-2 tw:px-1.5 tw:sm:px-2.5" aria-label={`${workspace.name}. Switch business or open its settings`}>
          <BusinessLogo name={workspace.name} url={config?.logo_url} />
          <span className="tw:hidden tw:min-w-0 tw:truncate tw:font-medium tw:sm:inline">{workspace.name}</span>
          <Icon name="unfold_more" size="sm" className="tw:text-muted-foreground" />
        </Button>
      </DropdownMenuTrigger>
      <DropdownMenuContent align="start" className="tw:w-72">
        <DropdownMenuLabel className="tw:text-xs tw:text-muted-foreground">{workspaces.length > 1 ? "Your businesses" : "Your business"}</DropdownMenuLabel>
        {[workspace, ...workspaces.filter((w) => w.id !== workspace.id)].map((w, i) => (
          <DropdownMenuItem key={w.id} className={ROW} aria-current={i === 0 ? "true" : undefined} onSelect={() => { if (i > 0) onSwitch(w.id); }}>
            <BusinessLogo small name={w.name} url={i === 0 ? config?.logo_url : null} />
            <span className="tw:flex tw:min-w-0 tw:flex-1 tw:flex-col tw:leading-tight"><span className="tw:truncate tw:font-medium">{w.name}</span><span className="tw:truncate tw:text-xs tw:text-muted-foreground">{i === 0 ? about || "Industry not set" : `${w.industry ?? "Industry not set"}, ${w.role}`}</span></span>
            {i === 0 ? <Icon name="check" size="sm" /> : null}
          </DropdownMenuItem>
        ))}
        {settings.length > 0 && <DropdownMenuSeparator />}
        {settings.map(([icon, label, path]) => <DropdownMenuItem key={path} className={ROW} onSelect={() => onGo(path)}><Icon name={icon} size="sm" />{label}</DropdownMenuItem>)}
      </DropdownMenuContent>
    </DropdownMenu>
  );
}

// Who is signed in, their role and their own settings.
export function UserMenu({ email, name, role, onGo, onSignOut }) {
  const item = ([icon, label, path]) => <DropdownMenuItem key={path} className={ROW} onSelect={() => onGo(path)}><Icon name={icon} size="sm" />{label}</DropdownMenuItem>;
  const face = <Avatar className="tw:size-8"><AvatarFallback className="tw:text-xs">{initialsOf(name || email)}</AvatarFallback></Avatar>;
  return (
    <DropdownMenu modal={false}>
      <DropdownMenuTrigger asChild><Button variant="ghost" size="icon" className="tw:rounded-full" aria-label="Your account">{face}</Button></DropdownMenuTrigger>
      <DropdownMenuContent align="end" className="tw:w-64">
        <DropdownMenuLabel className="tw:flex tw:items-center tw:gap-3 tw:py-2">
          {face}
          <span className="tw:flex tw:min-w-0 tw:flex-col tw:leading-tight"><span className="tw:truncate tw:font-semibold">{name || email}</span><span className="tw:truncate tw:text-xs tw:font-normal tw:text-muted-foreground">{name ? `${email}, ${role}` : role}</span></span>
        </DropdownMenuLabel>
        <DropdownMenuSeparator />
        {[["person", "My profile", "settings/me/profile"], ["lock", "Password and security", "settings/me/security"], ["palette", "Appearance", "settings/me/appearance"], ...(hasBusinessSettings(role.toLowerCase()) ? [["credit_card", "Plan and billing", "settings/billing/plan"]] : []), ["notifications", "Notification settings", "settings/notifications/history"]].map(item)}
        <DropdownMenuSeparator />
        {item(["help", "Help and support", "settings/help/tickets"])}
        <DropdownMenuSeparator />
        <DropdownMenuItem className={ROW} onSelect={onSignOut}><Icon name="logout" size="sm" />Sign out</DropdownMenuItem>
      </DropdownMenuContent>
    </DropdownMenu>
  );
}

export function CrmHeader({ switcher, bell, account }) {
  return (
    <div className="zv tw:flex tw:w-full tw:min-w-0 tw:items-center tw:gap-1.5">
      <SidebarTrigger className="tw:hidden tw:lg:inline-flex" />
      <BusinessSwitcher {...switcher} />
      <div className="tw:ms-auto tw:flex tw:shrink-0 tw:items-center tw:sm:gap-1">
        {bell}
        <ModeButton />
        <CustomizePanel />
        <UserMenu {...account} />
      </div>
    </div>
  );
}

// The sidebar's top: the logo and the search. Folded to icons, only the bars and the magnifier show.
export function CrmBrand({ onSearch }) {
  return (
    <div className="zv tw:flex tw:flex-col tw:gap-2 tw:px-1 tw:pt-2">
      <SidebarBrand />
      <button type="button" onClick={onSearch} aria-label="Search" aria-keyshortcuts="Meta+K Control+K" className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:w-full tw:items-center tw:gap-2 tw:rounded-[var(--zella-radius-md)] tw:border tw:border-border tw:bg-card tw:px-2.5 tw:text-sm tw:text-muted-foreground tw:outline-none tw:hover:bg-accent tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:group-data-[collapsible=icon]:justify-center tw:group-data-[collapsible=icon]:border-0">
        <Icon name="search" size="sm" />
        <span className="tw:flex-1 tw:text-left tw:group-data-[collapsible=icon]:hidden">Search</span>
        <kbd className="tw:hidden tw:rounded-md tw:border tw:border-border tw:px-1.5 tw:text-xs tw:lg:block tw:group-data-[collapsible=icon]:hidden">⌘K</kbd>
      </button>
    </div>
  );
}

// Search (⌘K or Ctrl+K): the customer list for the words typed, the quick actions this person may use, and every page
// in their own menu. customers: the industry's word; onFind(words) opens the list with them.
export function CommandSearch({ open, onOpenChange, customers, onFind, pages, onPage, actions }) {
  const [words, setWords] = useState("");
  useEffect(() => {
    const onKey = (e) => { if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === "k") { e.preventDefault(); onOpenChange(true); } };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [onOpenChange]);
  const done = (run) => () => { onOpenChange(false); setWords(""); run(); };
  const row = "tw:min-h-[var(--zella-tap-min)]";
  return (
    <CommandDialog open={open} onOpenChange={onOpenChange} title="Search" description={`Find ${customers}, pages and actions`} className="zv" showCloseButton={false}>
      <CommandInput className="tw:border-0! tw:shadow-none! tw:outline-none!" value={words} onValueChange={setWords} placeholder={`Search ${customers} and pages`} />
      <CommandList>
        <CommandEmpty>Nothing found.</CommandEmpty>
        {words.trim() ? (
          <CommandGroup heading={customers.charAt(0).toUpperCase() + customers.slice(1)} forceMount>
            <CommandItem forceMount className={row} value={`find ${words}`} onSelect={done(() => onFind(words.trim()))}><Icon name="search" size="sm" />Find {customers} matching "{words.trim()}"</CommandItem>
          </CommandGroup>
        ) : null}
        <CommandGroup heading="Pages">
          {pages.map((p) => <CommandItem key={p.id} className={row} value={`page ${p.label}`} onSelect={done(() => onPage(p))}><Icon name={p.icon} size="sm" />{p.label}</CommandItem>)}
        </CommandGroup>
        {actions.length ? (
          <CommandGroup heading="Actions">
            {actions.map((a) => <CommandItem key={a.key} className={row} value={`action ${a.label}`} onSelect={done(a.onClick)}><Icon name={a.icon} size="sm" />{a.label}</CommandItem>)}
          </CommandGroup>
        ) : null}
      </CommandList>
    </CommandDialog>
  );
}

// The pages an item holds, as a row of links at the top of each of them (Calls: All calls, Needs attention, Callbacks,
// Transcripts). They become real tabs as each page is rebuilt; until then each link opens the page as it is today.
export function PageFamily({ item, isActive, hrefOf, onOpen }) {
  if (!item || item.ownTabs || item.pages.length < 2) return null;
  return (
    <nav aria-label={`${item.label} pages`} className="zv tw:mb-4 tw:max-w-full tw:overflow-x-auto">
      <ul className="tw:inline-flex tw:items-center tw:gap-1 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:bg-card tw:p-1">
        {item.pages.map((p) => (
          <li key={p.id}>
            <a href={hrefOf(p)} onClick={(e) => onOpen(e, p)} aria-current={isActive(p) ? "page" : undefined}
              className="tw:flex tw:min-h-9 tw:items-center tw:rounded-[var(--zella-radius-control)] tw:px-3 tw:text-sm tw:font-medium tw:whitespace-nowrap tw:text-muted-foreground tw:outline-none tw:pointer-coarse:min-h-[var(--zella-tap-min)] tw:hover:text-foreground tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:focus-visible:ring-inset tw:aria-[current=page]:bg-[var(--zella-nav-active)] tw:aria-[current=page]:font-semibold tw:aria-[current=page]:text-foreground">
              {p.label}
            </a>
          </li>
        ))}
      </ul>
    </nav>
  );
}
