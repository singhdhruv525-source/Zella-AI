// An industry's picture (admin redesign "industry spaces"): a flat scene of its trade in its own colours, on its tint.
// Decorative (aria-hidden); the industry's name is always written next to it. An unknown picture key draws "generic".
import { displayIdentity } from "./identity.js";

// each scene is drawn in a 120 x 80 box at the right of the panel; d = deep, k = ink, w = white
const SCENES = {
  salon: (d, k) => <><ellipse cx="78" cy="38" rx="16" ry="21" fill="#fff" stroke={k} strokeWidth="3" /><rect x="66" y="62" width="24" height="5" rx="2.5" fill={k} /><g stroke={k} strokeWidth="3" strokeLinecap="round" fill="none"><circle cx="100" cy="58" r="4.5" /><circle cx="110" cy="58" r="4.5" /><path d="M102 54l12-20M108 54L96 34" /></g><circle cx="105" cy="44" r="2" fill={d} /></>,
  spa: (d, k) => <><path d="M90 60c-14 0-22-10-22-22 10 0 18 6 22 14 4-8 12-14 22-14 0 12-8 22-22 22z" fill={d} /><path d="M90 60c-4-10-4-22 0-30 4 8 4 20 0 30z" fill="#fff" stroke={k} strokeWidth="2.5" /><circle cx="70" cy="22" r="4" fill="#fff" /></>,
  dental: (d, k) => <><path d="M76 20c-8 0-11 8-9 15l5 24c1 3 4 3 5 0l3-11h12l3 11c1 3 4 3 5 0l5-24c2-7-1-15-9-15-5 0-7 3-11 3s-6-3-9-3z" fill="#fff" stroke={k} strokeWidth="3" /><path d="M74 30c2-4 6-5 9-4" stroke={d} strokeWidth="3" fill="none" strokeLinecap="round" /><circle cx="108" cy="22" r="3.5" fill="#fff" /></>,
  health: (d, k) => <><circle cx="88" cy="42" r="24" fill="#fff" /><path d="M82 28h12v8h8v12h-8v8H82v-8h-8V36h8z" fill={d} stroke={k} strokeWidth="2.5" strokeLinejoin="round" /></>,
  plumbing: (d, k) => <><path d="M56 30h30v16h26v20" fill="none" stroke={k} strokeWidth="9" strokeLinecap="round" strokeLinejoin="round" /><path d="M56 30h30v16h26v20" fill="none" stroke="#fff" strokeWidth="4" strokeLinecap="round" strokeLinejoin="round" /><path d="M112 70c-3 5-3 8 0 9s3-4 0-9z" fill={d} /><rect x="80" y="24" width="12" height="12" rx="3" fill={d} /></>,
  electrical: (d, k) => <><circle cx="88" cy="40" r="24" fill="#fff" /><path d="M92 18 74 44h12l-4 20 20-28H90z" fill={d} stroke={k} strokeWidth="2.5" strokeLinejoin="round" /></>,
  hvac: (d, k) => <><rect x="62" y="22" width="50" height="40" rx="8" fill="#fff" stroke={k} strokeWidth="3" /><circle cx="87" cy="42" r="12" fill="none" stroke={d} strokeWidth="4" /><path d="M87 32v20M77 42h20M80 35l14 14M94 35 80 49" stroke={k} strokeWidth="2" /></>,
  cleaning: (d, k) => <><path d="M80 18h14l-2 10h-10z" fill={k} /><rect x="76" y="28" width="22" height="36" rx="6" fill="#fff" stroke={k} strokeWidth="3" /><rect x="80" y="40" width="14" height="10" rx="2" fill={d} /><circle cx="106" cy="26" r="4" fill="#fff" /><circle cx="112" cy="36" r="2.5" fill="#fff" /></>,
  home: (d, k) => <><path d="M64 44 88 24l24 20v22H64z" fill="#fff" stroke={k} strokeWidth="3" strokeLinejoin="round" /><rect x="82" y="50" width="12" height="16" rx="2" fill={d} /><rect x="70" y="46" width="8" height="8" rx="1.5" fill={d} /></>,
  landscaping: (d, k) => <><circle cx="84" cy="34" r="16" fill={d} /><circle cx="100" cy="42" r="12" fill={d} opacity=".8" /><rect x="86" y="44" width="5" height="22" rx="2" fill={k} /><path d="M60 68h60" stroke={k} strokeWidth="3" strokeLinecap="round" /></>,
  pest: (d, k) => <><circle cx="88" cy="42" r="24" fill="#fff" /><ellipse cx="88" cy="46" rx="9" ry="12" fill={d} stroke={k} strokeWidth="2.5" /><circle cx="88" cy="31" r="5" fill={k} /><path d="M79 42h-8M97 42h8M80 52h-8M96 52h8M84 28l-4-6M92 28l4-6" stroke={k} strokeWidth="2.5" strokeLinecap="round" /><path d="M70 22l36 40" stroke={k} strokeWidth="3" strokeLinecap="round" opacity=".6" /></>,
  vet: (d, k) => <><circle cx="88" cy="40" r="26" fill="#fff" opacity=".75" /><g fill={k}><ellipse cx="78" cy="30" rx="5" ry="6.5" /><ellipse cx="98" cy="30" rx="5" ry="6.5" /><ellipse cx="70" cy="42" rx="4.5" ry="5.5" /><ellipse cx="106" cy="42" rx="4.5" ry="5.5" /><path d="M88 40c8 0 14 8 14 14 0 6-4 8-8 7s-4-2-6-2-3 1-6 2-8-1-8-7c0-6 6-14 14-14z" /></g></>,
  fitness: (d, k) => <><rect x="60" y="38" width="56" height="7" rx="3.5" fill={k} /><rect x="64" y="26" width="10" height="30" rx="4" fill="#fff" stroke={k} strokeWidth="2.5" /><rect x="102" y="26" width="10" height="30" rx="4" fill="#fff" stroke={k} strokeWidth="2.5" /><rect x="58" y="31" width="6" height="20" rx="3" fill={d} /><rect x="112" y="31" width="6" height="20" rx="3" fill={d} /></>,
  legal: (d, k) => <><path d="M88 18v44M70 28h36" stroke={k} strokeWidth="3.5" strokeLinecap="round" /><path d="M64 46l6-16 6 16a6 6 0 0 1-12 0zM100 46l6-16 6 16a6 6 0 0 1-12 0z" fill="#fff" stroke={k} strokeWidth="2.5" /><rect x="78" y="62" width="20" height="5" rx="2.5" fill={d} /></>,
  finance: (d, k) => <><rect x="66" y="48" width="10" height="18" rx="2" fill={d} /><rect x="82" y="36" width="10" height="30" rx="2" fill={d} /><rect x="98" y="24" width="10" height="42" rx="2" fill="#fff" stroke={k} strokeWidth="2.5" /><path d="M64 34l16-10 12 6 18-14" stroke={k} strokeWidth="3" fill="none" strokeLinecap="round" strokeLinejoin="round" /></>,
  insurance: (d, k) => <><path d="M88 18l22 8v14c0 14-10 22-22 26-12-4-22-12-22-26V26z" fill="#fff" stroke={k} strokeWidth="3" strokeLinejoin="round" /><path d="M78 42l7 7 13-14" stroke={d} strokeWidth="4" fill="none" strokeLinecap="round" strokeLinejoin="round" /></>,
  realestate: (d, k) => <><path d="M60 46 80 30l20 16v20H60z" fill="#fff" stroke={k} strokeWidth="3" strokeLinejoin="round" /><rect x="104" y="22" width="4" height="44" fill={k} /><rect x="104" y="22" width="18" height="12" rx="2" fill={d} /><rect x="74" y="50" width="12" height="16" fill={d} /></>,
  property: (d, k) => <><rect x="64" y="18" width="34" height="48" rx="3" fill="#fff" stroke={k} strokeWidth="3" /><g fill={d}><rect x="70" y="24" width="8" height="8" /><rect x="84" y="24" width="8" height="8" /><rect x="70" y="38" width="8" height="8" /><rect x="84" y="38" width="8" height="8" /></g><rect x="76" y="52" width="10" height="14" fill={k} /><circle cx="108" cy="30" r="6" fill="none" stroke={k} strokeWidth="3" /><path d="M108 36v18M108 46h6M108 52h4" stroke={k} strokeWidth="3" strokeLinecap="round" /></>,
  restaurant: (d, k) => <><circle cx="88" cy="44" r="20" fill="#fff" stroke={k} strokeWidth="3" /><circle cx="88" cy="44" r="12" fill={d} /><path d="M62 24v16M58 24v8a4 4 0 0 0 8 0v-8M62 40v26M114 24c-5 2-6 10-6 16h6v26" stroke={k} strokeWidth="3" fill="none" strokeLinecap="round" /></>,
  hospitality: (d, k) => <><path d="M64 56a24 24 0 0 1 48 0z" fill="#fff" stroke={k} strokeWidth="3" /><rect x="60" y="56" width="56" height="6" rx="3" fill={k} /><circle cx="88" cy="30" r="3.5" fill={k} /><path d="M80 44c4-4 12-4 16 0" stroke={d} strokeWidth="3" fill="none" strokeLinecap="round" /></>,
  travel: (d, k) => <><circle cx="88" cy="42" r="24" fill="#fff" /><path d="M66 46l44-16-10 12 6 14-10-6-12 6 4-10z" fill={d} stroke={k} strokeWidth="2.5" strokeLinejoin="round" /></>,
  auto: (d, k) => <><path d="M62 50l6-14c2-4 5-6 9-6h22c4 0 7 2 9 6l6 14v10H62z" fill="#fff" stroke={k} strokeWidth="3" strokeLinejoin="round" /><path d="M72 40h32" stroke={d} strokeWidth="5" strokeLinecap="round" /><circle cx="74" cy="60" r="6" fill={k} /><circle cx="102" cy="60" r="6" fill={k} /></>,
  education: (d, k) => <><path d="M60 34l28-12 28 12-28 12z" fill={k} /><path d="M72 40v12c0 4 8 8 16 8s16-4 16-8V40l-16 7z" fill="#fff" stroke={k} strokeWidth="2.5" /><path d="M112 36v16" stroke={d} strokeWidth="3" strokeLinecap="round" /><circle cx="112" cy="54" r="3" fill={d} /></>,
  childcare: (d, k) => <><rect x="66" y="40" width="18" height="18" rx="3" fill={d} /><rect x="88" y="40" width="18" height="18" rx="3" fill="#fff" stroke={k} strokeWidth="2.5" /><rect x="77" y="22" width="18" height="18" rx="3" fill="#fff" stroke={k} strokeWidth="2.5" /><path d="M82 30h8M86 26v8" stroke={k} strokeWidth="2.5" strokeLinecap="round" /></>,
  photo: (d, k) => <><rect x="62" y="28" width="52" height="34" rx="6" fill="#fff" stroke={k} strokeWidth="3" /><rect x="76" y="22" width="16" height="8" rx="2" fill={k} /><circle cx="88" cy="45" r="10" fill={d} stroke={k} strokeWidth="2.5" /><circle cx="106" cy="36" r="2.5" fill={k} /></>,
  retail: (d, k) => <><path d="M68 32h40l-4 32H72z" fill="#fff" stroke={k} strokeWidth="3" strokeLinejoin="round" /><path d="M80 32v-4a8 8 0 0 1 16 0v4" stroke={k} strokeWidth="3" fill="none" /><rect x="78" y="44" width="20" height="6" rx="3" fill={d} /></>,
  professional: (d, k) => <><rect x="64" y="32" width="48" height="32" rx="5" fill="#fff" stroke={k} strokeWidth="3" /><path d="M80 32v-5a3 3 0 0 1 3-3h10a3 3 0 0 1 3 3v5" stroke={k} strokeWidth="3" fill="none" /><rect x="64" y="44" width="48" height="5" fill={d} /></>,
  generic: (d, k) => <><circle cx="80" cy="40" r="16" fill="#fff" /><rect x="90" y="30" width="24" height="24" rx="6" fill={d} /><path d="M66 64h50" stroke={k} strokeWidth="3" strokeLinecap="round" /></>,
};

export default function IndustryArt({ identity, className }) {
  const { tint, deep, ink, art } = displayIdentity({ identity });
  const draw = SCENES[art] ?? SCENES.generic;
  return (
    <svg className={className} viewBox="0 0 120 80" preserveAspectRatio="xMaxYMid slice" aria-hidden="true" focusable="false">
      <rect width="120" height="80" fill={tint} />
      <circle cx="104" cy="6" r="34" fill="#fff" opacity=".35" />
      <circle cx="66" cy="86" r="28" fill={deep} opacity=".18" />
      {draw(deep, ink)}
    </svg>
  );
}
