// Development only: the Zella Voice app's sign-up, modern iOS and Android (/dev/mockups/app-ios-<screen> and
// app-android-<screen>), in the order the owner approved (D-324), one question or decision per screen. Owner feedback
// of 20 Dec 2026 on the first phone mock-up: "old look designs", make it modern iOS and Android. The notes for the
// owner are on their own page (/dev/mockups/sua-notes), never on a screen.
// The iOS screens follow UXKIN references (D-325); the Android screens follow Material 3 (UXKIN is iOS only):
//   welcome     Google Gemini onboarding https://uxkin.com/apps/a_M1F-KUaZfWNG?platform=ios&journey=j_p76cbaLWbSjT
//   account     1Password sign up https://uxkin.com/apps/a_wwwgkMLlSx-E?platform=ios&screen=s_tYRYIfC7au1Q
//               Around sign up https://uxkin.com/apps/a_kqcFHUuQDYCW?platform=ios&screen=s_5j_IKEoFruJ4
//   code, phone Mozi verify a phone number https://uxkin.com/apps/a_K7-gFEJejDOV?platform=ios&journey=j_XKRRKbbMMwys
//   consent     Kin welcome https://uxkin.com/apps/a_zHmg6Gz6TKTD?platform=ios&screen=s_EyIw0jJUHUyb
//   industry    DailyArt onboarding https://uxkin.com/apps/a_1iREufVGR7zX?platform=ios&journey=j_0ujDa1iyzeMn
//   voice       Google Gemini voice picker https://uxkin.com/apps/a_M1F-KUaZfWNG?platform=ios&journey=j_XWmP5a3eDKOV
//   plan        1Password choose a plan https://uxkin.com/apps/a_wwwgkMLlSx-E?platform=ios&journey=j_9BG8B03MymqE
//   payment     Revolut add a card https://uxkin.com/apps/a_lPGm_qNq1W5o?platform=ios&journey=j_AQUkeZpa5t_g
//   checklist   Andante account setup https://uxkin.com/apps/a_0aiWivNZX2Rj?platform=ios&screen=s_9C2nM5SK-65i
// Production's plans, industries and voices (read only); the example business is made up (BIZ-9). Nothing is saved.
import { Icon } from "@/Icon";
import { AppleMark, GoogleMark, IOS, Keypad, List, Phone, Primary, Row, Secondary, Segmented, Sheet, Title, Toggle, Tonal } from "./signup/AppFrame.jsx";

// the steps of D-324 as progress (welcome and the screens after approval have none)
const P = { account: 1 / 9, consent: 2 / 9, business: 3 / 9, receptionist: 4 / 9, plan: 5 / 9, review: 6 / 9, payment: 7 / 9, setup: 8 / 9 };

const Muted = ({ children, className = "" }) => <p className={`tw:text-[15px] tw:leading-snug tw:text-muted-foreground ${className}`}>{children}</p>;
const Field = ({ os, label, value, icon, focused }) => (
  <div className={`tw:flex tw:min-h-[56px] tw:items-center tw:gap-3 tw:px-4 ${os === IOS ? "tw:rounded-[12px] tw:bg-[var(--zella-alt)]" : `tw:rounded-[4px] tw:border ${focused ? "tw:border-2 tw:border-primary" : "tw:border-[var(--zella-border-strong)]"}`}`}>
    {icon ? <Icon name={icon} className="tw:text-muted-foreground" /> : null}
    <span className="tw:flex tw:flex-1 tw:flex-col">{label ? <span className="tw:text-[12px] tw:text-muted-foreground">{label}</span> : null}<span className="tw:text-[17px]">{value}</span></span>
  </div>
);

/* ---------- 0 welcome ---------- */
function Welcome({ os }) {
  return (
    <Phone os={os} back={false} dark footer={<div className="tw:grid tw:gap-2"><button type="button" className={`tw:h-[52px] tw:w-full tw:bg-[var(--zella-card)] tw:font-semibold tw:text-primary ${os === IOS ? "tw:rounded-[14px] tw:text-[17px]" : "tw:rounded-full"}`}>Get started</button><button type="button" className="tw:h-12 tw:w-full tw:text-[17px] tw:font-semibold">See how it works</button></div>}>
      <div className="tw:flex tw:h-full tw:flex-col tw:justify-end tw:pb-6">
        <img src="/brand/zella-two-bars.svg" alt="" className="tw:mb-8 tw:h-14 tw:w-fit" />
        <h1 className="tw:text-[40px] tw:font-bold tw:leading-[1.05] tw:tracking-[-0.02em]">Never miss a call again</h1>
        <p className="tw:mt-3 tw:text-[17px] tw:opacity-80">Zella Voice answers your business calls, books jobs and texts you what happened. Set up in about 10 minutes.</p>
      </div>
    </Phone>
  );
}

