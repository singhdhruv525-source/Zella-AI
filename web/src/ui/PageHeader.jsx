// The approved CRM page heading (PageHead, BusinessShared.jsx): the menu group as the crumb, the title in the
// industry's words, one line on what the page is for, and the page's actions.
import { PageHead } from "../BusinessShared";

export function PageHeader({ eyebrow, title, description, actions }) {
  return <PageHead crumb={eyebrow} title={title} sub={description}>{actions}</PageHead>;
}
