// Development only: the phone frame and native parts for the Zella Voice app's sign-up mock-up (/dev/mockups/app-*).
// Two looks of the same screen: iOS (large titles, inset grouped lists, a back chevron, the home indicator) and
// Android (Material 3: a top app bar, filled buttons, M3 switches and bottom sheets, the gesture bar). The Zella Voice
// palette, tokens and Geist (the app's own look, D-58, is still open). Built to be looked at in a 390 by 844 window.
import { cloneElement, isValidElement, useState } from "react";
import { Icon } from "@/Icon";

export const IOS = "ios";
export const ANDROID = "android";

function StatusBar({ os, dark }) {
  const ink = dark ? "tw:text-[var(--zella-on-primary)]" : "tw:text-foreground";
  return os === IOS ? (
    <div className={`tw:flex tw:h-[47px] tw:shrink-0 tw:items-end tw:justify-between tw:px-7 tw:pb-1.5 ${ink}`} aria-hidden="true">
      <span className="tw:text-[16px] tw:font-semibold">9:41</span>
      <span className="tw:flex tw:items-center tw:gap-1"><Icon name="signal_cellular_alt" size="sm" /><Icon name="wifi" size="sm" /><Icon name="battery_full" size="sm" className="tw:rotate-90" /></span>
    </div>
  ) : (
    <div className={`tw:flex tw:h-[32px] tw:shrink-0 tw:items-center tw:justify-between tw:px-5 tw:text-[13px] ${ink}`} aria-hidden="true">
      <span className="tw:font-medium">9:41</span>
      <span className="tw:flex tw:items-center tw:gap-1"><Icon name="signal_cellular_alt" size="sm" /><Icon name="wifi" size="sm" /><Icon name="battery_full" size="sm" /></span>
    </div>
  );
}

function HomeBar({ os, dark }) {
  return (
    <div className={`tw:flex tw:shrink-0 tw:items-end tw:justify-center ${os === IOS ? "tw:h-[34px] tw:pb-2" : "tw:h-[24px] tw:pb-2"}`} aria-hidden="true">
      <span className={`tw:rounded-full ${os === IOS ? "tw:h-[5px] tw:w-[134px]" : "tw:h-[4px] tw:w-[108px]"} ${dark ? "tw:bg-[var(--zella-on-primary)]" : "tw:bg-foreground"}`} />
    </div>
  );
}

// the top: a back chevron and a thin progress bar (iOS), or a top app bar with the bar under it (Android)
function TopBar({ os, progress, back, title }) {
  const bar = progress == null ? null : (
    <div className="tw:h-1 tw:flex-1 tw:overflow-hidden tw:rounded-full tw:bg-[var(--zella-subtle)]" role="progressbar" aria-valuenow={Math.round(progress * 100)} aria-valuemin={0} aria-valuemax={100} aria-label="Sign up progress">
      <div className="tw:h-full tw:rounded-full tw:bg-[var(--zella-live)]" style={{ width: `${progress * 100}%` }} />
    </div>
  );
  if (os === IOS) {
    return (
      <div className="tw:flex tw:h-11 tw:shrink-0 tw:items-center tw:gap-3 tw:pl-1 tw:pr-5">
        {back ? <button type="button" aria-label="Back" className="tw:grid tw:size-11 tw:place-items-center"><Icon name="arrow_back_ios_new" /></button> : <span className="tw:w-4" />}
        {bar}
      </div>
    );
  }
  return (
    <div className="tw:shrink-0">
      <div className="tw:flex tw:h-16 tw:items-center tw:gap-1 tw:px-1">
        {back ? <button type="button" aria-label="Back" className="tw:grid tw:size-12 tw:place-items-center tw:rounded-full"><Icon name="arrow_back" /></button> : <span className="tw:w-3" />}
        <span className="tw:text-[22px]">{title ?? ""}</span>
      </div>
      {bar ? <div className="tw:flex tw:px-4">{bar}</div> : null}
    </div>
  );
}