/* ---------- 1 account ---------- */
function Account({ os }) {
  const pill = os === IOS ? "tw:rounded-[14px] tw:h-[52px] tw:text-[17px]" : "tw:rounded-full tw:h-14 tw:text-[16px]";
  return (
    <Phone os={os} progress={P.account} appTitle="Create account" footer={<Muted className="tw:pb-2 tw:text-center tw:text-[13px]">Already have an account? <span className="tw:font-semibold tw:text-foreground">Sign in</span></Muted>}>
      <Title os={os} sub="Your AI receptionist is about 10 minutes away.">Create your account</Title>
      <div className="tw:grid tw:gap-3">
        {os === IOS ? (
          <>
            <button type="button" className={`tw:flex tw:w-full tw:items-center tw:justify-center tw:gap-2 tw:bg-foreground tw:font-semibold tw:text-[var(--zella-card)] ${pill}`}><AppleMark />Continue with Apple</button>
            <button type="button" className={`tw:flex tw:w-full tw:items-center tw:justify-center tw:gap-2 tw:border tw:border-[var(--zella-border-strong)] tw:font-semibold ${pill}`}><GoogleMark />Continue with Google</button>
          </>
        ) : (
          <>
            <button type="button" className={`tw:flex tw:w-full tw:items-center tw:justify-center tw:gap-2 tw:bg-primary tw:font-medium tw:text-primary-foreground ${pill}`}><GoogleMark />Continue with Google</button>
            <button type="button" className={`tw:flex tw:w-full tw:items-center tw:justify-center tw:gap-2 tw:border tw:border-[var(--zella-border-strong)] tw:font-medium ${pill}`}><AppleMark />Continue with Apple</button>
          </>
        )}
        <div className="tw:my-2 tw:flex tw:items-center tw:gap-3 tw:text-[13px] tw:text-muted-foreground"><span className="tw:h-px tw:flex-1 tw:bg-border" />or<span className="tw:h-px tw:flex-1 tw:bg-border" /></div>
        <Field os={os} label="Work email" value="alex@example.com" icon="mail" focused />
        <Tonal os={os}>Email me a code</Tonal>
        <Muted className="tw:text-center tw:text-[13px]">No password needed. We email you a 6 digit code.</Muted>
      </div>
    </Phone>
  );
}

function Code({ os }) {
  return (
    <Phone os={os} progress={P.account} appTitle="Check your email" footer={<><Primary os={os}>Continue</Primary><Keypad os={os} /></>}>
      <Title os={os} sub="We sent a 6 digit code to alex@example.com.">Check your email</Title>
      <div className="tw:flex tw:justify-between tw:gap-2">
        {["4", "8", "1", "", "", ""].map((d, i) => <span key={i} className={`tw:grid tw:h-14 tw:flex-1 tw:place-items-center tw:rounded-[12px] tw:text-[26px] tw:font-semibold ${i === 3 ? "tw:ring-2 tw:ring-[var(--zella-live)]" : ""} tw:bg-[var(--zella-alt)]`}>{d}</span>)}
      </div>
      <button type="button" className="tw:mt-4 tw:text-[15px] tw:font-semibold">Send a new code</button>
    </Phone>
  );
}

/* ---------- 2 consent ---------- */
function Consent({ os }) {
  const items = [["support_agent", "Answers your calls for you", "It listens, answers from what you tell it, books or takes a message, and sends you a summary."],
    ["mic", "Recordings, only on plans that have them", "Kept 30 days on Nova and 90 days on Apex, then deleted."],
    ["campaign", "Callers hear a notice", "Before anything is recorded, callers hear that the call may be recorded."],
    ["lock", "Your data stays yours", "Never sold. Download it or delete your account any time."]];
  return (
    <Phone os={os} progress={P.consent} appTitle="Your calls" footer={<><Primary os={os}>Agree and continue</Primary><Secondary os={os}>Not now</Secondary></>}>
      <Title os={os}>What Zella Voice does with your calls</Title>
      <div className="tw:grid tw:gap-5">
        {items.map(([icon, t, d]) => (
          <div key={t} className="tw:flex tw:gap-4"><span className="tw:grid tw:size-11 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-primary-soft)]"><Icon name={icon} /></span><span><span className="tw:block tw:text-[17px] tw:font-semibold">{t}</span><span className="tw:text-[15px] tw:leading-snug tw:text-muted-foreground">{d}</span></span></div>
        ))}
      </div>
      <Muted className="tw:mt-6 tw:text-[13px]">By continuing you agree to the <span className="tw:font-semibold tw:text-foreground tw:underline">Terms of Service</span> and <span className="tw:font-semibold tw:text-foreground tw:underline">Privacy Policy</span>.</Muted>
    </Phone>
  );
}

/* ---------- 3 business: name, industry, location, locations ---------- */
function BizName({ os }) {
  return (
    <Phone os={os} progress={P.business} appTitle="Your business" footer={<Primary os={os}>Continue</Primary>}>
      <Title os={os}>What's your business called?</Title>
      <div className="tw:grid tw:gap-3">
        <Field os={os} value="Example Pipe Pros" focused />
        <List os={os} label="Or fill it in from your website">
          <Row os={os} icon="language" title="examplepipepros.com" sub="Found your name, 5 services and your hours" trail={<Icon name="check_circle" className="tw:text-[var(--zella-success)]" />} />
        </List>
      </div>
    </Phone>
  );
}

