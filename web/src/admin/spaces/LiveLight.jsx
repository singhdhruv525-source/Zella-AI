// The live light: a coral dot that gently glows while a business is live (still under reduced motion). It always comes
// with its word, so the status never rests on colour alone (UX-14).
export default function LiveLight({ live, label }) {
  return (
    <span className={`sp-live${live ? " is-live" : ""}`}>
      <span className="sp-live-dot" aria-hidden="true" />
      <span className="sp-live-word">{label ?? (live ? "Live" : "Not live")}</span>
    </span>
  );
}
