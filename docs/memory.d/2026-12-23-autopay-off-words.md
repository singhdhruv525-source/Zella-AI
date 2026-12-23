# #702 brought up to date: the Auto pay off words follow D-137, D-138 and D-218

- The branch was stacked on the payment stop series, which main has in newer versions. The merge takes main's files and keeps only
  this pull request's own change (the Payments panel's words and its read of the server's payment stop). Its base should be main now.
- The dialog keeps D-329's consent words next to the owner's wording.
- The Renew plan page (D-218) it waited for is on main; both go out together (`docs/admin/deploy-steps/202612230210-autopay-off-words.md`).
