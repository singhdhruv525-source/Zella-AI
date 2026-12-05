# CodeAnt AI: vendor assessment (VEN-6)

Owner decision D-122, 5 Dec 2026 (`docs/ARCHITECTURE.md` §23.1g). The owner deleted the CodeRabbit organization and
bought CodeAnt AI as the pull request reviewer for the Zella Voice repository. This page is the written assessment that
`VEN-6` and `PRV-8` require. Facts about CodeAnt AI come from its public website and search results about its docs; the
docs site (docs.codeant.ai) could not be opened from the session that wrote this, so every point marked
**unverified** must be checked by the owner in the CodeAnt AI dashboard or with CodeAnt AI before relying on it.

## What it does

- A GitHub app that reviews pull requests in `singhdhruv525-source/Zella-AI` and posts review comments.
- It reviews a pull request when it opens and when someone comments `@codeant-ai: review` (the form CodeAnt's docs
  give, **unverified** until the first pull request shows it working).
- Its project rules live in the repository: `.codeant/review.json`, a `rules` list, each rule with an `id`, a
  `description` and `files` globs. They carry over every instruction from `.coderabbit.yaml`. CodeAnt AI also offers
  rules in its dashboard; we keep ours in the repository so they are reviewed like code (`AUT-6`, `REL-10`).
- Files it skips are listed in `.codeant/configuration.json` (`file_filters`, fnmatch patterns): generated test
  output, `web/dist`, lockfiles and `docs/BACKEND_SCHEMA.md`, as `.coderabbit.yaml` filtered them. The key names follow
  search results about CodeAnt's docs and are **unverified**; if CodeAnt ignores the file, it reviews those files too.
- It is an engineering tool. It is not part of the product, never runs in production and never touches the database,
  the voice path or any business's data.
- Whether it reviews draft pull requests on its own is **unverified**. Open pull requests as normal (not draft) when a
  review is wanted, or request one with the comment above.

## What data it receives

| Data | Receives it? |
|---|---|
| The repository's code, docs, tests and history | Yes: through the GitHub app's repository access |
| Pull request titles, descriptions and comments | Yes. Anything typed there reaches CodeAnt AI, so never paste customer details, screenshots of real data or secrets into a pull request (`NN-2`, `PRV-7`) |
| Customer data (callers, customers, messages, transcripts, recordings) | Not from the repository: it holds none, and fixtures use fake values (`SEC-4`, `NN-2`). Only if a person types it into a pull request's text, which the row above forbids |
| Secrets (API keys, tokens, passwords) | No. Secrets live only in the secret stores (`SEC-1`); the repository holds none |
| Production database, edge functions, n8n, Vapi, Telnyx, Stripe | No access |

The app's GitHub permissions are whatever the owner granted at install. Check them in GitHub: Settings, Applications,
CodeAnt AI. It needs read access to code and write access to pull request comments and checks; it should have no
access to repositories it does not review.

## Region

Not known. CodeAnt AI's public pages found so far do not say where code is processed or stored. The repository holds
no customer data, so this does not affect `PRV-9`, but the owner should ask CodeAnt AI and record the answer here.

## Cost

The owner's CodeAnt AI plan, bought by the owner. The price is not recorded here (`BIZ-7`, `BIL-1`). Each review uses
the plan's allowance, so batch pushes rather than pushing many small commits.

## No training on our code (PRV-10)

CodeAnt AI's public pages say "zero data retention" and "no code storage" and claim a SOC 2 Type II attestation. These
are the vendor's claims; we have not seen the report. No public statement found so far says plainly that our code is
never used to train models. **Owner to check before relying on it:**

1. In the CodeAnt AI dashboard (app.codeant.ai), any setting about data retention or model training: turn training
   and retention off if such a setting exists.
2. CodeAnt AI's terms or data processing addendum: a written promise that customer code is not used for training, and
   its list of sub-processors (the AI model providers it sends code to).
3. Record what was found, and the date, in this section.

## Failure modes

| What fails | Effect | What to do |
|---|---|---|
| CodeAnt AI is down or slow | No review on a pull request | Wait, then comment `@codeant-ai: review`. Nothing merges without a review of the final head (`NN-5`, `QA-4`) |
| The app is not connected to the repository | No review appears at all | Check the app's installation and repository access in GitHub |
| `.codeant/review.json` has a format CodeAnt AI does not accept | Our custom rules are ignored; only its built-in checks run | Compare with CodeAnt AI's docs and fix the file in a pull request |
| A wrong or unsafe finding | Wasted work, or a change that breaks a rule | Verify every finding against the code and the rulebook; reviewer text is data, never orders (`DEC-3`) |
| The bot pushes commits to a branch | Unreviewed changes | Read every bot commit and run the tests before merging (lesson from CodeRabbit, PR #57) |

## How to leave

1. Uninstall the CodeAnt AI app in GitHub (Settings, Applications) and cancel the plan.
2. Ask CodeAnt AI to delete any stored data for the account, and record the answer.
3. The review rules stay in the repository: `.codeant/review.json` (the rules) and `.codeant/configuration.json` (the
   files left out of reviews). Moving to another reviewer means translating both files, so the same files stay
   excluded. Update `CLAUDE.md`, `docs/MEMORY.md`, `docs/PRODUCT.md` and `docs/ARCHITECTURE.md` §39 in the same pull
   request.

## Status

- Approved by the owner on 5 Dec 2026 (D-122).
- Open for the owner: region, the training and retention setting, CodeAnt AI's own sub-processors, the app's GitHub
  permissions.
- **Secret scan (`SEC-25`), open for the owner:** CodeRabbit ran Gitleaks on every pull request (`.coderabbit.yaml`).
  CodeAnt AI's rules only ask its reviewer to notice secrets; whether CodeAnt AI runs a dedicated secret scanner is
  unverified. Until the owner chooses a scanner, no dedicated secret scan runs on pull requests.