const IND = [["Plumbing", "plumbing"], ["HVAC", "mode_fan"], ["Electrical", "electrical_services"], ["Home Services", "home_repair_service"], ["Beauty & Salon", "content_cut"], ["Automotive", "directions_car"]];
function Industry({ os, more = false }) {
  const sheet = more ? (
    <Sheet os={os} title="All industries">
      <div className={`tw:mb-3 tw:flex tw:h-10 tw:items-center tw:gap-2 tw:px-3 tw:text-muted-foreground ${os === IOS ? "tw:rounded-[10px] tw:bg-[var(--zella-subtle)]" : "tw:h-14 tw:rounded-full tw:bg-[var(--zella-subtle)]"}`}><Icon name="search" size="sm" />Search</div>
      <List os={os}>
        {[["Cleaning Services"], ["Pest Control"], ["Real Estate"], ["Restaurant"], ["Dental", true], ["Healthcare", true], ["Legal", true]].map(([n, closed]) => <Row key={n} os={os} title={n} sub={closed ? "Opening after legal review" : undefined} disabled={closed} trail={closed ? <Icon name="lock" size="sm" /> : null} />)}
      </List>
    </Sheet>
  ) : null;
  return (
    <Phone os={os} progress={P.business} appTitle="Your business" sheet={sheet} footer={<Primary os={os}>Continue</Primary>}>
      <Title os={os} sub="We tailor your receptionist to it.">What kind of business?</Title>
      <List os={os}>
        {IND.map(([n, icon]) => <Row key={n} os={os} icon={icon} title={n} trail="check" selected={n === "Plumbing"} />)}
        <Row os={os} icon="more_horiz" title="More industries" trail="chevron" tint="var(--zella-subtle)" />
      </List>
      <div className="tw:rounded-[14px] tw:bg-[var(--zella-primary-soft)] tw:p-4 tw:text-[15px]">"Thanks for calling Example Pipe Pros. Is this a plumbing emergency, or can I help you book a visit?"</div>
    </Phone>
  );
}

function Location({ os, zone = false }) {
  const sheet = zone ? (
    <Sheet os={os} title="Time zone" footer={<Primary os={os}>Done</Primary>}>
      <List os={os}>{["Eastern Time", "Central Time", "Mountain Time", "Arizona Time", "Pacific Time", "Alaska Time", "Hawaii Time"].map((z) => <Row key={z} os={os} title={z} trail="check" selected={z === "Central Time"} />)}</List>
    </Sheet>
  ) : null;
  return (
    <Phone os={os} progress={P.business} appTitle="Your business" sheet={sheet} footer={<Primary os={os}>Continue</Primary>}>
      <Title os={os} sub="From your phone's location. Change it if it's wrong.">Where is the business?</Title>
      <List os={os}>
        <Row os={os} icon="location_on" title="Austin, Texas" sub="Your business address" trail="chevron" />
        <Row os={os} icon="schedule" title="Time zone" trail={<span className="tw:flex tw:items-center tw:gap-1 tw:text-[17px] tw:text-muted-foreground">Central<Icon name="chevron_right" /></span>} />
      </List>
    </Phone>
  );
}

function Locations({ os }) {
  return (
    <Phone os={os} progress={P.business} appTitle="Your business" footer={<Primary os={os}>Continue</Primary>}>
      <Title os={os} sub="Each location gets its own number and hours.">How many locations?</Title>
      <Segmented os={os} items={["One", "Several"]} value="One" />
      <Muted className="tw:mt-4">Several locations are included in Apex.</Muted>
    </Phone>
  );
}

/* ---------- 4 receptionist: name, tone, voice ---------- */
function RecName({ os }) {
  return (
    <Phone os={os} progress={P.receptionist} appTitle="AI receptionist" footer={<Primary os={os}>Continue</Primary>}>
      <Title os={os} sub="Callers hear it when it answers.">Name your receptionist</Title>
      <Field os={os} value="Ava" focused />
      <div className="tw:mt-6 tw:flex tw:items-end tw:gap-2">
        <span className="tw:grid tw:size-9 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-primary tw:text-[14px] tw:font-semibold tw:text-primary-foreground">A</span>
        <span className="tw:rounded-[18px] tw:rounded-bl-[4px] tw:bg-[var(--zella-subtle)] tw:px-4 tw:py-3 tw:text-[16px]">Thanks for calling Example Pipe Pros, this is Ava. How can I help?</span>
      </div>
    </Phone>
  );
}

function Tone({ os }) {
  return (
    <Phone os={os} progress={P.receptionist} appTitle="AI receptionist" footer={<Primary os={os}>Continue</Primary>}>
      <Title os={os} sub="You can change it any time.">How should Ava sound?</Title>
      <List os={os}>
        {[["Professional", "Polite, clear and formal"], ["Friendly", "Warm, natural and helpful"], ["Warm", "Caring, patient and reassuring"], ["Casual", "Relaxed and direct"], ["Premium", "Poised and polished"]].map(([t, d]) => <Row key={t} os={os} title={t} sub={d} trail="check" selected={t === "Friendly"} />)}
      </List>
      <Muted>Add your own instructions after you're live.</Muted>
    </Phone>
  );
}