// A whole screen. footer: the bottom area (usually <Primary />); sheet: a bottom sheet open over the screen.
export function Phone({ os, progress, back = true, appTitle, children, footer, sheet, dark = false, bg }) {
  return (
    <div className="zv tw:flex tw:min-h-screen tw:justify-center tw:bg-[var(--zella-subtle)]">
      <div className={`tw:relative tw:flex tw:h-[100dvh] tw:max-h-[932px] tw:w-full tw:max-w-[430px] tw:flex-col tw:overflow-hidden tw:text-foreground ${dark ? "tw:bg-primary tw:text-[var(--zella-on-primary)]" : ""}`}
        style={dark ? undefined : { background: bg ?? (os === IOS ? "var(--zella-card)" : "var(--zella-bg)") }}>
        <StatusBar os={os} dark={dark} />
        {progress !== undefined || back ? <TopBar os={os} progress={progress} back={back} title={appTitle} /> : null}
        <main className={`tw:min-h-0 tw:flex-1 tw:overflow-y-auto ${os === IOS ? "tw:px-5" : "tw:px-4"}`}>{children}</main>
        {footer ? <div className={`tw:shrink-0 tw:pt-3 ${os === IOS ? "tw:px-5" : "tw:px-4"}`}>{footer}</div> : null}
        <HomeBar os={os} dark={dark} />
        {sheet}
      </div>
    </div>
  );
}

// iOS large title (34px bold) or Material 3 headline (28px)
export function Title({ os, children, sub }) {
  return (
    <div className={os === IOS ? "tw:mb-6 tw:mt-2" : "tw:mb-6 tw:mt-4"}>
      <h1 className={os === IOS ? "tw:text-[34px] tw:font-bold tw:leading-[1.12] tw:tracking-[-0.02em]" : "tw:text-[28px] tw:font-normal tw:leading-[1.25]"}>{children}</h1>
      {sub ? <p className="tw:mt-2 tw:text-[17px] tw:leading-snug tw:text-muted-foreground">{sub}</p> : null}
    </div>
  );
}

export function Primary({ os, children, disabled = false, below, icon }) {
  return (
    <div className="tw:grid tw:gap-1">
      <button type="button" disabled={disabled}
        className={`tw:flex tw:w-full tw:items-center tw:justify-center tw:gap-2 tw:font-semibold ${os === IOS ? "tw:h-[52px] tw:rounded-[14px] tw:text-[17px]" : "tw:h-14 tw:rounded-full tw:text-[16px] tw:font-medium"} tw:bg-primary tw:text-primary-foreground ${disabled ? "tw:opacity-40" : ""}`}>
        {icon ? <Icon name={icon} size="sm" /> : null}{children}
      </button>
      {below ?? null}
    </div>
  );
}

export function Secondary({ os, children }) {
  return <button type="button" className={`tw:h-12 tw:w-full tw:text-[17px] tw:font-semibold ${os === IOS ? "" : "tw:rounded-full tw:text-[16px] tw:font-medium"}`}>{children}</button>;
}

// a tonal button (Android) or a grey filled button (iOS)
export function Tonal({ os, children, icon }) {
  return (
    <button type="button" className={`tw:flex tw:w-full tw:items-center tw:justify-center tw:gap-2 tw:bg-[var(--zella-primary-soft)] tw:font-semibold ${os === IOS ? "tw:h-[52px] tw:rounded-[14px] tw:text-[17px]" : "tw:h-14 tw:rounded-full tw:text-[16px] tw:font-medium"}`}>
      {icon ? <Icon name={icon} size="sm" /> : null}{children}
    </button>
  );
}

