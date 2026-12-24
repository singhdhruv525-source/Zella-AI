# The Settings page (24 Dec 2026; D-385)

- Built on `claude/crm-settings-page`, not deployed (`claude/crm-settings` is the old design of closed #748): `web/src/settings/crm/`. No database change. The old menu (`SettingsWorkspace.jsx`) and the panels the tabs replace are deleted; the registry
  in `BusinessSettings.jsx` stays, because links in emails and the calendar and mailbox sign ins use its addresses.
- **Lesson, design:** a menu item with several pages draws its own row of links on top (`PageTabs`); a page with tabs of its own needs `ownTabs` in `navConfig.js`, or it shows two rows.
- **Found on the way:** saving the profile sent every field as it was when the page opened, so it undid what somebody else had changed meanwhile; hours and services had the same fault. Fixed.
- **Found, open (for D-381):** a notification for the whole business is readable by every member, viewers included, and some name a customer.
- **Open:** templates, notification rules, usage alerts and retention can only be read. Automatic deletion of recordings and transcripts is still off (legal review), and the page says so.
