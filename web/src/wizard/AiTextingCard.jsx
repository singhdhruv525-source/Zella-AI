// Two way AI texting in the automations step (owner approved mock-up create-automations, 15 Dec 2026: "ys build it").
// Built from the owner's shadcn UI Kit, as the mock-up: a Card with a Switch, an Alert while texting isn't live, a
// Checkbox field and a NativeSelect. It reads its own state (setup_load_ai_texting, contract v2 from the two way texting
// session); the wizard's Save and continue saves it (setup_save_ai_texting), only when something changed. A failed read
// never blocks the step: the card says so and offers Try again.
import { useEffect, useRef, useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Field, FieldDescription, FieldGroup, FieldLabel } from "@/components/ui/field";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Skeleton } from "@/components/ui/skeleton";
import { Switch } from "@/components/ui/switch";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { callOwnerFunction } from "./api";
import { MAX_REPLIES, blockedLine, canSwitchOn, canUseSwitch, draftFrom, textingTag, waitingFor } from "./aiTexting.js";

const TITLE = "Two way AI texting";

export function AiTextingCard({ businessId, planName, draft, onLoaded, onChange, refused }) {
  const [state, setState] = useState({ status: "loading", info: null });
  const [tries, setTries] = useState(0);
  const onLoadedRef = useRef(onLoaded);
  useEffect(() => { onLoadedRef.current = onLoaded; }, [onLoaded]);
  useEffect(() => {
    if (!businessId) return undefined;
    let live = true;
    setState({ status: "loading", info: null });
    callOwnerFunction("setup_load_ai_texting", { businessId }).then(
      (info) => { if (live) { setState({ status: "ready", info }); onLoadedRef.current?.(info); } },
      () => { if (live) { setState({ status: "error", info: null }); onLoadedRef.current?.(null); } });
    return () => { live = false; };
  }, [businessId, tries]);

  if (state.status === "loading") {
    return (
      <Card aria-busy="true" aria-label={`Loading ${TITLE}`}>
        <CardHeader><Skeleton className="tw:h-5 tw:w-48" /><Skeleton className="tw:h-4 tw:w-80 tw:max-w-full" /></CardHeader>
      </Card>
    );
  }
  if (state.status === "error") {
    return (
      <Card>
        <CardHeader>
          <CardTitle><h3 className="tw:m-0 tw:text-base tw:font-semibold">{TITLE}</h3></CardTitle>
          <CardDescription>We couldn't read this business's texting settings, so nothing about them is saved with this step.</CardDescription>
          <CardAction><Button type="button" variant="outline" size="sm" onClick={() => setTries((t) => t + 1)}>Try again</Button></CardAction>
        </CardHeader>
      </Card>
    );
  }

  const info = state.info;
  const value = draft ?? draftFrom(info);
  const usable = canSwitchOn(info);
  const tag = textingTag(info, planName);
  const blocked = blockedLine(info, planName);
  const waiting = info.regulated ? null : waitingFor(info);
  const set = (patch) => onChange?.({ ...value, ...patch });
  return (
    <Card aria-label={TITLE}>
      <CardHeader>
        <CardTitle className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
          <h3 className="tw:m-0 tw:text-base tw:font-semibold">{TITLE}</h3>
          {tag && <StatusBadge tone={tag.tone}>{tag.text}</StatusBadge>}
          {waiting && <StatusBadge tone="neutral">Not live yet</StatusBadge>}
          {refused && <StatusBadge tone="danger">Needs attention</StatusBadge>}
        </CardTitle>
        <CardDescription>When a customer texts back, the AI receptionist answers with the same rules it uses on calls.</CardDescription>
        <CardAction>
          {/* on only when it can be; an existing on can always be switched off (CodeAnt on #846) */}
          <Switch checked={value.enabled && (usable || info.enabled === true)} disabled={!canUseSwitch(info, value)}
            onCheckedChange={(on) => set({ enabled: on && (usable || info.enabled === true) })} aria-label={TITLE} />
        </CardAction>
      </CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-4">
        {refused && <p role="alert" className="tw:m-0 tw:text-[13px] tw:text-destructive">{refused}</p>}
        {blocked && <p className="tw:m-0 tw:text-[13px] tw:text-muted-foreground">{blocked}</p>}
        {waiting && (
          <Alert className="tw:border-border tw:bg-[var(--zella-subtle)]">
            <Icon name="schedule" />
            {waiting === "live"
              ? <><AlertTitle>Off until Zella Voice texting is live</AlertTitle><AlertDescription>Nothing is sent before then. It also waits for the texting registration and the business's own number.</AlertDescription></>
              : <><AlertTitle>Waiting for texting to be ready</AlertTitle><AlertDescription>Waiting for the texting registration and the business's own number. Nothing is sent before then.</AlertDescription></>}
          </Alert>
        )}
        {(usable || info.enabled === true) && value.enabled && (
          <FieldGroup className="tw:gap-4">
            <Field orientation="horizontal">
              <Checkbox id="ai-texting-book" checked={value.bookingsByText} onCheckedChange={(v) => set({ bookingsByText: v === true })} />
              <div className="tw:flex tw:flex-col tw:gap-0.5">
                <FieldLabel htmlFor="ai-texting-book">Let the AI book, move and cancel appointments by text</FieldLabel>
                <FieldDescription>It confirms a change only after it is saved in the calendar.</FieldDescription>
              </div>
            </Field>
            <Field className="tw:max-w-[260px]">
              <FieldLabel htmlFor="ai-texting-max">Most AI replies an hour, in one conversation</FieldLabel>
              <NativeSelect id="ai-texting-max" value={String(value.maxRepliesPerHour)} onChange={(e) => set({ maxRepliesPerHour: Number(e.target.value) })}>
                {MAX_REPLIES.map((n) => <NativeSelectOption key={n} value={String(n)}>{n}</NativeSelectOption>)}
              </NativeSelect>
            </Field>
          </FieldGroup>
        )}
      </CardContent>
      <CardFooter className="tw:flex-col tw:items-start tw:gap-1 tw:border-t tw:border-border tw:text-[13px] tw:text-muted-foreground">
        <span>Always handed to the team: upset customers, complaints, sensitive topics and anything the AI isn't sure about.</span>
        <span>Replies follow the same contact hours as the business's other texts, and count toward the plan's texts.</span>
      </CardFooter>
    </Card>
  );
}
