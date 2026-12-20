// One label-left row from the shadcn UI Kit (its Form Layouts: Field, FieldContent, FieldLabel, FieldDescription), for
// the Create a business steps rebuilt to the approved mock-ups (owner, 14 Dec 2026). The name and hint on the left,
// the control on the right; on phones they stack (CreateBusinessWizard.css, [data-slot="wiz-row"]). Unless bare, the
// first child is the control: it gets an id the label points at. bare: the row holds several controls, each with its
// own accessible name. full: the control takes the whole width under the name (the voice carousel).
// Its own file: fields.jsx is loaded without the "@/" alias by tests that render other steps.
import { Children, cloneElement, isValidElement, useId } from "react";
import { Field, FieldContent, FieldDescription, FieldLabel, FieldTitle } from "@/components/ui/field";

export function KitField({ label, required, hint, children, full, bare, labelId }) {
  const own = useId();
  const list = Children.toArray(children);
  const first = !bare && isValidElement(list[0]) ? list[0] : null;
  const controlId = first ? (first.props.id ?? own) : null;
  const kids = first ? [cloneElement(first, { id: controlId }), ...list.slice(1)] : list;
  const name = <>{label}{required ? " *" : ""}</>;
  return (
    <Field data-slot="wiz-row" data-full={full ? "true" : undefined}>
      <FieldContent className="tw:gap-0.5">
        {controlId ? <FieldLabel htmlFor={controlId} id={labelId}>{name}</FieldLabel> : <FieldTitle id={labelId}>{name}</FieldTitle>}
        {hint && <FieldDescription>{hint}</FieldDescription>}
      </FieldContent>
      <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-2">{kids}</div>
    </Field>
  );
}
