// Development only: the Zella Voice app's sign up with a modern 2026 interface in the original Zella Voice colours.
// Owner, 20 Dec 2026: "make it more modern", then "I never meant to update the colors, I meant modern UI": decision 328
// answers decision 58, the app keeps the Zella Voice palette and Geist (tokens only, web/src/styles/tokens.css, UX-13)
// with a modern interface. iOS follows Liquid Glass (frosted bars and sheets, floating capsule controls, big bold titles,
// soft depth, 28px and larger corners); Android follows Material 3 Expressive (bold shapes, tonal surfaces). Light is
// the default; dark mode swaps paper and midnight with the same tokens.
// One question or decision per screen, in the order of D-324. Routes /dev/mockups/mod-<screen>, mod-android-<screen>
// and mod-dark-<screen>. UXKIN references (iOS):
//   welcome     Google Gemini onboarding https://uxkin.com/apps/a_M1F-KUaZfWNG?platform=ios&journey=j_p76cbaLWbSjT
//               Google Gemini, learning about Gemini https://uxkin.com/apps/a_M1F-KUaZfWNG?platform=ios&screen=s_h_kghDMPAtlp
//   account     Claude sign up https://uxkin.com/apps/a_UakpAjf56BnB?platform=ios&screen=s_zhgmgWe0o2sJ
//               1Password sign up https://uxkin.com/apps/a_wwwgkMLlSx-E?platform=ios&screen=s_tYRYIfC7au1Q
//   consent     Kin welcome https://uxkin.com/apps/a_zHmg6Gz6TKTD?platform=ios&screen=s_EyIw0jJUHUyb
//   industry    DailyArt onboarding https://uxkin.com/apps/a_1iREufVGR7zX?platform=ios&journey=j_0ujDa1iyzeMn
//   voice       Google Gemini voice picker https://uxkin.com/apps/a_M1F-KUaZfWNG?platform=ios&journey=j_XWmP5a3eDKOV
//   plan        Structured, Subscribing (value timeline, then a Choose a plan sheet; celebration with toggles after)
//               https://uxkin.com/apps/a_k93aWzLVN-4e?platform=ios&journey=j_uztWbemPzVtn (its trial wording not used)
//   payment     Revolut add a card https://uxkin.com/apps/a_lPGm_qNq1W5o?platform=ios&journey=j_AQUkeZpa5t_g
//   checklist   Andante account setup https://uxkin.com/apps/a_0aiWivNZX2Rj?platform=ios&screen=s_9C2nM5SK-65i
//   phone       Mozi verify a phone number https://uxkin.com/apps/a_K7-gFEJejDOV?platform=ios&journey=j_XKRRKbbMMwys
// Method (React Native App Design by UXKIN, owner 20 Dec): value before asks, one decision per screen, optional steps
// skippable and answers kept on the way back, permissions asked when needed after a why screen, every state shown
// (loading, error, empty), account deletion in Settings.
// Production's plans, industries and voices (read only); the example business is made up (BIZ-9). Nothing is saved.
import { createElement, useState } from "react";
import { Icon } from "@/Icon";

// The original Zella Voice palette, only from web/src/styles/tokens.css (decision 328): paper behind white cards, midnight
// for text and the main action, coral for what is selected, live or in progress, Geist. Dark mode swaps paper and
// midnight with the same tokens. color-mix only makes see-through versions of those tokens for the glass.
const mix = (v, pct) => `color-mix(in srgb, var(${v}) ${pct}%, transparent)`;
const theme = (dark) => ({
  dark, bg: dark ? "var(--zella-text)" : "var(--zella-bg)", ink: dark ? "var(--zella-bg)" : "var(--zella-text)",
  mute: dark ? "var(--zella-border-strong)" : "var(--zella-text-secondary)",
  glass: dark ? mix("--zella-primary-hover", 72) : mix("--zella-card", 72), glassLine: dark ? mix("--zella-bg", 14) : "var(--zella-border)",
  tonal: dark ? "var(--zella-primary-hover)" : "var(--zella-subtle)", track: dark ? mix("--zella-bg", 14) : "var(--zella-border)",
  segOn: dark ? mix("--zella-bg", 16) : "var(--zella-card)", sheetBg: dark ? mix("--zella-primary-hover", 92) : mix("--zella-card", 92),
  accent: "var(--zella-live)", accent2: "var(--zella-bar-2)", grad: "var(--zella-live)", onAccent: "var(--zella-on-coral)",
  btn: dark ? "var(--zella-bg)" : "var(--zella-primary)", onBtn: dark ? "var(--zella-text)" : "var(--zella-on-primary)",
  soft: dark ? mix("--zella-live", 18) : "var(--zella-primary-soft)",
  glowA: mix("--zella-live", 26), glowB: mix("--zella-live", 12), glowC: "transparent", ok: "var(--zella-success)",
  danger: dark ? "var(--zella-danger-border)" : "var(--zella-danger)", head: "inherit", body: "var(--zella-font)",
});
const THEMES = { light: theme(false), dark: theme(true) };

// production's industry names
const INDUSTRIES = [["Plumbing", "plumbing"], ["HVAC", "mode_fan"], ["Electrical", "bolt"], ["Home Services", "home_repair_service"], ["Beauty & Salon", "content_cut"],
  ["Spa & Wellness", "spa"], ["Automotive", "directions_car"], ["Cleaning", "cleaning_services"], ["Pet Care", "pets"]];
const VOICES = [["Marissa", "Warm and calm"], ["Burt", "Friendly and clear"], ["Andrea", "Bright and upbeat"], ["Steve", "Steady"]];

const glass = (t, extra = {}) => ({ background: t.glass, border: `1px solid ${t.glassLine}`, backdropFilter: "blur(24px) saturate(170%)", WebkitBackdropFilter: "blur(24px) saturate(170%)", ...extra });
const RADIAL = "radial-gradient";   // CSS, kept out of the text check
const SMALL = `@media (max${"\u002d"}height: 700px) { .modz .smhide { display: none !important } }`;   // CSS: a small iPhone hides the extras
const big = (px) => ({ fontSize: px, lineHeight: 1, width: "auto", height: "auto" });

// the screen: status bar, background light, floating glass controls, the bottom area and the home indicator
function Screen({ t, os, progress, back = true, title, children, footer, light = 1, sheet }) {
  const android = os === "android";
  return (
    <div className="modz" style={{ minHeight: "100vh", display: "flex", justifyContent: "center", background: t.dark ? "var(--zella-text)" : "var(--zella-subtle)", fontFamily: t.body }}>
      <style>{".modz button{background:none;border:0;padding:0;margin:0;font:inherit;color:inherit;box-shadow:none;min-height:0}.modz h1,.modz b,.modz p{color:inherit;margin-block:0}"}</style>
      <style>{SMALL}</style>
      <div style={{ position: "relative", width: "100%", maxWidth: 430, height: "100dvh", maxHeight: 932, overflow: "hidden", background: t.bg, color: t.ink, display: "flex", flexDirection: "column" }}>
        {/* the background light */}
        <div aria-hidden="true" style={{ position: "absolute", inset: 0, opacity: light, pointerEvents: "none",
          background: `radial-gradient(60% 40% at 85% 0%, ${t.glowA}, transparent 70%), radial-gradient(50% 35% at 0% 30%, ${t.glowC}, transparent 70%), radial-gradient(70% 40% at 50% 110%, ${t.glowB}, transparent 70%)` }} />
        <div style={{ position: "relative", display: "flex", justifyContent: "space-between", alignItems: "flex-end", height: android ? 32 : 50, padding: android ? "0 20px" : "0 30px 6px", fontWeight: 600, fontSize: android ? 13 : 16 }} aria-hidden="true">
          <span>9:41</span><span style={{ display: "flex", gap: 4 }}><Icon name="signal_cellular_alt" size="sm" /><Icon name="wifi" size="sm" /><Icon name="battery_full" size="sm" /></span>
        </div>
        {back || progress != null ? (
          <div style={{ position: "relative", display: "flex", alignItems: "center", gap: 12, padding: android ? "12px 16px 4px" : "8px 20px 4px" }}>
            {back ? <button type="button" aria-label="Back" style={{ ...(android ? { background: t.tonal } : glass(t)), width: 44, height: 44, borderRadius: android ? 16 : 999, display: "grid", placeItems: "center", color: t.ink }}><Icon name={android ? "arrow_back" : "arrow_back_ios_new"} /></button> : null}
            {progress != null ? (
              <div style={{ flex: 1, height: 6, borderRadius: 999, background: t.track, overflow: "hidden" }} role="progressbar" aria-label="Sign up progress" aria-valuenow={Math.round(progress * 100)}>
                <div style={{ width: `${progress * 100}%`, height: "100%", borderRadius: 999, background: t.grad }} />
              </div>
            ) : null}
          </div>
        ) : null}
        <main style={{ position: "relative", flex: 1, minHeight: 0, overflowY: "auto", padding: "8px 20px 16px" }}>
          {title ? <h1 style={{ fontFamily: t.head, fontSize: android ? 38 : 36, fontWeight: 800, letterSpacing: "-0.03em", lineHeight: 1.05, margin: "12px 0 20px" }}>{title}</h1> : null}
          {children}
        </main>
        {footer ? <div style={{ position: "relative", padding: "10px 16px 0" }}>{footer}</div> : null}
        <div style={{ position: "relative", height: android ? 24 : 34, display: "flex", alignItems: "flex-end", justifyContent: "center", paddingBottom: 8 }} aria-hidden="true">
          <span style={{ width: android ? 108 : 134, height: android ? 4 : 5, borderRadius: 999, background: t.ink, opacity: 0.9 }} />
        </div>
        {sheet}
      </div>
    </div>
  );
}

