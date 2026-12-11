# Rain map trigger (Cloudflare Worker)

Starts the "Rain map data" GitHub workflow every hour (minute 35), because GitHub's scheduler has never fired in this
repository. It has no web address and sees no user data: one request to GitHub per run.

## Setup (you: needs your GitHub and Cloudflare accounts)
1. **GitHub token**: github.com › Settings › Developer settings › Personal access tokens › Fine-grained tokens ›
   Generate new token.
   - Repository access: *Only select repositories* → `onurercan88/pofuduk`.
   - Permissions › Repository permissions › **Actions: Read and write**. Nothing else.
   - Expiration: up to a year. Note the date: the map stops updating when the token expires.
2. **Deploy**, in this folder (`npx wrangler@4 login` first if asked):
   ```powershell
   npx wrangler@4 deploy
   ```
3. **Store the token** in Cloudflare (paste it at the prompt; it is written to no file):
   ```powershell
   npx wrangler@4 secret put GITHUB_TOKEN
   ```
4. **Check**: after the next :35 (a new cron can take up to 15 minutes to start), GitHub › Actions › *Rain map data*
   shows a new run. Errors: Cloudflare dashboard › Workers › `pofuduk-rain-map-trigger` › Logs.

Tests: `npm test` (Node 18+, no accounts needed).