const VOICES = [["Marissa", "Warm and calm"], ["Burt", "Friendly and clear"], ["Andrea", "Bright and upbeat"], ["Steve", "Steady"], ["Sarah", "Soft"], ["Ryan", "Quick"]];
function Voice({ os, details = false }) {
  const sheet = details ? (
    <Sheet os={os} title="Marissa" footer={<Primary os={os}>Use Marissa</Primary>}>
      <List os={os}><Row os={os} title="Sounds" trail={<span className="tw:text-muted-foreground">Warm and calm</span>} /><Row os={os} title="Languages" trail={<span className="tw:text-muted-foreground">English, Spanish</span>} /><Row os={os} title="Included in" trail={<span className="tw:text-muted-foreground">Every plan</span>} /></List>
    </Sheet>
  ) : null;
  return (
    <Phone os={os} progress={P.receptionist} appTitle="AI receptionist" sheet={sheet} footer={<Primary os={os}>Choose Marissa</Primary>}>
      <Title os={os} sub="Swipe to hear each one.">Pick a voice</Title>
      <div className="tw:flex tw:flex-col tw:items-center tw:rounded-[28px] tw:bg-primary tw:px-5 tw:pb-6 tw:pt-10 tw:text-center tw:text-primary-foreground">
        <button type="button" aria-label="Play Marissa" className="tw:grid tw:size-20 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-live)]"><Icon name="play_arrow" className="tw:scale-150" /></button>
        <div className="tw:mt-6 tw:text-[40px] tw:font-semibold tw:leading-none">Marissa</div>
        <div className="tw:mt-2 tw:text-[16px] tw:opacity-80">Warm and calm</div>
        <div className="tw:mt-8 tw:flex tw:w-full tw:items-center tw:justify-between">
          <span className="tw:w-10" /><span className="tw:flex tw:gap-1.5" aria-hidden="true">{VOICES.map(([n]) => <span key={n} className={`tw:h-1.5 tw:rounded-full ${n === "Marissa" ? "tw:w-5 tw:bg-[var(--zella-on-primary)]" : "tw:w-1.5 tw:bg-[var(--zella-on-primary)] tw:opacity-40"}`} />)}</span>
          <button type="button" aria-label="Next voice" className="tw:grid tw:size-10 tw:place-items-center"><Icon name="chevron_right" /></button>
        </div>
      </div>
      <button type="button" className="tw:mt-4 tw:w-full tw:text-center tw:text-[15px] tw:font-semibold">Voice details</button>
      <Muted className="tw:text-center tw:text-[13px]">Core has 2 voices, Nova 6, Apex 12.</Muted>
    </Phone>
  );
}

/* ---------- 5 plan ---------- */
const PLANS = [["Core", 239, 2390, "200 call minutes, 1 location"], ["Nova", 499, 4990, "600 call minutes, recordings 30 days"], ["Apex", 1099, 10990, "1,750 minutes, 3 locations, two way texting"]];
function Plan({ os, details = false }) {
  const sheet = details ? (
    <Sheet os={os} title="What's in Nova" footer={<Primary os={os}>Choose Nova</Primary>}>
      <List os={os} label="Included">{["600 AI call minutes a month", "800 texts and 2,500 emails", "1 phone number, 1 location", "5 team members, 6 voices", "Recordings kept 30 days"].map((x) => <Row key={x} os={os} title={x} trail={<Icon name="check" className="tw:text-[var(--zella-success)]" />} />)}</List>
      <List os={os} label="Not included">{["Two way AI texting, $19 a month", "More than one location"].map((x) => <Row key={x} os={os} title={x} />)}</List>
    </Sheet>
  ) : null;
  return (
    <Phone os={os} progress={P.plan} appTitle="Choose a plan" sheet={sheet} footer={<Primary os={os} below={<Muted className="tw:pb-1 tw:pt-1 tw:text-center tw:text-[13px]">No free trial. Nothing goes live until our team approves your setup.</Muted>}>Continue with Nova</Primary>}>
      <Title os={os}>Choose your plan</Title>
      <Segmented os={os} items={["Monthly", "Yearly, save 17%"]} value="Monthly" />
      <div className="tw:mt-4 tw:grid tw:gap-3">
        {PLANS.map(([n, m, , d]) => (
          <div key={n} className={`tw:flex tw:items-center tw:gap-3 tw:rounded-[16px] tw:border-2 tw:p-4 ${n === "Nova" ? "tw:border-[var(--zella-live)]" : "tw:border-[var(--zella-border)]"}`}>
            <span className="tw:flex-1"><span className="tw:flex tw:items-center tw:gap-2 tw:text-[19px] tw:font-semibold">{n}{n === "Nova" ? <span className="tw:rounded-full tw:bg-[var(--zella-primary-soft)] tw:px-2 tw:py-0.5 tw:text-[12px]">Most chosen</span> : null}</span><span className="tw:text-[14px] tw:text-muted-foreground">{d}</span></span>
            <span className="tw:text-right"><span className="tw:block tw:text-[19px] tw:font-semibold">${m.toLocaleString("en-US")}</span><span className="tw:text-[13px] tw:text-muted-foreground">a month</span></span>
          </div>
        ))}
        <div className="tw:flex tw:items-center tw:gap-3 tw:rounded-[16px] tw:bg-[var(--zella-subtle)] tw:p-4"><span className="tw:flex-1"><span className="tw:block tw:text-[17px] tw:font-semibold">Enterprise</span><span className="tw:text-[14px] tw:text-muted-foreground">For enterprise needs, contact Zella Voice</span></span><Icon name="chevron_right" /></div>
      </div>
      <button type="button" className="tw:mt-3 tw:w-full tw:text-[15px] tw:font-semibold">See what's in each plan</button>
    </Phone>
  );
}

