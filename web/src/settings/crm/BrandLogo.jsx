// A service's mark on the Integrations tab (D-387; owner, 25 Dec 2026: "with their official logo"): its own logo, unchanged, on a white tile, or for Zella Voice's own features the
// app's icon on its tint. The files and the rules for showing them are in web/src/assets/brands/README.md; nothing is loaded from another site.
import { cn } from "@/lib/utils";
import { Icon } from "@/Icon";
import facebook from "../../assets/brands/facebook.svg";
import gmail from "../../assets/brands/gmail.svg";
import googleAds from "../../assets/brands/google-ads.svg";
import googleBusiness from "../../assets/brands/google-business-profile.svg";
import googleCalendar from "../../assets/brands/google-calendar.svg";
import hubspot from "../../assets/brands/hubspot.svg";
import instagram from "../../assets/brands/instagram.svg";
import outlook from "../../assets/brands/outlook.svg";
import shopify from "../../assets/brands/shopify.svg";
import { TINT } from "../../tasks/taskLook";

const FILE = { facebook, gmail, "google-ads": googleAds, "google-business-profile": googleBusiness, "google-calendar": googleCalendar, hubspot, instagram, outlook, shopify };

// service: { logo: [file names], icon, tint }. The name beside it says which service it is, so the picture is not read out
export function BrandLogo({ service, size = "tw:size-10" }) {
  const files = (service.logo ?? []).map((n) => FILE[n]).filter(Boolean);
  if (!files.length) return <span aria-hidden="true" className={cn("tw:flex tw:shrink-0 tw:items-center tw:justify-center tw:rounded-lg", size, TINT[service.tint] ?? TINT.info)}><Icon name={service.icon} size="sm" /></span>;
  return <span aria-hidden="true" className={cn("tw:flex tw:shrink-0 tw:items-center tw:justify-center tw:rounded-lg tw:border tw:border-border tw:bg-[var(--zella-paper)]", size)}>
    {files.length === 1 ? <img src={files[0]} alt="" className="tw:size-6 tw:object-contain" /> : <span className="tw:flex tw:gap-0.5">{files.map((src) => <img key={src} src={src} alt="" className="tw:size-4 tw:object-contain" />)}</span>}</span>;
}
