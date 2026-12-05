## What

Carries work that is already merged into `claude/timezones-reminders` (through its stacked PRs) onto `main`. The PR for this branch merged into its parent before its last child PRs merged into it, so those commits never reached `main`.

## Why

The owner asked for every PR to be merged (4 Dec 2026) and will run a CodeRabbit deep scan of `main` afterwards.

## Production impact

None. Merging changes no database, edge function, workflow or live switch; migrations stay built, not applied.

## Rollback

Revert the merge commit.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