/* ---------- 6 review ---------- */
function Review({ os }) {
  return (
    <Phone os={os} progress={P.review} appTitle="Review" footer={<Primary os={os}>Continue to payment</Primary>}>
      <Title os={os}>Look good?</Title>
      <List os={os} label="Business">
        <Row os={os} title="Example Pipe Pros" sub="Plumbing, Austin, Central Time" trail="chevron" />
      </List>
      <List os={os} label="AI receptionist">
        <Row os={os} title="Ava" sub="Friendly, Marissa's voice" trail="chevron" />
        <Row os={os} title="Hours" sub="Mon to Fri 8 AM to 6 PM, Sat 9 AM to 1 PM" trail="chevron" />
      </List>
      <List os={os} label="Plan">
        <Row os={os} title="Nova, monthly" sub="$499 a month and $349 one time setup" trail="chevron" />
      </List>
      <Muted className="tw:px-4 tw:text-[13px]">After payment: verify your ID, set up your phone and make a test call.</Muted>
    </Phone>
  );
}

/* ---------- 7 payment ---------- */
function Payment({ os, addons = false }) {
  const sheet = addons ? (
    <Sheet os={os} title="Add ons" footer={<Primary os={os}>Done</Primary>}>
      <List os={os}>{[["Two way AI texting", "$19 a month", true], ["Call recordings and transcripts", "$19 a month", true], ["Website and Google leads", "$19 a month", false], ["Extra phone number", "$15 a month", false]].map(([t, p, on]) => <Row key={t} os={os} title={t} sub={p} trail={<Toggle os={os} on={on} />} />)}</List>
    </Sheet>
  ) : null;
  const pay = os === IOS
    ? <button type="button" className="tw:flex tw:h-[52px] tw:w-full tw:items-center tw:justify-center tw:gap-1 tw:rounded-[14px] tw:bg-foreground tw:text-[20px] tw:font-semibold tw:text-[var(--zella-card)]"><AppleMark />Pay</button>
    : <button type="button" className="tw:flex tw:h-14 tw:w-full tw:items-center tw:justify-center tw:gap-2 tw:rounded-full tw:bg-foreground tw:text-[18px] tw:font-medium tw:text-[var(--zella-card)]"><GoogleMark />Pay</button>;
  return (
    <Phone os={os} progress={P.payment} appTitle="Payment" sheet={sheet} footer={<div className="tw:grid tw:gap-2">{pay}<Tonal os={os} icon="credit_card">Pay with card</Tonal></div>}>
      <Title os={os}>Payment</Title>
      <List os={os}>
        <Row os={os} title="Nova, monthly" trail={<span className="tw:text-[17px]">$499</span>} />
        <Row os={os} title="One time setup" trail={<span className="tw:text-[17px]">$349</span>} />
        <Row os={os} title="Add ons" sub="Two way AI texting, recordings" trail={<span className="tw:flex tw:items-center tw:gap-1 tw:text-[17px]">$38<Icon name="chevron_right" className="tw:text-muted-foreground" /></span>} />
      </List>
      <div className="tw:flex tw:items-baseline tw:justify-between tw:px-1"><span className="tw:text-[17px] tw:font-semibold">Total today</span><span className="tw:text-[28px] tw:font-bold">$886</span></div>
      <Muted className="tw:px-1 tw:text-[13px]">Plus applicable sales tax. Renews Jan 20, 2027. Paid through Stripe, the payment service.</Muted>
      <List os={os}><Row os={os} title="Pay automatically each month" trail={<Toggle os={os} on />} /></List>
    </Phone>
  );
}