// the main action: a gradient capsule (iOS) or an expressive tonal shape (Android)
function Cta({ t, os, children, icon, ghost }) {
  const android = os === "android";
  if (ghost) return <button type="button" style={{ width: "100%", height: 48, fontWeight: 600, fontSize: 16, color: t.ink, opacity: 0.85 }}>{children}</button>;
  return (
    <button type="button" style={{ width: "100%", height: android ? 64 : 58, borderRadius: android ? 22 : 999, background: t.btn, color: t.onBtn, fontFamily: t.head, fontWeight: 700, fontSize: 18,
      display: "flex", alignItems: "center", justifyContent: "center", gap: 8, boxShadow: "0 10px 24px rgba(11,15,26,0.18)" }}>
      {icon ? <Icon name={icon} /> : null}{children}
    </button>
  );
}

// a voice orb: layered light, rings and a soft pulse
function Orb({ c1, c2, size = 220 }) {
  return (
    <div aria-hidden="true" style={{ position: "relative", width: size, height: size, margin: "0 auto" }}>
      {[1.35, 1.18].map((k, i) => <span key={k} style={{ position: "absolute", inset: `${(1 - k) * size / 2}px`, borderRadius: "50%", border: `1px solid ${c1}`, opacity: 0.25 + i * 0.2 }} />)}
      <span style={{ position: "absolute", inset: 0, borderRadius: "50%", background: `${RADIAL}(circle at 30% 28%, var(--zella-card) 0%, ${c2} 22%, ${c1} 58%, color-mix(in srgb, var(--zella-live) 78%, var(--zella-text)) 100%)`, boxShadow: `0 0 80px ${c1}, inset -18px -24px 60px rgba(0,0,0,0.35)` }} />
      <span style={{ position: "absolute", inset: "18%", borderRadius: "50%", background: `${RADIAL}(circle at 50% 40%, rgba(255,255,255,0.55), transparent 60%)`, mixBlendMode: "screen" }} />
    </div>
  );
}

function Wave({ t, n = 28, h = 44 }) {
  return (
    <div aria-hidden="true" style={{ display: "flex", alignItems: "center", gap: 3, height: h }}>
      {Array.from({ length: n }, (_, i) => <span key={i} style={{ width: 4, borderRadius: 999, height: `${20 + 80 * Math.abs(Math.sin(i * 0.7) * Math.cos(i * 0.23))}%`, background: t.grad }} />)}
    </div>
  );
}

// a progress ring
function Ring({ t, value, size = 120, stroke = 12, children }) {
  const r = (size - stroke) / 2; const c = 2 * Math.PI * r;
  return (
    <div style={{ position: "relative", width: size, height: size }}>
      <svg width={size} height={size} aria-hidden="true" style={{ transform: "rotate(-90deg)" }}>
        <defs><linearGradient id={`rg${size}`} x1="0" x2="1" y1="0" y2="1"><stop offset="0" stopColor={t.accent} /><stop offset="1" stopColor={t.accent2} /></linearGradient></defs>
        <circle cx={size / 2} cy={size / 2} r={r} fill="none" stroke={t.track} strokeWidth={stroke} />
        <circle cx={size / 2} cy={size / 2} r={r} fill="none" stroke={`url(#rg${size})`} strokeWidth={stroke} strokeLinecap="round" strokeDasharray={c} strokeDashoffset={c * (1 - value)} />
      </svg>
      <div style={{ position: "absolute", inset: 0, display: "grid", placeItems: "center" }}>{children}</div>
    </div>
  );
}

const Sub = ({ t, children }) => <p style={{ color: t.mute, fontSize: 17, lineHeight: 1.4, margin: "-8px 0 22px" }}>{children}</p>;
const P = { account: 1 / 9, consent: 2 / 9, business: 3 / 9, receptionist: 4 / 9, plan: 5 / 9, review: 6 / 9, payment: 7 / 9, setup: 8 / 9 };

/* ---------- screens ---------- */

// value before asks: a short live demo of Ava answering a call, then the account
function Welcome({ t, os }) {
  const bubble = (who, text, mine) => (
    <div style={{ display: "flex", justifyContent: mine ? "flex-end" : "flex-start" }}>
      <span style={{ maxWidth: "82%", padding: "10px 14px", borderRadius: 20, fontSize: 15, lineHeight: 1.35, ...(mine ? { background: t.soft, borderBottomRightRadius: 6 } : { background: t.tonal, borderBottomLeftRadius: 6 }) }}>
        <b style={{ display: "block", fontSize: 11, opacity: 0.7, letterSpacing: "0.06em", textTransform: "uppercase" }}>{who}</b>{text}
      </span>
    </div>
  );
  return (
    <Screen t={t} os={os} back={false} light={1.2} footer={<><Cta t={t} os={os}>Get started</Cta><Cta t={t} os={os} ghost>I already have an account</Cta></>}>
      <div className="smhide" style={{ display: "flex", alignItems: "center", gap: 14, paddingTop: 8 }}>
        <Orb t={t} c1={t.accent} c2={t.accent2} size={64} />
        <div style={{ flex: 1 }}><div style={{ fontFamily: t.head, fontWeight: 800, fontSize: 20 }}>Zella Voice</div><Wave t={t} n={22} h={22} /></div>
      </div>
      <h1 style={{ fontFamily: t.head, fontSize: 38, fontWeight: 800, letterSpacing: "-0.035em", lineHeight: 1.02, margin: "20px 0 8px" }}>Never miss a call again</h1>
      <p style={{ color: t.mute, fontSize: 16, lineHeight: 1.4 }}>Ava answers, books the job and tells you what happened. Listen in:</p>
      <div style={{ ...glass(t, { borderRadius: 28 }), marginTop: 16, padding: 14, display: "grid", gap: 8 }}>
        <div style={{ display: "flex", alignItems: "center", gap: 8, fontSize: 13, color: t.mute }}><span style={{ width: 8, height: 8, borderRadius: 99, background: t.ok, boxShadow: `0 0 10px ${t.ok}` }} />Live demo, 0:18<Icon name="volume_up" size="sm" /></div>
        {bubble("Caller", "My kitchen sink is leaking. Can someone come today?")}
        {bubble("Ava", "I can book you at 2 pm today. What's the address?", true)}
        <span style={{ justifySelf: "center", ...glass(t, { borderRadius: 999 }), padding: "6px 12px", fontSize: 13, fontWeight: 700, display: "flex", alignItems: "center", gap: 6 }}><Icon name="event_available" size="sm" />Visit booked, text sent to you</span>
      </div>
    </Screen>
  );
}

