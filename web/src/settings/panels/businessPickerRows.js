// One business picker option. With onlyAvailable (an action the database refuses for a paused or canceled business,
// such as assigning a number: BUSINESS_NOT_AVAILABLE, BUSINESS_CLOSED), such a business is listed with its status and
// can't be chosen (CodeAnt round 4 on #607). Otherwise every business is listed and can be chosen.
export function pickerOption(b, onlyAvailable) {
  const status = !onlyAvailable ? null : b.cancelled_at ? "Canceled" : b.suspended_at ? "Paused" : null;
  return { label: status ? `${b.name} (${status})` : b.name, disabled: Boolean(status) };
}
