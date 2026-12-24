# A business never sees who at Zella Voice it was (D-363)

1. Deploy the web app first. The Automations page then asks `zella_automation_history`, and reads the table as before until step 2.
   The page live before it would say its history couldn't load once step 2 is applied.
2. With the owner's approval, apply `sql/zella_support_identity_hidden.sql`. It needs nothing else that is pending.
3. Check as a business owner: Settings, Audit history shows "Zella Voice" on support access; Automations, a card's Audit trail opens.
4. To undo: `sql/rollback/zella_support_identity_hidden_rollback.sql` first, and only then an earlier web build.