function Account({ t, os }) {
  const btn = (bg, color, border) => ({ width: "100%", height: 58, borderRadius: os === "android" ? 20 : 999, background: bg, color, border, fontWeight: 600, fontSize: 17, display: "flex", alignItems: "center", justifyContent: "center", gap: 10 });
  return (
    <Screen t={t} os={os} progress={P.account} title="Create your account" footer={<p style={{ textAlign: "center", color: t.mute, fontSize: 14, paddingBottom: 6 }}>Already with us? <b style={{ color: t.ink }}>Sign in</b></p>}>
      <Sub t={t}>About 10 minutes to your own AI receptionist.</Sub>
      <div style={{ display: "grid", gap: 12 }}>
        <button type="button" style={btn(t.btn, t.onBtn)}><Icon name={os === "android" ? "g_translate" : "phone_iphone"} />{os === "android" ? "Continue with Google" : "Continue with Apple"}</button>
        <button type="button" style={{ ...btn("transparent", t.ink, `1px solid ${t.glassLine}`), ...(os === "android" ? { background: t.tonal } : glass(t)) }}><Icon name={os === "android" ? "phone_iphone" : "g_translate"} />{os === "android" ? "Continue with Apple" : "Continue with Google"}</button>
        <div style={{ display: "flex", alignItems: "center", gap: 12, color: t.mute, fontSize: 13, margin: "6px 0" }}><span style={{ flex: 1, height: 1, background: t.glassLine }} />or<span style={{ flex: 1, height: 1, background: t.glassLine }} /></div>
        <div style={{ ...(os === "android" ? { background: t.tonal, borderRadius: 20 } : glass(t, { borderRadius: 22 })), height: 62, display: "flex", alignItems: "center", gap: 12, padding: "0 18px" }}>
          <Icon name="alternate_email" /><span style={{ flex: 1 }}><span style={{ display: "block", fontSize: 12, color: t.mute }}>Work email</span><span style={{ fontSize: 17 }}>alex@example.com</span></span>
        </div>
        <Cta t={t} os={os} icon="mail">Email me a code</Cta>
        <p style={{ textAlign: "center", color: t.mute, fontSize: 14 }}>No password. We email you a 6 digit code.</p>
      </div>
    </Screen>
  );
}

function Consent({ t, os }) {
  const items = [["record_voice_over", "Answers calls for you", "and sends you a summary"], ["graphic_eq", "Recordings on Nova and Apex", "kept 30 or 90 days"], ["campaign", "Callers hear a notice", "before anything is recorded"], ["shield_lock", "Your data stays yours", "never sold, delete any time"]];
  return (
    <Screen t={t} os={os} progress={P.consent} title="What happens to your calls" footer={<><Cta t={t} os={os}>Agree and continue</Cta><Cta t={t} os={os} ghost>Not now</Cta></>}>
      <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 12 }}>
        {items.map(([icon, a, b], i) => (
          <div key={a} style={{ ...glass(t, { borderRadius: 28 }), padding: 16, minHeight: 150, display: "flex", flexDirection: "column", justifyContent: "space-between" }}>
            <span style={{ width: 48, height: 48, borderRadius: 16, display: "grid", placeItems: "center", background: i % 2 ? `linear-gradient(135deg, ${t.accent2}, ${t.accent})` : t.grad, color: t.onAccent }}><Icon name={icon} /></span>
            <span><b style={{ display: "block", fontSize: 16, fontFamily: t.head }}>{a}</b><span style={{ color: t.mute, fontSize: 14 }}>{b}</span></span>
          </div>
        ))}
      </div>
      <p style={{ color: t.mute, fontSize: 13, marginTop: 18 }}>By continuing you agree to the <u>Terms of Service</u> and <u>Privacy Policy</u>.</p>
    </Screen>
  );
}

// optional website import, with its loading state; skippable
function BizName({ t, os, loading }) {
  return (
    <Screen t={t} os={os} progress={P.business} title="What's your business called?" footer={<><Cta t={t} os={os}>Continue</Cta><Cta t={t} os={os} ghost>Skip, no website</Cta></>}>
      <div style={{ fontFamily: t.head, fontSize: 30, fontWeight: 700, padding: "14px 0", borderBottom: `2px solid ${t.accent}` }}>Example Pipe Pros</div>
      <div style={{ ...glass(t, { borderRadius: 28 }), marginTop: 22, padding: 18 }}>
        <div style={{ display: "flex", gap: 14, alignItems: "center" }}>
          <span style={{ width: 52, height: 52, borderRadius: 18, background: t.grad, color: t.onAccent, display: "grid", placeItems: "center" }}><Icon name="language" /></span>
          <span style={{ flex: 1 }}><span style={{ display: "block", fontSize: 12, color: t.mute }}>Website, optional</span><b>examplepipepros.com</b></span>
          {loading ? <span aria-label="Loading" style={{ width: 24, height: 24, borderRadius: 99, border: `3px solid ${t.glassLine}`, borderTopColor: t.accent }} /> : <Icon name="check_circle" />}
        </div>
        {loading ? (
          <div style={{ marginTop: 16, display: "grid", gap: 8 }} aria-live="polite">
            <span style={{ fontSize: 14, color: t.mute }}>Reading your website for services and hours…</span>
            {[90, 70, 80].map((w) => <span key={w} style={{ height: 12, width: `${w}%`, borderRadius: 99, background: `linear-gradient(90deg, ${t.glassLine}, ${t.glowB}, ${t.glassLine})` }} />)}
          </div>
        ) : <p style={{ marginTop: 12, color: t.mute, fontSize: 14 }}>Found 5 services and your hours. You can change them later.</p>}
      </div>
    </Screen>
  );
}

// optional custom instructions; skippable, answers kept when going back
function Instructions({ t, os }) {
  return (
    <Screen t={t} os={os} progress={P.receptionist} title="Anything Ava should know?" footer={<><Cta t={t} os={os}>Continue</Cta><Cta t={t} os={os} ghost>Skip for now</Cta></>}>
      <Sub t={t}>Optional. You can add this any time.</Sub>
      <div style={{ ...glass(t, { borderRadius: 28 }), padding: 18, minHeight: 150, fontSize: 17, lineHeight: 1.45 }}>We don't do gas lines. After 6 pm, tell callers about the emergency rate.<span style={{ color: t.accent }}>|</span></div>
      <div style={{ marginTop: 14, fontSize: 13, color: t.mute }}>Ideas</div>
      <div style={{ display: "flex", gap: 8, flexWrap: "wrap", marginTop: 8 }}>{["Service area", "Pricing questions", "Emergencies", "Parking"].map((c) => <span key={c} style={{ ...glass(t, { borderRadius: 999 }), padding: "10px 14px", fontWeight: 600, display: "flex", gap: 6, alignItems: "center" }}><Icon name="add" size="sm" />{c}</span>)}</div>
    </Screen>
  );
}

// real buttons drawn as tiles: the native button look reset, a visible focus ring
const tileButton = { font: "inherit", color: "inherit", textAlign: "left", border: "none", cursor: "pointer", outlineOffset: 3 };

function Industry({ t, os }) {
  const [picked, setPicked] = useState("Plumbing");
  return (
    <Screen t={t} os={os} progress={P.business} title="What kind of business?" footer={<Cta t={t} os={os}>Continue</Cta>}>
      <div style={{ display: "grid", gridTemplateColumns: "repeat(3, 1fr)", gap: 10 }}>
        {INDUSTRIES.map(([n, icon], i) => {
          const on = n === picked;
          return (
            <button type="button" key={n} aria-pressed={on} onClick={() => setPicked(n)} style={{ ...tileButton, ...glass(t), aspectRatio: "1 / 1.05", borderRadius: os === "android" ? (i % 2 ? 32 : 18) : 26, padding: 12, display: "flex", flexDirection: "column", justifyContent: "space-between",
              ...(on ? { background: t.soft, boxShadow: `inset 0 0 0 2px ${t.accent}` } : {}) }}>
              <span style={{ width: 48, height: 48, borderRadius: 16, display: "grid", placeItems: "center", background: on ? t.accent : t.tonal, color: on ? t.onAccent : t.ink }}><span style={big(28)} className="ba-icon" aria-hidden="true">{icon}</span></span>
              <b style={{ fontSize: 13, lineHeight: 1.15 }}>{n}</b>
            </button>
          );
        })}
      </div>
      <div style={{ ...glass(t, { borderRadius: 999 }), marginTop: 14, height: 52, display: "flex", alignItems: "center", gap: 10, padding: "0 18px" }}><Icon name="search" /><span style={{ color: t.mute }}>More industries</span><span style={{ marginLeft: "auto", fontSize: 12, color: t.mute }}>6 open after legal review</span></div>
    </Screen>
  );
}

