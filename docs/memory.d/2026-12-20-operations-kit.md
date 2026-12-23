# 20 Dec 2026: Operations, one page in the UI Kit

- **What changed.** Platform operations, Automations and Integrations are one page, Operations (`web/src/admin/opsKit/`),
  with four tabs: Health (`/operations`), Go live (`/operations/go-live`), Automations
  (`/operations/automations[/runs|failed|templates]`) and Integrations (`/operations/integrations`). Built from the
  owner-approved mock-up (`web/src/dev/KitOperations.jsx`). The sidebar shows one Operations item (`oneScreen`). The old
  addresses (`/automations`, `/automations/<tab>`, `/integrations`, `/operations?view=go-live`) open their tab
  (`opsLegacyTarget`); Needs you's failed automations link goes to `/operations/automations/failed`.
- **Owner's answers.** Four tabs; incidents need `support.manage`, enforced in the database; Go live in plain words with
  technical names only in a folded "For the engineer"; buttons hidden from admins without the permission (Record intent:
  `platform.configure`, Send again and automation changes: `integrations.manage`, incidents: `support.manage`).
- **No migration was needed.** Production already checks `zella_admin_can('support.manage')` in every incident function
  (open, open checked, edit, post update, show or remove on the status page, resolve); the older `is_platform_admin` rule
  was in `sql/zella_monitoring.sql`, superseded by the applied `zella_incident_updates`. `tests/incident_permissions/run.sh`
  (isolated copy of production) proves it: the six functions' md5s, a read only admin refused on each, a support admin
  allowed, an owner allowed, refusals changing nothing.
- **Kept old.** The incident dialogs still use `ui/ConfirmPopup`'s `IncidentConfirm` (it can stay open with a message);
  a follow up. Every other reason prompt is the kit `ReasonDialog` (same 3 to 300 characters and words).
- **Lesson.** A `hidden` attribute does nothing on an element with a Tailwind display class (`tw:flex`); filter the list
  instead.
