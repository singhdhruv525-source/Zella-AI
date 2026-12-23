# The web CRM block for Core goes on the server when the app ships (20 Dec 2026, D-316)

- **The finding:** CodeAnt rated #774 medium risk, because the server doesn't refuse Core members who reach the shared CRM functions directly.
- **The owner's first answer:** "Block on server".
- **The problem:** the web CRM and the Zella Voice app use the same tables, functions and sign-in, and nothing tells them apart (D-307). So a server block today would also block Core's app, which is all Core gets.
- **The owner's answer once told:** "Block when app ships".
- **What ships now:** #774 as built. The server decides (`zella_web_crm`), and the web client refuses Core. The docs say the server doesn't enforce it yet.
- **What comes with the app's first pull request:** the real server block. The app proves it is the app (App Attest, Play Integrity), and every other client needs the `web_crm` capability.
- **D-78 is decided (D-315 point 4):** on a downgrade to Core, the web CRM closes at the next page load. What the business is told before then is still open.