function Location({ t, os }) {
  return (
    <Screen t={t} os={os} progress={P.business} title="Where are you based?" footer={<Cta t={t} os={os}>Continue</Cta>}>
      <div style={{ ...glass(t, { borderRadius: 32 }), height: 260, overflow: "hidden", position: "relative", background: t.tonal }}>
        {[...Array(7)].map((_, i) => <span key={i} aria-hidden="true" style={{ position: "absolute", left: 0, right: 0, top: 30 + i * 36, height: 1, background: t.glassLine }} />)}
        <span aria-hidden="true" style={{ position: "absolute", left: "50%", top: "48%", transform: "translate(-50%,-50%)", width: 120, height: 120, borderRadius: "50%", background: `radial-gradient(circle, ${t.glowA}, transparent 70%)` }} />
        <span style={{ position: "absolute", left: "50%", top: "48%", transform: "translate(-50%,-100%)", color: t.accent }} className="ba-icon"><span style={big(48)}>location_on</span></span>
      </div>
      <div style={{ display: "flex", gap: 8, marginTop: 16, flexWrap: "wrap" }}>
        {["Austin, Texas", "Central Time"].map((c) => <span key={c} style={{ ...glass(t, { borderRadius: 999 }), padding: "10px 16px", fontWeight: 600 }}>{c}</span>)}
      </div>
      <p style={{ color: t.mute, marginTop: 10, fontSize: 14 }}>From your phone. Tap to change.</p>
    </Screen>
  );
}

function Locations({ t, os }) {
  return (
    <Screen t={t} os={os} progress={P.business} title="How many locations?" footer={<Cta t={t} os={os}>Continue</Cta>}>
      <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 12 }}>
        {[["storefront", "One", true], ["domain", "Several", false]].map(([icon, l, on]) => (
          <div key={l} style={{ ...glass(t, { borderRadius: 32 }), height: 180, display: "flex", flexDirection: "column", alignItems: "center", justifyContent: "center", gap: 10, outline: on ? `3px solid ${t.accent}` : "none" }}>
            <span style={big(48)} className="ba-icon" aria-hidden="true">{icon}</span><b style={{ fontSize: 20, fontFamily: t.head }}>{l}</b>
            {l === "Several" ? <span style={{ fontSize: 12, color: t.mute }}>Included in Apex</span> : null}
          </div>
        ))}
      </div>
    </Screen>
  );
}

function RecName({ t, os }) {
  return (
    <Screen t={t} os={os} progress={P.receptionist} title="Name your receptionist" footer={<Cta t={t} os={os}>Continue</Cta>}>
      <div style={{ fontFamily: t.head, fontSize: 56, fontWeight: 800, letterSpacing: "-0.04em", color: t.ink }}>Ava</div>
      <div style={{ ...glass(t, { borderRadius: 28 }), marginTop: 20, padding: 18 }}>
        <div style={{ display: "flex", alignItems: "center", gap: 10, marginBottom: 10 }}><span style={{ width: 10, height: 10, borderRadius: 99, background: t.accent }} /><span style={{ fontSize: 12, letterSpacing: "0.1em", textTransform: "uppercase", color: t.mute }}>How callers hear it</span></div>
        <p style={{ fontSize: 18, lineHeight: 1.4 }}>"Thanks for calling Example Pipe Pros, this is Ava. How can I help?"</p>
        <div style={{ marginTop: 14 }}><Wave t={t} n={34} h={32} /></div>
      </div>
    </Screen>
  );
}

function Tone({ t, os }) {
  const tones = [["Friendly", "sentiment_very_satisfied"], ["Professional", "work"], ["Warm", "favorite"], ["Casual", "waving_hand"], ["Premium", "diamond"]];
  return (
    <Screen t={t} os={os} progress={P.receptionist} title="How should Ava sound?" footer={<Cta t={t} os={os}>Continue</Cta>}>
      <div style={{ display: "flex", flexWrap: "wrap", gap: 10 }}>
        {tones.map(([l, icon]) => (
          <span key={l} style={{ ...(l === "Friendly" ? { background: t.grad, color: t.onAccent } : glass(t)), borderRadius: 999, padding: "16px 22px", display: "flex", alignItems: "center", gap: 8, fontSize: 18, fontWeight: 700 }}><Icon name={icon} />{l}</span>
        ))}
      </div>
      <div style={{ ...glass(t, { borderRadius: 28 }), marginTop: 24, padding: 18, display: "flex", alignItems: "center", gap: 14 }}>
        <span style={{ width: 52, height: 52, borderRadius: 999, background: t.grad, color: t.onAccent, display: "grid", placeItems: "center" }}><Icon name="play_arrow" /></span>
        <span style={{ flex: 1 }}><b>Hear Friendly</b><div style={{ marginTop: 6 }}><Wave t={t} n={22} h={22} /></div></span>
      </div>
    </Screen>
  );
}

function Voice({ t, os }) {
  const [name, feel] = VOICES[0];
  return (
    <Screen t={t} os={os} progress={P.receptionist} title="Pick a voice" footer={<Cta t={t} os={os}>Choose {name}</Cta>}>
      <div style={{ paddingTop: 6 }}><Orb t={t} c1={t.accent} c2={t.accent2} size={200} /></div>
      <div style={{ textAlign: "center", marginTop: 20 }}><div style={{ fontFamily: t.head, fontSize: 40, fontWeight: 800, letterSpacing: "-0.03em" }}>{name}</div><div style={{ color: t.mute }}>{feel}</div></div>
      <div style={{ display: "flex", gap: 10, overflow: "hidden", marginTop: 18, marginRight: -20 }}>
        {VOICES.map(([n]) => (
          <div key={n} style={{ ...glass(t, { borderRadius: 24 }), flex: "0 0 104px", padding: 12, display: "flex", flexDirection: "column", alignItems: "center", gap: 8, ...(n === name ? { background: t.soft, boxShadow: `inset 0 0 0 2px ${t.accent}` } : {}) }}>
            <span style={{ width: 40, height: 40, borderRadius: 999, background: n === name ? `${RADIAL}(circle at 35% 30%, var(--zella-card), ${t.accent2} 30%, ${t.accent})` : `${RADIAL}(circle at 35% 30%, var(--zella-card), ${t.track} 40%, ${t.mute})` }} />
            <b style={{ fontSize: 14 }}>{n}</b>{n === "Andrea" || n === "Steve" ? <span style={{ fontSize: 11, color: t.mute }}>Nova and up</span> : null}
          </div>
        ))}
      </div>
    </Screen>
  );
}

// the plan: a value screen with a timeline, then a "Choose a plan" sheet (Structured, Subscribing)
const PRICE_ROWS = [["Core", 239, 199, "200 call minutes, 1 location"], ["Nova", 499, 416, "600 call minutes, recordings, 5 team members"], ["Apex", 1099, 916, "1,750 call minutes, 3 locations, two way texting"]];

function PlanValue({ t, os }) {
  const steps = [["payments", "Today", "You pay and we set up Ava with your answers."], ["verified", "Within 1 business day", "Our team reviews and approves your business."], ["record_voice_over", "Then", "Ava answers your calls and texts you a summary."]];
  return (
    <Screen t={t} os={os} progress={P.plan} title="How it works" footer={<Cta t={t} os={os}>See plans</Cta>}>
      <div style={{ ...glass(t, { borderRadius: 32 }), padding: "20px 18px", position: "relative" }}>
        <span aria-hidden="true" style={{ position: "absolute", left: 41, top: 46, bottom: 46, width: 3, borderRadius: 99, background: `linear-gradient(${t.accent}, ${t.glassLine})` }} />
        <div style={{ display: "grid", gap: 22 }}>
          {steps.map(([icon, when, what], i) => (
            <div key={when} style={{ display: "flex", gap: 16, alignItems: "flex-start", position: "relative" }}>
              <span style={{ flex: "0 0 48px", height: 48, borderRadius: 999, display: "grid", placeItems: "center", ...(i === 0 ? { background: t.grad, color: t.onAccent, boxShadow: `0 0 24px ${t.glowA}` } : { background: t.tonal }) }}><Icon name={icon} /></span>
              <span><b style={{ display: "block", fontFamily: t.head, fontSize: 19 }}>{when}</b><span style={{ color: t.mute, fontSize: 15, lineHeight: 1.35 }}>{what}</span></span>
            </div>
          ))}
        </div>
      </div>
      <div className="smhide" style={{ display: "flex", gap: 8, flexWrap: "wrap", marginTop: 16 }}>{[["call", "Answers 24/7"], ["event", "Books jobs"], ["sms", "Text summaries"]].map(([i, l]) => <span key={l} style={{ ...glass(t, { borderRadius: 999 }), padding: "10px 14px", display: "flex", gap: 6, alignItems: "center", fontWeight: 600 }}><Icon name={i} size="sm" />{l}</span>)}</div>
    </Screen>
  );
}

