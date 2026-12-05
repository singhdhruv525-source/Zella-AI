## What changed

The owner asked to recheck CodeAnt #342 against "fix it". `.ic-apply` (the "How changes apply" box on the industry configuration page) copied the shared info banner rule in `styles/components.css`, declaration for declaration. It now joins that rule's selector list, and `IndustryConfiguration.css` keeps only the box's contents: the icon, the bold lead, the paragraphs and the disclosure (ARC-7, UX-15).

Addresses #342

## No visual change, and how that was checked

I kept the earlier worry in mind: moving the rule changes where its declarations sit in the stylesheet order. So I compared the result in a real browser:
- The app was built (`npm run build`) on main and on this branch. Each built stylesheet was loaded in headless Chrome, under the page's real wrappers from `OwnerDashboard.jsx` and `IndustryConfiguration.jsx`: `owner-app` > `owner-main` > `owner-content` > `owner-page ic-page` > `ic-layout` > `ic-editor`. Inside them was the box's real markup.
- States: 360 px (with `html.pn-phone`) and 1280 px, light and dark, with the disclosure closed and open, and reduced motion so the entrance animation doesn't move boxes.
- **Every computed property (609 to 617 per element) of all 8 elements, plus their size and position, is identical before and after: 0 differences, in each of two runs.** Two runs of main against itself also gave 0 differences, so the check is stable.
- Screenshots at 360 and 1280, light and dark, deviceScaleFactor 2, are byte-identical before and after.
- `npm run lint`: passes with 278 warnings, the same as main. `npm run build`: passes.

These screenshots are of the box under its real wrappers with the app's built stylesheet, not of the live page. The page itself needs a signed-in admin and industry data, which this server doesn't have.

## Production impact and rollback

Web app CSS only. No visual change. Nothing is deployed by this PR. To roll back, revert this commit.

Rules: ARC-7, UX-1, UX-13, UX-15, UX-16, QA-2.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
