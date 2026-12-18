// Writes src/club-keys.json: every club name and alias of tools/club-catalog/out/clubs.json folded once, so that the Worker
// does not fold about 2,000 names on a cold isolate (about 9 ms of the 10 ms CPU that Workers Free allows per invocation).
//
//   node scripts/build-club-keys.mjs          (npm run keys)   rewrite src/club-keys.json
//   node scripts/build-club-keys.mjs --check                   exit 1 when the file is not what the catalog gives
//
// Run it whenever tools/club-catalog/build.mjs has rebuilt clubs.json or src/clubs.js `fold` changed, then deploy again.
// test/club-keys.test.js fails while src/club-keys.json is stale.

import { readFileSync, writeFileSync } from "node:fs";
import { fileURLToPath, pathToFileURL } from "node:url";
import { buildClubKeys } from "../src/clubs.js";

const CATALOG = fileURLToPath(new URL("../../club-catalog/out/clubs.json", import.meta.url));
const OUTPUT = fileURLToPath(new URL("../src/club-keys.json", import.meta.url));

/** The file text for buildClubKeys output: one key per line so that a catalog change gives a readable diff. */
export function renderClubKeys(keys) {
  const lines = Object.entries(keys.exact).map(([key, ids]) => `    ${JSON.stringify(key)}: ${JSON.stringify(ids)}`);
  return `{\n  "version": ${keys.version},\n  "ids": ${JSON.stringify(keys.ids)},\n  "exact": {\n${lines.join(",\n")}\n  }\n}\n`;
}

/** The text src/club-keys.json must have for the catalog at `path`. */
export function expectedClubKeysText(path = CATALOG) {
  return renderClubKeys(buildClubKeys(JSON.parse(readFileSync(path, "utf8"))));
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const text = expectedClubKeysText();
  if (process.argv.includes("--check")) {
    let current = "";
    try {
      current = readFileSync(OUTPUT, "utf8").replace(/\r\n/g, "\n"); // git may check files out with CRLF
    } catch { /* missing: stale */ }
    if (current !== text) {
      console.error("src/club-keys.json is stale: run `npm run keys`");
      process.exit(1);
    }
    console.log("src/club-keys.json is up to date");
  } else {
    writeFileSync(OUTPUT, text);
    console.log(`wrote src/club-keys.json (${Object.keys(JSON.parse(text).exact).length} folded names)`);
  }
}
