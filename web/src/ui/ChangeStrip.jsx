// Today's "what changed" strip: a short row of things that happened since the last look, each one opening its item.
import { Icon } from "../Icon";

export function ChangeStrip({ items }) {
  if (!items?.length) return null;
  return (
    <ul className="zb-strip" aria-label="What changed">
      {items.map((it) => (
        <li key={it.id}>
          <button type="button" className="zb-strip-item" onClick={it.onOpen}>
            <Icon name={it.icon} />
            <span><strong>{it.count}</strong> {it.label}</span>
          </button>
        </li>
      ))}
    </ul>
  );
}
