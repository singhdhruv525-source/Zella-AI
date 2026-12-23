// The opening hours, day by day: Create Business's own hours picker (wizard/OperationsStep.jsx DayRow: a switch and
// two lists of US times a day, breaks), so a signup's hours become real opening times when it is set up (owner, 22 Dec
// 2026: "Use the day picker", D-351). The value is the wizard's shape: { mon: { closed, open, close, extra }, ... }.
import { Button } from "@/components/ui/button";
import { Icon } from "@/Icon";
import { DAYS } from "../wizard/options";
import { DayRow } from "../wizard/OperationsStep";
import { TAP } from "./SignupFrame";

export function HoursDays({ value, onChange, showErrors }) {
  const setDay = (day, h) => onChange({ ...value, [day]: h });
  const mon = value.mon;
  const copyMonday = () => onChange(Object.fromEntries(DAYS.map(([day]) => [day, day === "mon" || value[day].closed ? value[day] : { ...mon, extra: [...(mon.extra ?? [])] }])));
  return (
    <div className="zv-hours tw:grid tw:gap-2">
      <div>{DAYS.map(([day, label]) => <DayRow key={day} label={label} h={value[day]} showErrors={showErrors} onChange={(h) => setDay(day, h)} />)}</div>
      <Button type="button" variant="outline" className={`${TAP} tw:w-fit`} onClick={copyMonday}
        disabled={mon.closed || !mon.open || !mon.close}><Icon name="content_copy" size="sm" />Copy Monday's hours to every open day</Button>
    </div>
  );
}
