# 13 Dec 2026: the owner's plan change is built, switched off (D-290)

- **Built on `claude/owner-plan-change`, not applied, not deployed:** `sql/zella_plan_change_on_effect.sql` and
  `sql/zella_owner_plan_change.sql` with their rollbacks; the CRM page `web/src/settings/PlanChangesPanel.jsx`; the
  admin's phone dialog `web/src/business/PlanChangeDialog.jsx`; deploy steps
  `docs/admin/deploy-steps/202612131600-owner-plan-change.md`.
- **Lesson (the c1 defect):** the plan a period uses is chosen by date only (`zella_billing_plan_at`), so a plan
  version saved before it is paid takes effect anyway. Write a version only when it takes effect.
- **Open:** REQ-BIL-30's add-on credit on an upgrade is not in Stripe's preview and not built; Stripe's pending update
  window is to be read from Stripe's docs in the sandbox proofs; the mobile app needs the same Plan screen for Core and
  Nova owners (not in this repository); the shadcn kit parts named for the dialog are not on `main` (the admin's own
  Popup parts are used).
