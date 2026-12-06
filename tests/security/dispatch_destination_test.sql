-- An outgoing text or email goes only to the verified customer of the same business, or to an active member of it
-- (TEN-3, TEN-5, TEN-13, TEN-15; tenant isolation finding F-05). Opt-out still wins (NN-8). Run on an isolated
-- database with sql/zella_dispatch_destination.sql applied (tests/security/run.sh). The cases live in one place:
\ir ../dispatch_destination/cases.sql