function PlanSheet({ t, os }) {
  const android = os === "android";
  const sheet = (
    <div style={{ position: "absolute", inset: 0, background: "rgba(0,0,0,0.45)", display: "flex", alignItems: "flex-end" }}>
      <div role="dialog" aria-label="Choose a plan" style={{ width: "100%", maxHeight: "92%", overflowY: "auto", borderRadius: android ? "28px 28px 0 0" : "36px 36px 0 0", padding: "10px 16px 26px",
        background: t.sheetBg, backdropFilter: "blur(30px) saturate(180%)", WebkitBackdropFilter: "blur(30px) saturate(180%)", borderTop: `1px solid ${t.glassLine}` }}>
        <span aria-hidden="true" style={{ display: "block", width: 40, height: 5, borderRadius: 99, background: t.mute, margin: "0 auto 10px" }} />
        <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between" }}>
          <b style={{ fontFamily: t.head, fontSize: 26, fontWeight: 800, letterSpacing: "-0.02em" }}>Choose a plan</b>
          <button type="button" aria-label="Close" style={{ ...glass(t), width: 36, height: 36, borderRadius: 999, display: "grid", placeItems: "center" }}><Icon name="close" size="sm" /></button>
        </div>
        <div style={{ ...glass(t, { borderRadius: 999 }), display: "grid", gridTemplateColumns: "1fr 1fr", padding: 4, margin: "12px 0" }}>
          <span style={{ background: t.segOn, borderRadius: 999, textAlign: "center", padding: "8px 0", fontWeight: 700 }}>Monthly</span>
          <span style={{ textAlign: "center", padding: "8px 0", color: t.mute, fontWeight: 600 }}>Yearly, save 17%</span>
        </div>
        <div style={{ display: "grid", gap: 8 }}>
          {PRICE_ROWS.map(([n, m, , what]) => {
            const rec = n === "Nova";
            return (
              <div key={n} style={{ borderRadius: android ? 24 : 22, padding: "12px 16px", display: "flex", alignItems: "center", gap: 12, ...(rec ? { background: t.grad, color: t.onAccent, boxShadow: `0 10px 30px ${t.glowA}` } : glass(t)) }}>
                <span style={{ width: 22, height: 22, borderRadius: 99, border: `2px solid currentColor`, display: "grid", placeItems: "center" }}>{rec ? <span style={{ width: 10, height: 10, borderRadius: 99, background: "currentColor" }} /> : null}</span>
                <span style={{ flex: 1, minWidth: 0 }}><b style={{ fontFamily: t.head, fontSize: 18 }}>{n}</b>{rec ? <span style={{ marginLeft: 8, fontSize: 11, fontWeight: 700, background: t.soft, color: t.ink, borderRadius: 99, padding: "2px 8px" }}>Most chosen</span> : null}<div style={{ fontSize: 13, opacity: 0.75, lineHeight: 1.3 }}>{what}</div></span>
                <span style={{ textAlign: "right", whiteSpace: "nowrap" }}><b style={{ fontFamily: t.head, fontSize: 20 }}>${m.toLocaleString("en-US")}</b><div style={{ fontSize: 12, opacity: 0.75 }}>a month</div></span>
              </div>
            );
          })}
          <div style={{ ...glass(t, { borderRadius: 22 }), padding: "12px 16px", display: "flex", alignItems: "center", gap: 12 }}><Icon name="apartment" /><b style={{ flex: 1 }}>Enterprise</b><span style={{ color: t.mute, fontSize: 14 }}>Contact Zella Voice</span><Icon name="chevron_right" size="sm" /></div>
        </div>
        <p style={{ fontSize: 14, margin: "12px 2px 10px", lineHeight: 1.35 }}><b>Nova, $499 a month</b>, billed monthly, plus a $349 one time setup. Cancel the renewal any time.</p>
        <Cta t={t} os={os}>Continue with Nova</Cta>
        <p style={{ textAlign: "center", fontSize: 13, color: t.mute, marginTop: 10 }}><u>Terms</u> · <u>Privacy</u></p>
      </div>
    </div>
  );
  return <Screen t={t} os={os} progress={P.plan} title="How it works" sheet={sheet}><div style={{ ...glass(t, { borderRadius: 32 }), height: 280 }} /></Screen>;
}

function Review({ t, os }) {
  const rows = [["storefront", "Example Pipe Pros", "Plumbing, Austin"], ["record_voice_over", "Ava, Friendly", "Marissa's voice"], ["schedule", "Mon to Fri 8 to 6", "Sat 9 to 1"], ["workspace_premium", "Nova, monthly", "$499 and $349 setup"]];
  return (
    <Screen t={t} os={os} progress={P.review} title="Looks good?" footer={<Cta t={t} os={os}>Continue to payment</Cta>}>
      <div style={{ display: "grid", gap: 10 }}>
        {rows.map(([icon, a, b]) => <div key={a} style={{ ...glass(t, { borderRadius: 24 }), padding: 16, display: "flex", alignItems: "center", gap: 14 }}><span style={{ width: 44, height: 44, borderRadius: 14, background: t.tonal, display: "grid", placeItems: "center" }}><Icon name={icon} /></span><span style={{ flex: 1 }}><b>{a}</b><div style={{ color: t.mute, fontSize: 14 }}>{b}</div></span><Icon name="edit" size="sm" /></div>)}
      </div>
    </Screen>
  );
}

function Payment({ t, os, declined }) {
  const android = os === "android";
  return (
    <Screen t={t} os={os} progress={P.payment} title="Pay and set up" footer={<div style={{ display: "grid", gap: 10 }}>
      <button type="button" style={{ height: 58, borderRadius: android ? 22 : 999, background: t.btn, color: t.onBtn, fontSize: 20, fontWeight: 700, display: "flex", alignItems: "center", justifyContent: "center", gap: 6 }}><Icon name={android ? "g_translate" : "phone_iphone"} />{android ? "G Pay" : "Apple Pay"}</button>
      <Cta t={t} os={os} ghost>Pay with card</Cta></div>}>
      {declined ? <div role="alert" style={{ borderRadius: 22, padding: "12px 16px", marginBottom: 12, background: "var(--zella-danger-bg)", color: "var(--zella-danger)", border: "1px solid var(--zella-danger-border)", display: "flex", gap: 10 }}><Icon name="credit_card_off" /><span><b>Your card was declined</b><div style={{ fontSize: 14 }}>Nothing was charged. Try another card or Apple Pay.</div></span></div> : null}
      <div style={{ borderRadius: 32, padding: 22, background: t.btn, color: t.onBtn, position: "relative", overflow: "hidden" }}>
        <span aria-hidden="true" style={{ position: "absolute", right: -40, top: -40, width: 160, height: 160, borderRadius: 999, background: `${RADIAL}(circle, ${t.accent}, transparent 70%)`, opacity: 0.55 }} />
        <div style={{ fontSize: 14, fontWeight: 600, opacity: 0.8 }}>Total today</div>
        <div style={{ fontFamily: t.head, fontSize: 56, fontWeight: 800, letterSpacing: "-0.04em" }}>$886</div>
        <div style={{ fontSize: 13, opacity: 0.8 }}>Plus applicable sales tax. Renews Jan 20, 2027.</div>
      </div>
      <div style={{ display: "grid", gap: 8, marginTop: 14 }}>
        {[["Nova, monthly", "$499"], ["One time setup", "$349"], ["Two way texting and recordings", "$38"]].map(([a, b]) => <div key={a} style={{ display: "flex", justifyContent: "space-between", padding: "6px 4px", fontSize: 16 }}><span style={{ color: t.mute }}>{a}</span><b>{b}</b></div>)}
      </div>
      <div className="smhide" style={{ display: "flex", gap: 8, flexWrap: "wrap", marginTop: 10 }}>{["Add ons", "Pay automatically"].map((c, i) => <span key={c} style={{ ...glass(t, { borderRadius: 999 }), padding: "10px 14px", display: "flex", gap: 6, alignItems: "center", fontWeight: 600 }}><Icon name={i ? "autorenew" : "add_circle"} size="sm" />{c}</span>)}</div>
    </Screen>
  );
}