/* ---------- 8 the setup checklist ---------- */
const CHECK = [["Payment received", "$886, receipt in your email", "done"], ["Verify your identity", "A photo of your ID", "now"], ["Set up your phone", "How callers reach Ava", "next"], ["Make a test call", "One call, up to 2 minutes", "next"], ["Zella Voice review", "Usually the same business day", "next"]];
function Checklist({ os, step = 1 }) {
  return (
    <Phone os={os} back={false} appTitle="Setting up" footer={<Primary os={os}>{step === 1 ? "Verify my identity" : step === 2 ? "Set up my phone" : "Call me now"}</Primary>}>
      <Title os={os} sub="About 5 to 10 minutes. We'll email you when you're live.">Almost there</Title>
      <List os={os}>
        {CHECK.map(([t, d], i) => {
          const state = i < step ? "done" : i === step ? "now" : "next";
          return (
            <Row key={t} os={os} title={t} sub={i < step ? (i === 1 ? "Sent for review" : i === 2 ? "Forwarding from (512) 555 0142" : d) : d}
              icon={state === "done" ? "check" : state === "now" ? ["badge", "call_split", "call", "schedule"][i - 1] : "radio_button_unchecked"}
              tint={state === "done" ? "var(--zella-success-bg)" : state === "now" ? "var(--zella-primary-soft)" : "var(--zella-subtle)"}
              trail={state === "now" ? <Icon name="chevron_right" /> : null} />
          );
        })}
      </List>
      {step === 1 ? null : <Muted className="tw:px-4 tw:text-[13px]">Ava starts answering once a Zella Voice owner approves your setup.</Muted>}
    </Phone>
  );
}

function IdCheck({ os }) {
  return (
    <Phone os={os} progress={P.setup} appTitle="Verify your identity" footer={<Primary os={os} icon="photo_camera">Take a photo</Primary>}>
      <Title os={os} sub="A driver's license, state ID or passport. Our team checks it by hand.">Photo of your ID</Title>
      <div className="tw:grid tw:aspect-[1.58] tw:place-items-center tw:rounded-[20px] tw:border-2 tw:border-dashed tw:border-[var(--zella-border-strong)] tw:bg-[var(--zella-alt)]"><Icon name="badge" className="tw:scale-[2] tw:text-muted-foreground" /></div>
      <button type="button" className="tw:mt-4 tw:w-full tw:text-[15px] tw:font-semibold">Upload a file instead</button>
    </Phone>
  );
}

function PhoneSetup({ os, explain = false }) {
  const sheet = explain ? (
    <Sheet os={os} title="Forward or transfer?" footer={<Primary os={os}>Got it</Primary>}>
      <div className="tw:grid tw:gap-4 tw:pb-2 tw:text-[15px] tw:leading-snug">
        <p><span className="tw:font-semibold">Forwarding</span> keeps your number with your phone company and passes calls on. Quick and easy to undo.</p>
        <p><span className="tw:font-semibold">Transferring</span> moves your number to Zella Voice for good, through Telnyx, the phone carrier. It takes 1 to 3 weeks and calls keep working.</p>
      </div>
    </Sheet>
  ) : null;
  return (
    <Phone os={os} progress={P.setup} appTitle="Your phone" sheet={sheet} footer={<Primary os={os}>Continue</Primary>}>
      <Title os={os}>How should callers reach Ava?</Title>
      <List os={os}>
        <Row os={os} icon="phone_forwarded" title="Keep my number, forward calls" sub="Most businesses pick this" trail="check" selected />
        <Row os={os} icon="add_call" title="Get a new number" sub="A local number in your area code" trail="check" />
        <Row os={os} icon="swap_horiz" title="Transfer my number" sub="Moves to Zella Voice for good" trail="check" />
        <Row os={os} icon="help" title="Help me choose" trail="check" />
      </List>
      <button type="button" className="tw:w-full tw:text-[15px] tw:font-semibold">Forward or transfer?</button>
    </Phone>
  );
}

function PhoneNumber({ os }) {
  return (
    <Phone os={os} progress={P.setup} appTitle="Your phone" footer={<><Primary os={os}>Continue</Primary><Keypad os={os} /></>}>
      <Title os={os} sub="The number your customers call today.">What's your business number?</Title>
      <div className="tw:flex tw:items-center tw:gap-2 tw:text-[32px] tw:font-semibold"><span className="tw:rounded-[10px] tw:bg-[var(--zella-alt)] tw:px-3 tw:py-1 tw:text-[22px]">+1</span>(512) 555 01<span className="tw:h-8 tw:w-0.5 tw:animate-pulse tw:bg-[var(--zella-live)]" /></div>
    </Phone>
  );
}

function Transfer({ os }) {
  const steps = [["Submitted", "Dec 20, 2:44 PM", "done"], ["Under review", "Checking with your phone company", "now"], ["Action needed", "Only if we need something from you", "next"], ["Completed", "Your number is with Zella Voice", "next"]];
  return (
    <Phone os={os} progress={P.setup} appTitle="Number transfer" footer={<Primary os={os}>Back to setup</Primary>}>
      <Title os={os} sub="Calls keep working the whole time. We'll email you at each step.">Transferring (512) 555 0142</Title>
      <ol>
        {steps.map(([t, d, s], i) => (
          <li key={t} className="tw:flex tw:gap-4">
            <span className="tw:flex tw:flex-col tw:items-center"><span className={`tw:grid tw:size-8 tw:place-items-center tw:rounded-full ${s === "done" ? "tw:bg-[var(--zella-success)] tw:text-[var(--zella-on-success)]" : s === "now" ? "tw:bg-[var(--zella-live)] tw:text-[var(--zella-on-primary)]" : "tw:bg-[var(--zella-subtle)] tw:text-muted-foreground"}`}>{s === "done" ? <Icon name="check" size="sm" /> : i + 1}</span>{i < steps.length - 1 ? <span className="tw:my-1 tw:w-0.5 tw:flex-1 tw:bg-border" /> : null}</span>
            <span className="tw:pb-6"><span className={`tw:block tw:text-[17px] ${s === "now" ? "tw:font-semibold" : ""}`}>{t}</span><span className="tw:text-[15px] tw:text-muted-foreground">{d}</span></span>
          </li>
        ))}
      </ol>
    </Phone>
  );
}

