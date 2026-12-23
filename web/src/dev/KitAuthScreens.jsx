// Development only: every sign-in and sign-up screen on the one split layout (owner, 21 Dec 2026), as mock-up routes
// (/dev/mockups/auth-*): the business owner's sign-in (email code, password, forgot password, set a new password), the
// Zella Voice admin sign-in with its authenticator code (its own wording, no sign-up link), and invite setup. The self
// sign-up account screen uses the same layout (KitSelfSignup.jsx). Made-up example data; nothing calls a server.
import { Button } from "@/components/ui/button";
import { Field, FieldDescription, FieldGroup, FieldLabel } from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import { Separator } from "@/components/ui/separator";
import { Icon } from "@/Icon";
import { AuthSplit } from "./signup/AuthSplit.jsx";
import { EXAMPLE } from "./signup/signupData.js";
import { TAP } from "./signup/SignupParts.jsx";

function Code({ digits = ["4", "8", "1", "", "", ""], label = "6 digit code" }) {
  const at = digits.findIndex((d) => d === "");
  return (
    <div className="tw:flex tw:justify-center tw:gap-2" role="group" aria-label={label}>
      {digits.map((d, i) => (
        <input key={i} defaultValue={d} inputMode="numeric" autoComplete={i === 0 ? "one-time-code" : "off"} maxLength={1} pattern="[0-9]"
          aria-label={`Digit ${i + 1} of ${digits.length}`}
          onInput={(e) => { e.currentTarget.value = e.currentTarget.value.replace(/[^0-9]/g, ""); if (e.currentTarget.value) e.currentTarget.nextElementSibling?.focus(); }}
          onKeyDown={(e) => { if (e.key === "Backspace" && !e.currentTarget.value) e.currentTarget.previousElementSibling?.focus(); }}
          className={`tw:h-14 tw:w-12 tw:rounded-[var(--zella-radius-md)] tw:border tw:bg-card tw:text-center tw:text-2xl tw:font-semibold tw:outline-none tw:focus-visible:border-[var(--zella-live)] tw:focus-visible:ring-2 tw:focus-visible:ring-[var(--zella-primary-ring)] ${i === at ? "tw:border-[var(--zella-live)] tw:ring-1 tw:ring-[var(--zella-live)]" : "tw:border-[var(--zella-border-strong)]"}`} />
      ))}
    </div>
  );
}

function Social() {
  return (
    <>
      <div className="tw:grid tw:gap-3">
        <Button variant="outline" className={`tw:w-full ${TAP}`}><Icon name="account_circle" size="sm" />Continue with Google</Button>
        <Button variant="outline" className={`tw:w-full ${TAP}`}><Icon name="ios" size="sm" />Continue with Apple</Button>
      </div>
      <div className="tw:flex tw:items-center tw:gap-3 tw:text-sm tw:text-muted-foreground"><Separator className="tw:flex-1" />or<Separator className="tw:flex-1" /></div>
    </>
  );
}

const Foot = ({ children }) => <p className="tw:text-center tw:text-sm tw:text-muted-foreground">{children}</p>;
const A = ({ children }) => <a href="#x" className="tw:font-semibold tw:text-foreground tw:underline">{children}</a>;

/* the business owner's sign-in */

export function AuthSignIn({ frame }) {
  return (
    <AuthSplit title="Sign in to Zella Voice" lead="Your calls, bookings and customers." frame={frame}>
      <Social />
      <FieldGroup>
        <Field><FieldLabel htmlFor="si-email">Email</FieldLabel><Input id="si-email" type="email" defaultValue={EXAMPLE.email} autoComplete="email" className="tw:h-11" /><FieldDescription>We email you a 6 digit code.</FieldDescription></Field>
      </FieldGroup>
      <Button className={`tw:w-full ${TAP}`}>Email me a code</Button>
      <div className="tw:flex tw:justify-between tw:text-sm"><Button variant="link" className={`tw:px-0 ${TAP}`}>Use a password instead</Button><Button variant="link" className={`tw:px-0 ${TAP}`}>Forgot password?</Button></div>
      <Foot>New to Zella Voice? <A>Create an account</A></Foot>
    </AuthSplit>
  );
}

export function AuthCode() {
  return (
    <AuthSplit title="Check your email" lead={<>We sent a 6 digit code to <span className="tw:font-semibold tw:text-foreground">{EXAMPLE.email}</span>. It works for 10 minutes.</>}>
      <Code />
      <Button className={`tw:w-full ${TAP}`} disabled>Sign in</Button>
      <div className="tw:flex tw:justify-between tw:text-sm"><Button variant="link" className={`tw:px-0 ${TAP}`}>Send a new code</Button><Button variant="link" className={`tw:px-0 ${TAP}`}>Use another email</Button></div>
    </AuthSplit>
  );
}