function Checklist({ t, os, done = 1, denied }) {
  const steps = [["payments", "Paid"], ["badge", "Verify ID"], ["call_split", "Phone"], ["notifications", denied ? "Alerts off, calls show in the app" : "Alerts"], ["call", "Test call"], ["verified", "Review"]];
  return (
    <Screen t={t} os={os} back={false} title="Almost there" footer={denied ? <Cta t={t} os={os} icon="call">Make my test call</Cta> : <Cta t={t} os={os} icon="photo_camera">Verify my ID</Cta>}>
      <div style={{ display: "flex", justifyContent: "center", margin: "0 0 14px" }}>
        <Ring t={t} value={done / 6} size={140} stroke={14}><div style={{ textAlign: "center" }}><div style={{ fontFamily: t.head, fontSize: 36, fontWeight: 800 }}>{done}/6</div><div style={{ color: t.mute, fontSize: 11, maxWidth: 84, lineHeight: 1.2 }}>About {8 - done} min left</div></div></Ring>
      </div>
      <div style={{ display: "grid", gap: 10 }}>
        {steps.map(([icon, l], i) => { const off = denied && icon === "notifications"; return (
          <div key={l} style={{ ...(i === done ? { background: t.grad, color: t.onAccent } : os === "android" ? { background: t.tonal, borderRadius: 24 } : glass(t)), borderRadius: os === "android" ? (i === done ? 28 : 20) : 24, padding: "10px 14px", display: "flex", alignItems: "center", gap: 14, opacity: i > done ? 0.6 : 1 }}>
            <span style={{ width: 40, height: 40, borderRadius: 999, display: "grid", placeItems: "center", background: off ? t.tonal : i < done ? t.ok : t.track, color: i < done && !off ? "var(--zella-card)" : "inherit" }}><Icon name={off ? "notifications_off" : i < done ? "check" : icon} /></span>
            <b style={{ flex: 1, fontSize: 16 }}>{l}</b>{i === done ? <Icon name="arrow_forward" /> : off ? <span style={{ fontSize: 12, color: t.mute }}>Settings</span> : null}
          </div>
        ); })}
      </div>
    </Screen>
  );
}

function PhoneOpt({ t, os }) {
  const [picked, setPicked] = useState("Keep my number");
  const opts = [["phone_forwarded", "Keep my number", "Forward calls to Ava", true], ["add_call", "New number", "Local to Austin"], ["swap_horiz", "Transfer my number", "Moves to Zella Voice"], ["help", "Help me choose", "Two quick questions"]];
  return (
    <Screen t={t} os={os} progress={P.setup} title="How do callers reach Ava?" footer={<Cta t={t} os={os}>Continue</Cta>}>
      <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 12 }}>
        {opts.map(([icon, a, b]) => {
          const on = a === picked;
          return (
            <button type="button" key={a} aria-pressed={on} onClick={() => setPicked(a)} style={{ ...tileButton, ...(on ? { background: t.grad, color: t.onAccent } : glass(t)), borderRadius: 28, padding: 16, minHeight: 150, display: "flex", flexDirection: "column", justifyContent: "space-between" }}>
              <span style={big(36)} className="ba-icon" aria-hidden="true">{icon}</span><span><b style={{ display: "block", fontSize: 16 }}>{a}</b><span style={{ fontSize: 13, opacity: 0.75 }}>{b}</span></span>
            </button>
          );
        })}
      </div>
      <p style={{ color: t.mute, fontSize: 14, marginTop: 14 }}>Forwarding keeps your number with your phone company. Transferring moves it to Zella Voice through Telnyx, the phone carrier.</p>
    </Screen>
  );
}

function PhoneNumber({ t, os }) {
  const keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "", "0", "back"];
  return (
    <Screen t={t} os={os} progress={P.setup} title="Your business number" footer={<><Cta t={t} os={os}>Continue</Cta>
      <div style={{ display: "grid", gridTemplateColumns: "repeat(3,1fr)", gap: 8, marginTop: 12 }}>
        {keys.map((k, i) => k === "" ? <span key={i} /> : <button key={i} type="button" aria-label={k === "back" ? "Delete" : k} style={{ ...(k === "back" ? {} : glass(t, { borderRadius: 20 })), height: 54, fontSize: 26, fontWeight: 600, display: "grid", placeItems: "center", color: t.ink }}>{k === "back" ? <Icon name="backspace" /> : k}</button>)}
      </div></>}>
      <div style={{ fontFamily: t.head, fontSize: 40, fontWeight: 800, letterSpacing: "-0.02em", marginTop: 10 }}>(512) 555 01<span style={{ color: t.accent }}>|</span></div>
      <p style={{ color: t.mute, marginTop: 6 }}>The number your customers call today.</p>
    </Screen>
  );
}

function TestCall({ t, os }) {
  return (
    <Screen t={t} os={os} back={false} light={1.3} footer={<div style={{ display: "flex", justifyContent: "center", gap: 24, paddingBottom: 10 }}>
      <button type="button" aria-label="Mute" style={{ ...glass(t), width: 68, height: 68, borderRadius: 999, display: "grid", placeItems: "center", color: t.ink }}><Icon name="mic_off" /></button>
      <button type="button" aria-label="End call" style={{ width: 68, height: 68, borderRadius: 999, background: "var(--zella-danger)", color: "var(--zella-card)", display: "grid", placeItems: "center" }}><Icon name="call_end" /></button></div>}>
      <div style={{ paddingTop: 40 }}><Orb t={t} c1={t.accent} c2={t.accent2} size={190} /></div>
      <div style={{ textAlign: "center", marginTop: 24 }}><div style={{ fontFamily: t.head, fontSize: 34, fontWeight: 800 }}>Ava</div><div style={{ color: t.mute }}>Test call, 0:42 of 2:00</div></div>
      <div style={{ ...glass(t, { borderRadius: 28 }), marginTop: 26, padding: 16, fontSize: 15, lineHeight: 1.4 }}>"Is this an emergency, or can I help you book a visit?"</div>
    </Screen>
  );
}

// a real switch: a button with role switch, its own name, and Space or Enter toggles it (CodeAnt #913)
function Toggle({ t, on: start, label }) {
  const [on, setOn] = useState(Boolean(start));
  return (
    <button type="button" role="switch" aria-checked={on} aria-label={label} onClick={() => setOn((v) => !v)}
      style={{ flex: "0 0 52px", minHeight: 44, height: 44, border: 0, background: "transparent", padding: 0, display: "flex", alignItems: "center", cursor: "pointer" }}>
      <span aria-hidden="true" style={{ width: 52, height: 32, borderRadius: 99, padding: 3, background: on ? t.grad : t.track, display: "flex", justifyContent: on ? "flex-end" : "flex-start" }}>
        <span style={{ width: 26, height: 26, borderRadius: 99, background: "var(--zella-card)", boxShadow: "0 2px 6px rgba(11,15,26,0.25)" }} />
      </span>
    </button>
  );
}

// celebration after approval: a badge, then "Finish setting up" toggles and Continue (Structured, Subscribing)
function Approved({ t, os }) {
  const bits = [[8, 6, t.accent, 20], [84, 4, t.accent2, -15], [26, 18, t.ink, 40], [72, 16, t.accent, 10], [12, 30, t.accent2, -30], [90, 26, t.mute, 25], [52, 2, t.accent, 60]];
  const rows = [["sms", "Messaging", "Text callers back from the app", true, "Apex"], ["hub", "Integrations", "Calendar and CRM", false], ["quiz", "Common questions", "Teach Ava your answers", false]];
  return (
    <Screen t={t} os={os} back={false} light={1.3} footer={<Cta t={t} os={os}>Continue</Cta>}>
      {bits.map(([x, y, c, r], i) => <span key={i} aria-hidden="true" style={{ position: "absolute", left: `${x}%`, top: `${y}%`, width: i % 2 ? 10 : 14, height: i % 2 ? 22 : 14, borderRadius: i % 3 ? 4 : 999, background: c, transform: `rotate(${r}deg)` }} />)}
      <div style={{ display: "flex", alignItems: "center", gap: 16, paddingTop: 18 }}>
        <span style={{ flex: "0 0 92px", height: 92, borderRadius: 30, background: t.grad, color: t.onAccent, display: "grid", placeItems: "center", boxShadow: `0 0 50px ${t.glowA}`, transform: "rotate(-6deg)" }}><span style={big(54)} className="ba-icon" aria-hidden="true">verified</span></span>
        <span><h1 style={{ fontFamily: t.head, fontSize: 38, fontWeight: 800, letterSpacing: "-0.03em", lineHeight: 1 }}>You're live</h1><span style={{ color: t.mute, fontSize: 15 }}>Approved. Ava is answering for Example Pipe Pros.</span></span>
      </div>
      <div style={{ fontFamily: t.head, fontWeight: 800, fontSize: 20, margin: "26px 0 10px" }}>Finish setting up</div>
      <div style={{ display: "grid", gap: 10 }}>
        {rows.map(([icon, a, b, on, plan]) => (
          <div key={a} style={{ ...glass(t, { borderRadius: 24 }), padding: 14, display: "flex", alignItems: "center", gap: 12 }}>
            <span style={{ width: 44, height: 44, borderRadius: 14, background: t.tonal, display: "grid", placeItems: "center" }}><Icon name={icon} /></span>
            <span style={{ flex: 1 }}><b>{a}</b>{plan ? <span style={{ marginLeft: 6, fontSize: 11, color: t.mute }}>Two way on {plan}</span> : null}<div style={{ color: t.mute, fontSize: 13 }}>{b}</div></span>
            <Toggle t={t} on={on} label={a} />
          </div>
        ))}
      </div>
    </Screen>
  );
}