function TestCall({ os }) {
  return (
    <Phone os={os} back={false} dark footer={<div className="tw:flex tw:justify-center tw:pb-4"><button type="button" aria-label="End call" className="tw:grid tw:size-[72px] tw:place-items-center tw:rounded-full tw:bg-[var(--zella-danger)] tw:text-[var(--zella-on-primary)]"><Icon name="call_end" /></button></div>}>
      <div className="tw:flex tw:h-full tw:flex-col tw:items-center tw:pt-16 tw:text-center">
        <span className="tw:grid tw:size-24 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-live)] tw:text-[40px] tw:font-semibold">A</span>
        <div className="tw:mt-5 tw:text-[30px] tw:font-semibold">Ava</div>
        <div className="tw:text-[17px] tw:opacity-80">Test call, 0:42 of 2:00</div>
        <div className="tw:mt-10 tw:w-full tw:rounded-[20px] tw:bg-[var(--zella-primary-hover)] tw:p-4 tw:text-left tw:text-[15px] tw:leading-snug">
          <p><span className="tw:font-semibold">Ava:</span> Thanks for calling Example Pipe Pros, this is Ava. Is this an emergency, or can I help you book a visit?</p>
          <p className="tw:mt-2 tw:opacity-80"><span className="tw:font-semibold">You:</span> My kitchen sink is blocked.</p>
        </div>
        <p className="tw:mt-4 tw:text-[13px] tw:opacity-70">You can test more once you're live.</p>
      </div>
    </Phone>
  );
}

/* ---------- 9 welcome, and the app's home ---------- */
const FINISH = [["sms", "Messaging", "Callbacks on, a summary text after each call"], ["hub", "Integrations", "Book jobs into Google Calendar"], ["quiz", "Common questions", "5 answers suggested for plumbing"], ["group_add", "Invite your team", "Nova includes 5 people"]];
function Approved({ os }) {
  return (
    <Phone os={os} back={false} footer={<Primary os={os}>Go to my home</Primary>}>
      <div className="tw:flex tw:flex-col tw:items-center tw:pt-10 tw:text-center">
        <span className="tw:grid tw:size-20 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)]"><Icon name="celebration" className="tw:scale-150" /></span>
        <h1 className={`tw:mt-6 ${os === IOS ? "tw:text-[34px] tw:font-bold" : "tw:text-[28px]"} tw:leading-tight`}>You're live</h1>
        <Muted className="tw:mt-2 tw:text-[17px]">Example Pipe Pros is approved. Ava is answering your calls now.</Muted>
      </div>
    </Phone>
  );
}

function Home({ os }) {
  return (
    <Phone os={os} back={false} bg="var(--zella-bg)" footer={
      <nav aria-label="App menu" className="tw:-mx-5 tw:grid tw:grid-cols-4 tw:border-t tw:border-border">
        {[["home", "Home", true], ["call", "Calls"], ["calendar_month", "Calendar"], ["menu", "More"]].map(([icon, l, on]) => (
          <span key={l} className={`tw:flex tw:h-14 tw:flex-col tw:items-center tw:justify-center tw:gap-0.5 tw:text-[11px] ${on ? "tw:font-semibold" : "tw:text-muted-foreground"}`}>
            <span className={os === IOS ? "" : `tw:grid tw:h-8 tw:w-16 tw:place-items-center tw:rounded-full ${on ? "tw:bg-[var(--zella-primary-soft)]" : ""}`}><Icon name={icon} /></span>{l}
          </span>
        ))}
      </nav>}>
      <Title os={os} sub="Example Pipe Pros">Good morning, Alex</Title>
      <div className="tw:mb-5 tw:flex tw:items-center tw:gap-3 tw:rounded-[20px] tw:bg-primary tw:p-4 tw:text-primary-foreground">
        <span className="tw:size-3 tw:rounded-full tw:bg-[var(--zella-live)]" /><span className="tw:flex-1"><span className="tw:block tw:font-semibold">Ava is answering</span><span className="tw:text-[13px] tw:opacity-80">Forwarding from (512) 555 0142</span></span>
      </div>
      <List os={os} label="Finish setting up, 0 of 4">
        {FINISH.map(([icon, t, d]) => <Row key={t} os={os} icon={icon} title={t} sub={d} trail="chevron" />)}
      </List>
    </Phone>
  );
}

