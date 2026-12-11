// Starts the "Rain map data" workflow every hour: GitHub's own scheduler has never fired in this repository.
// Nothing about the app's users passes through here. The only secret is GITHUB_TOKEN
// (`wrangler secret put`, never in a file).
const DISPATCH_URL =
  "https://api.github.com/repos/onurercan88/pofuduk/actions/workflows/rain-map.yml/dispatches";

export async function dispatch(env, send = (url, init) => fetch(url, init)) {
  if (!env.GITHUB_TOKEN) throw new Error("GITHUB_TOKEN is not set");
  const response = await send(DISPATCH_URL, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${env.GITHUB_TOKEN}`,
      Accept: "application/vnd.github+json",
      "X-GitHub-Api-Version": "2022-11-28",
      // GitHub refuses requests without one.
      "User-Agent": "pofuduk-rain-map-trigger",
    },
    body: JSON.stringify({ ref: "main" }),
  });
  // Thrown so that the run counts as failed in Cloudflare's logs. The status only.
  if (!response.ok) throw new Error(`GitHub answered ${response.status}`);
}

// No fetch handler: only the cron runs this.
export default {
  async scheduled(event, env) {
    await dispatch(env);
  },
};