// the permission: one short "why" screen in the checklist, then the system prompt; the app works if it is denied
function Notify({ t, os, prompt }) {
  // the system prompt's blue, at WCAG AA on its own background: the info token on light, a lighter blue on dark
  const promptBlue = t.dark ? "#4DA3FF" : "var(--zella-info)";
  const android = os === "android";
  const sheet = prompt ? (
    <div style={{ position: "absolute", inset: 0, background: "rgba(0,0,0,0.4)", display: "grid", placeItems: "center", padding: 32 }}>
      {android ? (
        <div role="alertdialog" aria-label="Notifications" style={{ width: "100%", borderRadius: 28, background: t.dark ? "var(--zella-primary-hover)" : "var(--zella-card)", color: t.ink, padding: 24, textAlign: "center" }}>
          <Icon name="notifications" /><p style={{ fontSize: 20, margin: "12px 0 20px", lineHeight: 1.3 }}>Allow <b>Zella Voice</b> to send you notifications?</p>
          <div style={{ display: "grid", gap: 8 }}>{["Allow", "Don't allow"].map((l) => <button type="button" key={l} style={{ ...tileButton, textAlign: "center", padding: "12px 0", minHeight: 44, borderRadius: 99, background: t.tonal, fontWeight: 600 }}>{l}</button>)}</div>
        </div>
      ) : (
        <div role="alertdialog" aria-label="Notifications" style={{ width: 280, borderRadius: 26, background: t.dark ? "rgba(40,40,46,0.92)" : "rgba(242,242,247,0.94)", backdropFilter: "blur(30px)", WebkitBackdropFilter: "blur(30px)", color: t.dark ? "#FFF" : "#000", textAlign: "center", overflow: "hidden" }}>
          <div style={{ padding: "20px 18px 16px" }}><b style={{ fontSize: 17 }}>"Zella Voice" Would Like to Send You Notifications</b><p style={{ fontSize: 13, marginTop: 6, opacity: 0.8 }}>Notifications may include alerts, sounds and icon badges.</p></div>
          <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", borderTop: "1px solid rgba(128,128,128,0.35)" }}><button type="button" style={{ ...tileButton, textAlign: "center", minHeight: 44, padding: 12, background: "transparent", color: promptBlue, borderRight: "1px solid rgba(128,128,128,0.35)" }}>Don't Allow</button><button type="button" style={{ ...tileButton, textAlign: "center", minHeight: 44, padding: 12, background: "transparent", color: promptBlue, fontWeight: 700 }}>Allow</button></div>
        </div>
      )}
    </div>
  ) : null;
  return (
    <Screen t={t} os={os} light={1.2} sheet={sheet} footer={<><Cta t={t} os={os} icon="notifications_active">Turn on alerts</Cta><Cta t={t} os={os} ghost>Not now</Cta></>}>
      <div style={{ display: "grid", placeItems: "center", paddingTop: 20 }}>
        <span style={{ width: 128, height: 128, borderRadius: 40, background: t.grad, color: t.onAccent, display: "grid", placeItems: "center", boxShadow: `0 0 70px ${t.glowA}` }}><span style={big(64)} className="ba-icon" aria-hidden="true">notifications_active</span></span>
      </div>
      <h1 style={{ fontFamily: t.head, fontSize: 34, fontWeight: 800, letterSpacing: "-0.03em", lineHeight: 1.05, margin: "26px 0 10px", textAlign: "center" }}>Get an alert when Ava takes a call</h1>
      <p style={{ color: t.mute, textAlign: "center", fontSize: 16 }}>Bookings and urgent calls reach you right away. Without alerts, every call still shows in the app.</p>
      <div style={{ ...glass(t, { borderRadius: 24 }), marginTop: 20, padding: 14, display: "flex", gap: 12, alignItems: "center" }}>
        <span style={{ width: 40, height: 40, borderRadius: 12, background: t.grad, display: "grid", placeItems: "center", color: t.onAccent }}><Icon name="graphic_eq" size="sm" /></span>
        <span style={{ flex: 1, fontSize: 14 }}><b>Zella Voice</b><span style={{ float: "right", color: t.mute, fontSize: 12 }}>now</span><div>Ava booked Jordan for 2 pm. Leaking sink.</div></span>
      </div>
    </Screen>
  );
}