// every screen, in order; android: the screens drawn in Material 3 too
const APP_SCREENS = [
  ["welcome", Welcome, true], ["account", Account, true], ["code", Code, false], ["consent", Consent, false],
  ["business-name", BizName, false], ["industry", Industry, true], ["industry-more", (p) => <Industry {...p} more />, true],
  ["location", Location, false], ["timezone", (p) => <Location {...p} zone />, false], ["locations", Locations, false],
  ["receptionist-name", RecName, false], ["tone", Tone, false], ["voice", Voice, true], ["voice-details", (p) => <Voice {...p} details />, false],
  ["plan", Plan, true], ["plan-details", (p) => <Plan {...p} details />, true], ["review", Review, false],
  ["payment", Payment, true], ["payment-addons", (p) => <Payment {...p} addons />, true],
  ["checklist", Checklist, true], ["id", IdCheck, false], ["phone", PhoneSetup, false], ["phone-explain", (p) => <PhoneSetup {...p} explain />, false],
  ["phone-number", PhoneNumber, false], ["transfer", Transfer, false], ["checklist-call", (p) => <Checklist {...p} step={3} />, false], ["test-call", TestCall, false],
  ["approved", Approved, false], ["home", Home, true],
];

// the screen for an address such as app-ios-plan or app-android-plan, or a short note when there is none
export function AppRoute({ routeKey }) {
  const m = /^app-(ios|android)-(.+)$/.exec(routeKey ?? "");
  const hit = m && APP_SCREENS.find(([k, , android]) => k === m[2] && (m[1] === "ios" || android));
  if (!hit) return <p className="zv tw:p-6">No such app screen.</p>;
  const Screen = hit[1];
  return <Screen os={m[1]} />;
}

// the notes for the owner, on their own page (never on a phone screen)
const NOTES = [
  ["Order", "The steps follow decision 324, the same on the app and the website: welcome, account, your calls, business, AI receptionist, plan, review, payment, then the setup checklist (ID, phone, a test call, the Zella Voice review)."],
  ["Look", "Modern iOS and Android in the Zella Voice palette and Geist (decision 328)."],
  ["Account", "Apple first on iOS and Google first on Android, or an emailed code. No password."],
  ["Your calls", "\"Not now\" keeps the account and signs out; nothing is set up until they agree. Terms (0.1) and Privacy (0.2) are drafts, and the recording notice wording is empty and not legally reviewed, so this screen can't go live yet."],
  ["Industries", "The six regulated industries are listed under More industries but locked until their legal review."],
  ["Plan labels", "Features a plan lacks are labelled, never hidden (decision 323). Custom shows no price: Enterprise, contact Zella Voice."],
  ["Payment", "Apple Pay on iOS and Google Pay on Android come first, then a card, through Stripe, the payment service. No free trial."],
  ["Test call", "One call of up to 2 minutes, after payment (decision 323)."],
  ["Approval", "Every signup waits for a Zella Voice owner's approval (decision 320); declining refunds everything, the setup fee included, and sends the reason (decision 323)."],
  ["Modern look", "Routes mod, mod android and mod dark: a modern interface in the original Zella Voice colours (paper, midnight, coral, Geist), light by default, as you asked on 20 Dec (decision 328 answers decision 58). Method from the React Native App Design plugin: value before asks, one decision per screen, permissions only when needed, every state shown."],
  ["Owner question: Apple sign in", "Apple requires Sign in with Apple because Google sign in is offered. It is on the account screen."],
  ["Owner question: deletion", "Apple requires account deletion inside the app. Mocked in Settings, Delete account (mod settings and mod delete account). What is deleted and when, and what happens to a transferred number, needs your decision."],
  ["Owner question: payment", "Apple may require in app purchase for digital subscriptions. Zella Voice answers phone calls outside the app, which may be exempt. Needs checking before launch; if it is not exempt, the app's payment step opens the website instead."],
  ["References", "iOS: Google Gemini onboarding and voice picker, 1Password and Around sign up, Mozi phone verification, Kin welcome, DailyArt onboarding, 1Password plans, Revolut add a card, Andante account setup (links in KitAppSignup.jsx). Android: Material 3."],
];

export function AppNotes() {
  return (
    <div className="zv tw:mx-auto tw:max-w-[720px] tw:px-5 tw:py-10 tw:text-foreground">
      <h1 className="tw:text-[length:var(--zella-text-page)] tw:font-semibold">App sign up: notes for the owner</h1>
      <p className="tw:mt-1 tw:text-muted-foreground">One page per screen, for iOS and for Android. The links to the references are in the mockup file.</p>
      <dl className="tw:mt-6 tw:divide-y tw:divide-border">
        {NOTES.map(([t, d]) => <div key={t} className="tw:grid tw:gap-1 tw:py-3 tw:sm:grid-cols-[140px_1fr]"><dt className="tw:font-semibold">{t}</dt><dd className="tw:text-[var(--zella-text-2)]">{d}</dd></div>)}
      </dl>
    </div>
  );
}