// a group of large tappable rows: iOS inset grouped list, or a Material list in a surface card
export function List({ os, children, label }) {
  return (
    <div className="tw:mb-5">
      {label ? <div className={`tw:mb-1.5 tw:px-4 ${os === IOS ? "tw:text-[13px] tw:uppercase tw:text-muted-foreground" : "tw:text-[14px] tw:font-medium tw:text-[var(--zella-text-2)]"}`}>{label}</div> : null}
      <div className={`tw:overflow-hidden tw:divide-y tw:divide-border ${os === IOS ? "tw:rounded-[12px] tw:bg-[var(--zella-alt)]" : "tw:rounded-[16px] tw:bg-card"}`}>{children}</div>
    </div>
  );
}

// one row: icon, text and the trailing part (a check, a chevron, a switch or a value)
export function Row({ os, icon, title, sub, trail, selected = false, disabled = false, tint }) {
  // a row whose trailing part is its own control (a switch) is not itself a button: no control inside a control;
  // the switch takes the row's title as its name
  const own = isValidElement(trail);
  const Tag = own ? "div" : "button";
  const tagProps = own ? {} : { type: "button", "aria-pressed": trail === "check" ? selected : undefined, disabled };
  const end = own && trail.type === Toggle ? cloneElement(trail, { label: title }) : trail;
  return (
    <Tag {...tagProps}
      className={`tw:flex tw:w-full tw:min-h-[56px] tw:items-center tw:gap-3 tw:px-4 tw:py-2.5 tw:text-left tw:outline-none tw:focus-visible:shadow-[var(--zella-focus)] ${disabled ? "tw:opacity-45" : ""} ${selected && os === ANDROID ? "tw:bg-[var(--zella-primary-soft)]" : ""}`}>
      {icon ? <span className="tw:grid tw:size-9 tw:shrink-0 tw:place-items-center tw:rounded-[10px]" style={{ background: tint ?? "var(--zella-primary-soft)" }}><Icon name={icon} size="sm" /></span> : null}
      <span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:text-[17px]">{title}</span>{sub ? <span className="tw:block tw:text-[14px] tw:leading-snug tw:text-muted-foreground">{sub}</span> : null}</span>
      {trail === "check" ? (selected ? <Icon name={os === IOS ? "check" : "radio_button_checked"} className="tw:text-[var(--zella-live)]" /> : os === ANDROID ? <Icon name="radio_button_unchecked" className="tw:text-muted-foreground" /> : null)
        : trail === "chevron" ? <Icon name="chevron_right" className="tw:text-muted-foreground" /> : end ?? null}
    </Tag>
  );
}

// a real switch: a button with role switch (Space and Enter toggle it)
export function Toggle({ os, on: on0, label = "Switch" }) {
  const [on, setOn] = useState(Boolean(on0));
  const sw = { type: "button", role: "switch", "aria-checked": on, "aria-label": label, onClick: (e) => { e.stopPropagation(); setOn((v) => !v); } };
  return os === IOS ? (
    <button {...sw} className={`tw:outline-none tw:focus-visible:shadow-[var(--zella-focus)] tw:relative tw:inline-flex tw:h-[31px] tw:w-[51px] tw:shrink-0 tw:rounded-full tw:transition ${on ? "tw:bg-[var(--zella-success)]" : "tw:bg-[var(--zella-border)]"}`}>
      <span className={`tw:absolute tw:top-[2px] tw:size-[27px] tw:rounded-full tw:bg-[var(--zella-card)] tw:shadow-[var(--zella-shadow-pop)] ${on ? "tw:left-[22px]" : "tw:left-[2px]"}`} />
    </button>
  ) : (
    <button {...sw} className={`tw:outline-none tw:focus-visible:shadow-[var(--zella-focus)] tw:relative tw:inline-flex tw:h-8 tw:w-[52px] tw:shrink-0 tw:items-center tw:rounded-full tw:border-2 ${on ? "tw:border-primary tw:bg-primary" : "tw:border-[var(--zella-border-strong)] tw:bg-[var(--zella-subtle)]"}`}>
      <span className={`tw:absolute tw:grid tw:place-items-center tw:rounded-full ${on ? "tw:right-[4px] tw:size-6 tw:bg-[var(--zella-on-primary)] tw:text-primary" : "tw:left-[6px] tw:size-4 tw:bg-[var(--zella-border-strong)]"}`}>{on ? <Icon name="check" size="sm" /> : null}</span>
    </button>
  );
}

