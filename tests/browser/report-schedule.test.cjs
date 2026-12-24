const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const crm = path.join(__dirname, '../../web/src/settings/crm');
const hub = fs.readFileSync(path.join(crm, 'SettingsHub.jsx'), 'utf8'), tab = fs.readFileSync(path.join(crm, 'NotificationsTab.jsx'), 'utf8');
// The daily report is on Settings, Notifications (D-385). Only a role that has the tab reads the schedule, and a tab belongs to one business: another one starts it again,
// so a schedule never stays in the form of the business opened before it.
test('only owners, admins and managers have the tab that reads the schedule', async () => {
  const { placeOf, tabsFor } = await import(path.join(crm, 'settingsModel.js'));
  const pages = [{ key: 'me', items: [{ key: 'profile', render: () => null }] }];
  for (const role of ['owner', 'admin', 'manager']) assert.ok(tabsFor(role).some(([k]) => k === 'notifications'), role);
  for (const role of ['staff', 'viewer', undefined]) assert.equal(placeOf(role, pages, 'notifications').tab, undefined, String(role));
});
test('another business, or another tab, starts the form again and reads its own schedule', () => {
  assert.match(hub, /<Body key=\{`\$\{w\.id\}:\$\{at\.tab\}`\} ctx=\{ctx\} \/>/);
  assert.match(tab, /ask\("zella_report_schedules", \{ p_business_id: id \}\), \[id\]\)/);
  assert.match(tab, /ask\("zella_set_report_schedule", \{ p_business_id: ctx\.w\.id, p_kind: "daily_summary"/);
});
