import { humanize } from "../copy/labels";

// The admin pages' status pill (op-pill styles in OwnerPages.css).
export function Pill({ tone = "neutral", children }) {
  // Sentence case for plain status words ("past_due" -> "Past due"); anything else is shown as given.
  const text = typeof children === "string" ? humanize(children) : children;
  return <span className={`op-pill op-pill-${tone}`}>{text}</span>;
}