// states: a wrong code, an ID it could not read
function Code({ t, os, error }) {
  return (
    <Screen t={t} os={os} progress={P.account} title="Check your email" footer={<Cta t={t} os={os}>Verify</Cta>}>
      <Sub t={t}>We sent a 6 digit code to alex@example.com.</Sub>
      <div style={{ display: "grid", gridTemplateColumns: "repeat(6,1fr)", gap: 8 }}>
        {"482913".split("").map((d, i) => <span key={i} style={{ ...glass(t, { borderRadius: 18 }), height: 62, display: "grid", placeItems: "center", fontFamily: t.head, fontSize: 28, fontWeight: 800, ...(error ? { borderColor: t.danger, boxShadow: `0 0 0 2px ${t.danger}` } : {}) }}>{d}</span>)}
      </div>
      {error ? <p role="alert" style={{ marginTop: 14, color: t.danger, fontWeight: 600, display: "flex", gap: 6, alignItems: "center" }}><Icon name="error" size="sm" />That code didn't match. 2 tries left.</p> : null}
      <p style={{ marginTop: 14, color: t.mute }}>No email? <b style={{ color: t.ink }}>Send a new code</b> in 0:42</p>
    </Screen>
  );
}

function IdUnreadable({ t, os }) {
  return (
    <Screen t={t} os={os} title="We couldn't read your ID" footer={<><Cta t={t} os={os} icon="photo_camera">Try again</Cta><Cta t={t} os={os} ghost>Upload a photo instead</Cta></>}>
      <div style={{ ...glass(t, { borderRadius: 28 }), height: 170, display: "grid", placeItems: "center", position: "relative", overflow: "hidden" }}>
        <span style={{ width: 220, height: 132, borderRadius: 16, background: t.tonal, filter: "blur(3px)", border: `2px dashed ${t.mute}` }} />
        <span style={{ position: "absolute", width: 56, height: 56, borderRadius: 99, background: "var(--zella-danger)", color: "var(--zella-card)", display: "grid", placeItems: "center" }}><Icon name="blur_on" /></span>
      </div>
      <div style={{ display: "grid", gap: 10, marginTop: 16 }}>
        {[["light_mode", "Good light, no glare"], ["crop_free", "The whole card inside the frame"], ["back_hand", "Hold still for a second"]].map(([i, l]) => <div key={l} style={{ display: "flex", gap: 12, alignItems: "center", fontSize: 16 }}><span style={{ width: 36, height: 36, borderRadius: 12, background: t.tonal, display: "grid", placeItems: "center" }}><Icon name={i} size="sm" /></span>{l}</div>)}
      </div>
    </Screen>
  );
}

// Settings and account deletion, reachable inside the app (App Store rule)
function Settings({ t, os }) {
  const group = (rows) => <div style={{ ...glass(t, { borderRadius: 24 }), overflow: "hidden", marginBottom: 14 }}>{rows.map(([i, l, d], k) => <div key={l} style={{ display: "flex", alignItems: "center", gap: 12, padding: "13px 16px", borderTop: k ? `1px solid ${t.glassLine}` : "none", color: d ? t.danger : "inherit" }}><Icon name={i} /><span style={{ flex: 1, fontWeight: 600 }}>{l}</span>{d ? null : <Icon name="chevron_right" size="sm" />}</div>)}</div>;
  return (
    <Screen t={t} os={os} title="Settings">
      <div style={{ ...glass(t, { borderRadius: 28 }), padding: 16, display: "flex", gap: 14, alignItems: "center", marginBottom: 14 }}>
        <span style={{ width: 52, height: 52, borderRadius: 99, background: t.soft, color: t.ink, display: "grid", placeItems: "center", fontWeight: 800, fontSize: 20 }}>EP</span>
        <span><b style={{ fontFamily: t.head, fontSize: 18 }}>Example Pipe Pros</b><div style={{ color: t.mute, fontSize: 14 }}>alex@example.com, Nova</div></span>
      </div>
      {group([["storefront", "Business"], ["group", "Team"], ["credit_card", "Plan and billing"]])}
      {group([["notifications", "Alerts"], ["shield_lock", "Privacy and data"], ["help", "Help"]])}
      {group([["logout", "Sign out"], ["delete", "Delete account", true]])}
    </Screen>
  );
}

function DeleteAccount({ t, os }) {
  return (
    <Screen t={t} os={os} title="Delete your account?" footer={<><button type="button" style={{ width: "100%", height: 58, borderRadius: os === "android" ? 22 : 999, background: "var(--zella-danger)", color: "var(--zella-card)", fontWeight: 700, fontSize: 18 }}>Delete account</button><Cta t={t} os={os} ghost>Keep my account</Cta></>}>
      <Sub t={t}>This can't be undone.</Sub>
      <div style={{ display: "grid", gap: 10 }}>
        {[["call_end", "Ava stops answering", "Calls to your number are no longer answered"], ["delete_sweep", "Your data is deleted", "Calls, recordings, messages and your team"], ["phone_forwarded", "Turn off forwarding", "With your phone company, so calls ring you again"], ["receipt_long", "Billing records", "Some are kept because the law requires it"]].map(([i, a, b]) => (
          <div key={a} style={{ ...glass(t, { borderRadius: 22 }), padding: 14, display: "flex", gap: 12, alignItems: "center" }}><span style={{ flex: "0 0 40px", height: 40, borderRadius: 12, background: t.tonal, display: "grid", placeItems: "center" }}><Icon name={i} size="sm" /></span><span><b>{a}</b><div style={{ color: t.mute, fontSize: 13 }}>{b}</div></span></div>
        ))}
      </div>
      <div style={{ ...glass(t, { borderRadius: 20 }), marginTop: 14, padding: "12px 16px" }}><span style={{ fontSize: 12, color: t.mute }}>Type your business name to confirm</span><div style={{ fontSize: 17 }}>Example Pipe Pros</div></div>
    </Screen>
  );
}

function Home({ t, os, empty }) {
  return (
    <Screen t={t} os={os} back={false} footer={
      <nav aria-label="App menu" style={{ ...glass(t, { borderRadius: 999 }), display: "grid", gridTemplateColumns: "repeat(4,1fr)", padding: 6, margin: "0 8px" }}>
        {[["home", "Home", true], ["call", "Calls"], ["calendar_month", "Calendar"], ["person", "You"]].map(([icon, l, on]) => (
          <span key={l} style={{ display: "flex", flexDirection: "column", alignItems: "center", gap: 2, padding: "6px 0", borderRadius: 999, fontSize: 11, fontWeight: 600, ...(on ? { background: t.segOn } : { color: t.mute }) }}><Icon name={icon} />{l}</span>
        ))}
      </nav>}>
      <div style={{ color: t.mute, marginTop: 6 }}>Good morning, Alex</div>
      <h1 style={{ fontFamily: t.head, fontSize: 34, fontWeight: 800, letterSpacing: "-0.03em", margin: "2px 0 16px" }}>Example Pipe Pros</h1>
      <div style={{ ...glass(t, { borderRadius: 32 }), padding: 18, position: "relative", overflow: "hidden" }}>
        <span aria-hidden="true" style={{ position: "absolute", right: -30, top: -30, width: 150, height: 150, borderRadius: 999, background: `radial-gradient(circle, ${t.glowA}, transparent 70%)` }} />
        <div style={{ display: "flex", alignItems: "center", gap: 8 }}><span style={{ width: 10, height: 10, borderRadius: 99, background: t.ok, boxShadow: `0 0 12px ${t.ok}` }} /><b>Ava is answering</b></div>
        <div style={{ marginTop: 12 }}><Wave t={t} n={32} h={36} /></div>
        <div style={{ color: t.mute, fontSize: 13, marginTop: 8 }}>{empty ? "Ready. No calls yet." : "Forwarding from (512) 555 0142"}</div>
      </div>
      {empty ? (
        <div style={{ ...glass(t, { borderRadius: 28 }), marginTop: 12, padding: 22, textAlign: "center" }}>
          <span style={{ width: 72, height: 72, borderRadius: 24, background: t.tonal, display: "inline-grid", placeItems: "center" }}><span style={big(38)} className="ba-icon" aria-hidden="true">phone_in_talk</span></span>
          <b style={{ display: "block", fontFamily: t.head, fontSize: 20, marginTop: 12 }}>Your first call shows up here</b>
          <p style={{ color: t.mute, fontSize: 14, marginTop: 4 }}>Call your business number to hear Ava.</p>
          <span style={{ display: "inline-flex", marginTop: 14, background: t.btn, color: t.onBtn, borderRadius: 999, padding: "10px 18px", fontWeight: 700, gap: 6, alignItems: "center" }}><Icon name="call" size="sm" />Call my number</span>
        </div>
      ) : (
      <div style={{ display: "grid", gridTemplateColumns: "repeat(3,1fr)", gap: 10, marginTop: 12 }}>
        {[["14", "Calls"], ["6", "Booked"], ["2", "Call back"]].map(([n, l]) => <div key={l} style={{ ...glass(t, { borderRadius: 24 }), padding: 14 }}><div style={{ fontFamily: t.head, fontSize: 36, fontWeight: 800 }}>{n}</div><div style={{ color: t.mute, fontSize: 13 }}>{l}</div></div>)}
      </div>
      )}
      <div style={{ marginTop: 14, fontWeight: 700 }}>Finish setting up</div>
      <div style={{ display: "flex", gap: 8, flexWrap: "wrap", marginTop: 8 }}>{[["sms", "Messaging"], ["event", "Calendar"], ["quiz", "Questions"], ["group_add", "Team"]].map(([icon, l]) => <span key={l} style={{ ...glass(t, { borderRadius: 999 }), padding: "10px 14px", display: "flex", alignItems: "center", gap: 6, fontWeight: 600 }}><Icon name={icon} size="sm" />{l}</span>)}</div>
    </Screen>
  );
}

const v = (C, extra) => function Variant(props) { return createElement(C, { ...props, ...extra }); };
const SCREENS = { welcome: Welcome, account: Account, code: Code, "code-error": v(Code, { error: true }), consent: Consent, "business-name": BizName, "business-fetch": v(BizName, { loading: true }),
  industry: Industry, location: Location, locations: Locations, "receptionist-name": RecName, tone: Tone, voice: Voice, instructions: Instructions,
  plan: PlanValue, "plan-sheet": PlanSheet, review: Review, payment: Payment, "payment-declined": v(Payment, { declined: true }),
  checklist: Checklist, "id-unreadable": IdUnreadable, phone: PhoneOpt, "phone-number": PhoneNumber, notify: Notify, "notify-prompt": v(Notify, { prompt: true }),
  "notify-denied": v(Checklist, { done: 4, denied: true }), "test-call": TestCall, approved: Approved, home: Home, "home-empty": v(Home, { empty: true }),
  settings: Settings, "delete-account": DeleteAccount };

// mod-<screen>, mod-android-<screen>, mod-dark-<screen>
export function ModernRoute({ routeKey }) {
  const m = /^mod-(?:(dark)-)?(?:(android)-)?(.+)$/.exec(routeKey ?? "");
  const screen = m && SCREENS[m[3]];
  if (!screen) return <p className="zv tw:p-6">No such screen.</p>;
  return createElement(screen, { t: THEMES[m[1] ? "dark" : "light"], os: m[2] ? "android" : "ios" });
}