// a segmented control (iOS) or Material 3 segmented buttons
export function Segmented({ os, items, value: v0, label = "Choose one" }) {
  const [value, setValue] = useState(v0);
  // a radio group: one tab stop on the chosen item, arrow keys move and choose
  const radio = (it, i) => ({
    type: "button", role: "radio", "aria-checked": it === value, tabIndex: it === value ? 0 : -1,
    onClick: () => setValue(it),
    onKeyDown: (e) => {
      const d = e.key === "ArrowRight" || e.key === "ArrowDown" ? 1 : e.key === "ArrowLeft" || e.key === "ArrowUp" ? -1 : 0;
      if (!d) return;
      e.preventDefault();
      const n = (i + d + items.length) % items.length;
      setValue(items[n]);
      e.currentTarget.parentElement?.children[n]?.focus();
    },
  });
  const focus = "tw:outline-none tw:focus-visible:shadow-[var(--zella-focus)]";
  return os === IOS ? (
    <div role="radiogroup" aria-label={label} className="tw:grid tw:rounded-[9px] tw:bg-[var(--zella-subtle)] tw:p-[2px]" style={{ gridTemplateColumns: `repeat(${items.length}, 1fr)` }}>
      {items.map((it, i) => <button key={it} {...radio(it, i)} className={`${focus} tw:grid tw:h-9 tw:place-items-center tw:rounded-[7px] tw:text-[15px] ${it === value ? "tw:bg-card tw:font-semibold tw:shadow-[var(--zella-shadow-sm)]" : ""}`}>{it}</button>)}
    </div>
  ) : (
    <div role="radiogroup" aria-label={label} className="tw:grid tw:overflow-hidden tw:rounded-full tw:border tw:border-[var(--zella-border-strong)]" style={{ gridTemplateColumns: `repeat(${items.length}, 1fr)` }}>
      {items.map((it, i) => <button key={it} {...radio(it, i)} className={`${focus} tw:flex tw:h-12 tw:items-center tw:justify-center tw:gap-1 tw:text-[14px] tw:font-medium ${i ? "tw:border-l tw:border-[var(--zella-border-strong)]" : ""} ${it === value ? "tw:bg-[var(--zella-primary-soft)]" : ""}`}>{it === value ? <Icon name="check" size="sm" /> : null}{it}</button>)}
    </div>
  );
}

// a bottom sheet over the screen: iOS (a grabber, 14px corners) or Material 3 (a drag handle, 28px corners)
export function Sheet({ os, title, children, footer }) {
  return (
    <div className="tw:absolute tw:inset-0 tw:z-20 tw:flex tw:flex-col tw:justify-end tw:bg-[var(--zella-overlay)]">
      <div role="dialog" aria-label={title} className={`tw:flex tw:max-h-[78%] tw:flex-col tw:bg-card ${os === IOS ? "tw:rounded-t-[14px]" : "tw:rounded-t-[28px] tw:bg-[var(--zella-bg)]"}`}>
        <div className="tw:flex tw:justify-center tw:pt-2"><span className={`tw:rounded-full tw:bg-[var(--zella-border-strong)] ${os === IOS ? "tw:h-[5px] tw:w-9" : "tw:h-1 tw:w-8"}`} /></div>
        <div className={`tw:flex tw:items-center tw:justify-between tw:px-5 tw:pb-2 tw:pt-3 ${os === IOS ? "" : "tw:justify-center"}`}>
          <span className={os === IOS ? "tw:text-[17px] tw:font-semibold" : "tw:text-[22px]"}>{title}</span>
          {os === IOS ? <button type="button" aria-label="Close" className="tw:grid tw:size-8 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-subtle)]"><Icon name="close" size="sm" /></button> : null}
        </div>
        <div className="tw:min-h-0 tw:overflow-y-auto tw:px-4 tw:pb-3">{children}</div>
        {footer ? <div className="tw:px-4 tw:pb-2">{footer}</div> : null}
        <HomeBar os={os} />
      </div>
    </div>
  );
}

