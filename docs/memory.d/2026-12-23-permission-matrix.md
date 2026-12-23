# 23 Dec 2026: the database follows the role table for managers

- The approved table (ARCHITECTURE §27) lets a manager only read settings, but the functions behind them used `zella_can_manage`, which includes
  managers. `sql/zella_permission_matrix.sql` (built, **not applied**) moves 31 functions to owner and Admin, and seven reports from every
  member to owner, Admin and manager. The screens match: read only with one line, and integrations, lead sources and website forms hidden.
- **Lesson:** `zella_can_manage` is for daily work. A setting uses `zella_can_change_settings`. Place each new function in
  `tests/permission_matrix/writes.txt`; the suite fails until it is there.
- The audit thought `payments.amount` and `plans.price_monthly` / `price_yearly` were unused (R3-2). They are not: §17 says who still reads them.