export function AuthPassword() {
  return (
    <AuthSplit title="Sign in with your password" lead="For accounts that set a password.">
      <FieldGroup>
        <Field><FieldLabel htmlFor="pw-email">Email</FieldLabel><Input id="pw-email" type="email" defaultValue={EXAMPLE.email} autoComplete="email" className="tw:h-11" /></Field>
        <Field><div className="tw:flex tw:items-center tw:justify-between"><FieldLabel htmlFor="pw-pass">Password</FieldLabel><Button variant="link" className={`tw:h-auto tw:px-0 tw:text-sm ${TAP}`}>Forgot password?</Button></div><Input id="pw-pass" type="password" defaultValue="examplepassword" autoComplete="current-password" className="tw:h-11" /></Field>
      </FieldGroup>
      <Button className={`tw:w-full ${TAP}`}>Sign in</Button>
      <Foot><A>Email me a code instead</A></Foot>
    </AuthSplit>
  );
}

export function AuthForgot() {
  return (
    <AuthSplit title="Reset your password" lead="Enter your email and we'll send you a link to set a new one.">
      <FieldGroup><Field><FieldLabel htmlFor="fg-email">Email</FieldLabel><Input id="fg-email" type="email" defaultValue={EXAMPLE.email} autoComplete="email" className="tw:h-11" /></Field></FieldGroup>
      <Button className={`tw:w-full ${TAP}`}>Send the link</Button>
      <Foot>Remembered it? <A>Back to sign in</A></Foot>
    </AuthSplit>
  );
}

export function AuthReset() {
  return (
    <AuthSplit title="Set a new password" lead={<>For <span className="tw:font-semibold tw:text-foreground">{EXAMPLE.email}</span>.</>}>
      <FieldGroup>
        <Field><FieldLabel htmlFor="rs-new">New password</FieldLabel><Input id="rs-new" type="password" defaultValue="examplepassword2026" autoComplete="new-password" className="tw:h-11" /><FieldDescription>At least 12 characters. A short sentence works well.</FieldDescription></Field>
        <Field><FieldLabel htmlFor="rs-again">Type it again</FieldLabel><Input id="rs-again" type="password" defaultValue="examplepassword2026" autoComplete="new-password" className="tw:h-11" /></Field>
      </FieldGroup>
      <Button className={`tw:w-full ${TAP}`}>Save and sign in</Button>
    </AuthSplit>
  );
}

/* the Zella Voice admin: its own wording, an authenticator code, and no sign-up link */

export function AuthAdmin() {
  return (
    <AuthSplit admin eyebrow="Zella Voice admin" title="Sign in to the admin" lead="For Zella Voice staff only.">
      <FieldGroup>
        <Field><FieldLabel htmlFor="ad-email">Work email</FieldLabel><Input id="ad-email" type="email" defaultValue="staff@example.com" autoComplete="email" className="tw:h-11" /></Field>
        <Field><div className="tw:flex tw:items-center tw:justify-between"><FieldLabel htmlFor="ad-pass">Password</FieldLabel><Button variant="link" className={`tw:h-auto tw:px-0 tw:text-sm ${TAP}`}>Forgot password?</Button></div><Input id="ad-pass" type="password" defaultValue="examplepassword" autoComplete="current-password" className="tw:h-11" /></Field>
      </FieldGroup>
      <Button className={`tw:w-full ${TAP}`}>Continue</Button>
      <Foot>Next, you enter the code from your authenticator app.</Foot>
    </AuthSplit>
  );
}

export function AuthAdminCode() {
  return (
    <AuthSplit admin eyebrow="Zella Voice admin" title="Enter your authenticator code" lead="Open your authenticator app and type the 6 digit code for Zella Voice.">
      <Code digits={["2", "9", "1", "4", "", ""]} label="Authenticator code" />
      <Button className={`tw:w-full ${TAP}`} disabled>Sign in</Button>
      <Foot>Lost your authenticator? Ask the other Zella Voice owner to reset it.</Foot>
    </AuthSplit>
  );
}

/* invite: someone added to a business by its owner, or a business the Zella Voice team created */

export function AuthInvite() {
  return (
    <AuthSplit eyebrow="You're invited" title="Join Example Pipe Pros" lead="Alex Rivera added you as a manager. Set up your account to start.">
      <Social />
      <FieldGroup>
        <Field><FieldLabel htmlFor="iv-name">Your name</FieldLabel><Input id="iv-name" defaultValue="Jordan Example" autoComplete="name" className="tw:h-11" /></Field>
        <Field><FieldLabel htmlFor="iv-email">Email</FieldLabel><Input id="iv-email" type="email" defaultValue="jordan@example.com" readOnly className="tw:h-11 tw:bg-[var(--zella-subtle)]" /><FieldDescription>The invite is for this email.</FieldDescription></Field>
      </FieldGroup>
      <Button className={`tw:w-full ${TAP}`}>Email me a code</Button>
      <Foot>Not you? <A>Tell Alex</A></Foot>
    </AuthSplit>
  );
}