// the big numeric keypad for a phone number or a code
export function Keypad({ os }) {
  const keys = [["1", ""], ["2", "ABC"], ["3", "DEF"], ["4", "GHI"], ["5", "JKL"], ["6", "MNO"], ["7", "PQRS"], ["8", "TUV"], ["9", "WXYZ"], ["", ""], ["0", ""], ["back", ""]];
  return (
    <div className={`tw:-mx-5 tw:grid tw:grid-cols-3 tw:gap-[6px] tw:px-[6px] tw:pb-1 tw:pt-[6px] ${os === IOS ? "tw:bg-[var(--zella-subtle)]" : "tw:-mx-4 tw:gap-2 tw:bg-[var(--zella-bg)] tw:px-3"}`}>
      {keys.map(([k, l], i) => k === "" ? <span key={i} /> : (
        <button key={i} type="button" aria-label={k === "back" ? "Delete" : k}
          className={`tw:grid tw:h-[50px] tw:place-items-center tw:text-[25px] ${k === "back" ? "" : os === IOS ? "tw:rounded-[6px] tw:bg-card tw:shadow-[0_1px_0_var(--zella-border-strong)]" : "tw:rounded-full tw:bg-[var(--zella-subtle)]"}`}>
          {k === "back" ? <Icon name="backspace" /> : <span className="tw:flex tw:flex-col tw:items-center tw:leading-none">{k}{l ? <span className="tw:mt-0.5 tw:text-[10px] tw:font-semibold tw:tracking-[0.2em]">{l}</span> : null}</span>}
        </button>
      ))}
    </div>
  );
}

// Sign in with Apple and Google marks: simple shapes for the mock-up, not the brands' official files
export function AppleMark() {
  return <svg aria-hidden="true" viewBox="0 0 24 24" className="tw:size-5" fill="currentColor"><path d="M16.4 12.6c0-2.4 2-3.5 2-3.6-1.1-1.6-2.8-1.8-3.4-1.8-1.4-.1-2.8.9-3.5.9-.7 0-1.8-.8-3-.8-1.5 0-3 .9-3.8 2.3-1.6 2.8-.4 7 1.2 9.3.8 1.1 1.7 2.4 2.9 2.3 1.2 0 1.6-.7 3-.7s1.8.7 3 .7c1.3 0 2.1-1.1 2.8-2.3.9-1.3 1.3-2.6 1.3-2.6s-2.5-1-2.5-3.7zM14.2 5.6c.6-.8 1.1-1.9 1-3-.9 0-2.1.6-2.7 1.4-.6.7-1.1 1.8-1 2.9 1 .1 2.1-.5 2.7-1.3z" /></svg>;
}
export function GoogleMark() {
  return <svg aria-hidden="true" viewBox="0 0 24 24" className="tw:size-5" fill="currentColor"><path d="M21.6 12.2c0-.7-.1-1.3-.2-1.9H12v3.6h5.4a4.6 4.6 0 0 1-2 3v2.5h3.2c1.9-1.7 3-4.3 3-7.2zM12 22c2.7 0 5-.9 6.6-2.4l-3.2-2.5c-.9.6-2 1-3.4 1-2.6 0-4.8-1.8-5.6-4.1H3.1v2.6A10 10 0 0 0 12 22zM6.4 14c-.2-.6-.3-1.3-.3-2s.1-1.4.3-2V7.4H3.1a10 10 0 0 0 0 9.2L6.4 14zM12 5.9c1.5 0 2.8.5 3.8 1.5l2.9-2.9A10 10 0 0 0 3.1 7.4L6.4 10C7.2 7.7 9.4 5.9 12 5.9z" /></svg>;
}
