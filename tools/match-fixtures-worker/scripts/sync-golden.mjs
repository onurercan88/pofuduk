// Keeps the Android copy of the golden /next answers equal to test/golden/*.json (the contract the Swift and Kotlin decoders are
// tested against; see test/e2e.test.js and README.md).
//
//   node scripts/sync-golden.mjs                       (npm run golden:sync)   copy test/golden/*.json to the Android repo
//   node scripts/sync-golden.mjs --check               (npm run golden:check)  exit 1 and list every difference, change nothing
//   node scripts/sync-golden.mjs --android <path>      the Android repository (default C:/Source/PofudukAndroid)
//
// The copy lives in <android>/core/src/test/resources/matchday/golden/. Sync also removes *.json files there that no longer
// exist in test/golden. Exit codes: 0 in sync (or synced), 1 differences found by --check, 2 bad arguments or a missing folder.
// Line ends (LF or CRLF) do not count as a difference: git may check the files out either way.

import { copyFileSync, existsSync, mkdirSync, readdirSync, readFileSync, statSync, unlinkSync } from "node:fs";
import { join, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

export const DEFAULT_ANDROID = "C:/Source/PofudukAndroid";
export const SOURCE_DIR = fileURLToPath(new URL("../test/golden/", import.meta.url));
/** Where the Android core module keeps its copy, relative to the Android repository root. */
export const ANDROID_GOLDEN_PATH = "core/src/test/resources/matchday/golden";

const isFolder = (path) => existsSync(path) && statSync(path).isDirectory();

/** The Android folder that holds the copy. */
export const androidGoldenDir = (androidRoot) => join(androidRoot, ...ANDROID_GOLDEN_PATH.split("/"));

/** True when `androidRoot` looks like the Android repository (its core module's source folder exists). */
export const isAndroidRepo = (androidRoot) => isFolder(join(androidRoot, "core", "src"));

const jsonFiles = (dir) => (isFolder(dir) ? readdirSync(dir).filter((name) => name.endsWith(".json")).sort() : []);
const text = (path) => readFileSync(path, "utf8").replace(/\r\n/g, "\n");

/**
 * Compares two folders of golden files by name and content (ignoring CRLF).
 * missing: only in `sourceDir`; extra: only in `targetDir`; different: in both with other content. All sorted.
 */
export function compareGolden(sourceDir, targetDir) {
  const source = jsonFiles(sourceDir);
  const target = jsonFiles(targetDir);
  return {
    missing: source.filter((name) => !target.includes(name)),
    extra: target.filter((name) => !source.includes(name)),
    different: source.filter((name) => target.includes(name) && text(join(sourceDir, name)) !== text(join(targetDir, name))),
  };
}

export const isInSync = (diff) => diff.missing.length === 0 && diff.extra.length === 0 && diff.different.length === 0;

/** Copies every file of `sourceDir` to `targetDir` (created if needed) and removes the *.json files there that are not in `sourceDir`. */
export function syncGolden(sourceDir, targetDir) {
  mkdirSync(targetDir, { recursive: true });
  const source = jsonFiles(sourceDir);
  const removed = jsonFiles(targetDir).filter((name) => !source.includes(name));
  for (const name of removed) unlinkSync(join(targetDir, name));
  for (const name of source) copyFileSync(join(sourceDir, name), join(targetDir, name));
  return { copied: source, removed };
}

/** Reads `--check` and `--android <path>`; throws Error on anything else. */
export function parseArgs(argv) {
  const options = { check: false, android: DEFAULT_ANDROID };
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    if (arg === "--check") options.check = true;
    else if (arg === "--android") {
      const value = argv[i + 1];
      if (!value || value.startsWith("--")) throw new Error("--android needs a path");
      options.android = value;
      i += 1;
    } else throw new Error(`unknown argument: ${arg}`);
  }
  return options;
}

/** The whole command; returns the exit code. `out` and `err` take one line each. */
export function run(argv, { sourceDir = SOURCE_DIR, out = console.log, err = console.error } = {}) {
  let options;
  try {
    options = parseArgs(argv);
  } catch (error) {
    err(`${error.message}\nusage: node scripts/sync-golden.mjs [--check] [--android <path>]`);
    return 2;
  }
  const android = resolve(options.android);
  const target = androidGoldenDir(android);
  if (jsonFiles(sourceDir).length === 0) {
    err(`no golden files in ${sourceDir}`);
    return 2;
  }
  if (!isAndroidRepo(android)) {
    err(`${android} is not the Android repository (no core/src folder); pass --android <path>`);
    return 2;
  }
  if (!options.check) {
    const { copied, removed } = syncGolden(sourceDir, target);
    out(`copied ${copied.length} file(s) to ${target}${removed.length ? `, removed ${removed.join(", ")}` : ""}`);
    return 0;
  }
  const diff = compareGolden(sourceDir, target);
  if (isInSync(diff)) {
    out(`golden files are in sync with ${target}`);
    return 0;
  }
  const lines = [
    ...diff.missing.map((name) => `  missing in Android: ${name}`),
    ...diff.different.map((name) => `  differs:            ${name}`),
    ...diff.extra.map((name) => `  only in Android:    ${name}`),
  ];
  err(`golden files differ from ${target}:\n${lines.join("\n")}\nrun: npm run golden:sync`);
  return 1;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  process.exitCode = run(process.argv.slice(2));
}
