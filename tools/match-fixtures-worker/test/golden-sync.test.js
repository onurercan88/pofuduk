// The Android repository keeps a copy of test/golden/*.json (its Kotlin decoder is tested against it). scripts/sync-golden.mjs makes
// and checks that copy. These tests cover the script in temp folders, and (when the Android repository is next to this one on
// disk) that the real copy is in sync: a golden file changed here without `npm run golden:sync` fails this suite.

import test from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import {
  ANDROID_GOLDEN_PATH,
  DEFAULT_ANDROID,
  SOURCE_DIR,
  androidGoldenDir,
  compareGolden,
  isAndroidRepo,
  isInSync,
  parseArgs,
  run,
  syncGolden,
} from "../scripts/sync-golden.mjs";

const SCRIPT = fileURLToPath(new URL("../scripts/sync-golden.mjs", import.meta.url));

/** A scratch folder per test, removed afterwards. */
function scratch(t) {
  const dir = mkdtempSync(join(tmpdir(), "golden-sync-"));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  return dir;
}

/** A folder with the given files {name: text}. */
function folder(dir, name, files) {
  const path = join(dir, name);
  mkdirSync(path, { recursive: true });
  for (const [file, content] of Object.entries(files)) writeFileSync(join(path, file), content);
  return path;
}

/** A pretend Android repository (core/src exists) and the golden folder inside it. */
function fakeAndroid(dir, files) {
  const root = join(dir, "android");
  mkdirSync(join(root, "core", "src"), { recursive: true });
  if (files) folder(root, ANDROID_GOLDEN_PATH, files);
  return root;
}

const capture = () => {
  const lines = { out: [], err: [] };
  return { lines, io: { out: (line) => lines.out.push(line), err: (line) => lines.err.push(line) } };
};

test("compareGolden lists missing, extra and different files, sorted, and ignores CRLF", (t) => {
  const dir = scratch(t);
  const source = folder(dir, "source", { "b.json": '{"b":1}\n', "a.json": '{"a":1}\n', "c.json": '{"c":1}\n', "same.json": '{\n  "x": 1\n}\n', "notes.txt": "ignored" });
  const target = folder(dir, "target", { "a.json": '{"a":2}\n', "c.json": '{"c":1}\n', "same.json": '{\r\n  "x": 1\r\n}\r\n', "z.json": "{}", "other.md": "ignored" });
  const diff = compareGolden(source, target);
  assert.deepEqual(diff, { missing: ["b.json"], extra: ["z.json"], different: ["a.json"] });
  assert.equal(isInSync(diff), false);
  assert.equal(isInSync(compareGolden(source, source)), true);
  assert.deepEqual(compareGolden(source, join(dir, "no-such-folder")), { missing: ["a.json", "b.json", "c.json", "same.json"], extra: [], different: [] });
});

test("syncGolden copies every file byte for byte and removes json files that no longer exist, nothing else", (t) => {
  const dir = scratch(t);
  const source = folder(dir, "source", { "a.json": '{"a":"Süper Lig"}\n', "b.json": "{}\n" });
  const target = folder(dir, "deep/target", { "a.json": "old", "gone.json": "{}", "keep.txt": "not json" });
  const result = syncGolden(source, target);
  assert.deepEqual(result, { copied: ["a.json", "b.json"], removed: ["gone.json"] });
  assert.deepEqual(readdirSync(target).sort(), ["a.json", "b.json", "keep.txt"]);
  assert.equal(readFileSync(join(target, "a.json"), "utf8"), '{"a":"Süper Lig"}\n');
  assert.deepEqual(compareGolden(source, target), { missing: [], extra: [], different: [] });
  // A target folder that does not exist yet is created.
  const created = join(dir, "new", "folder");
  syncGolden(source, created);
  assert.deepEqual(readdirSync(created), ["a.json", "b.json"]);
});

test("parseArgs reads --check and --android, rejects the rest", () => {
  assert.deepEqual(parseArgs([]), { check: false, android: DEFAULT_ANDROID });
  assert.deepEqual(parseArgs(["--check"]), { check: true, android: DEFAULT_ANDROID });
  assert.deepEqual(parseArgs(["--android", "D:/x", "--check"]), { check: true, android: "D:/x" });
  assert.throws(() => parseArgs(["--android"]), /needs a path/);
  assert.throws(() => parseArgs(["--android", "--check"]), /needs a path/);
  assert.throws(() => parseArgs(["--nope"]), /unknown argument: --nope/);
  assert.throws(() => parseArgs(["extra"]), /unknown argument: extra/);
  assert.equal(DEFAULT_ANDROID, "C:/Source/PofudukAndroid");
  assert.equal(ANDROID_GOLDEN_PATH, "core/src/test/resources/matchday/golden");
});

test("run: --check exits 1 and lists differences (also files only on one side), 0 when in sync, 2 on bad input", (t) => {
  const dir = scratch(t);
  const source = folder(dir, "source", { "a.json": '{"a":1}\n', "b.json": '{"b":1}\n', "c.json": "{}\n" });
  const android = fakeAndroid(dir, { "a.json": '{"a":9}\n', "c.json": "{}\n", "z.json": "{}\n" });

  let { lines, io } = capture();
  assert.equal(run(["--check", "--android", android], { sourceDir: source, ...io }), 1);
  const report = lines.err.join("\n");
  assert.match(report, /differs: +a\.json/);
  assert.match(report, /missing in Android: b\.json/);
  assert.match(report, /only in Android: +z\.json/);
  assert.doesNotMatch(report, /c\.json/);
  assert.deepEqual(lines.out, []);
  // --check changes nothing.
  assert.deepEqual(readdirSync(androidGoldenDir(android)).sort(), ["a.json", "c.json", "z.json"]);

  ({ lines, io } = capture());
  assert.equal(run(["--android", android], { sourceDir: source, ...io }), 0);
  assert.match(lines.out.join("\n"), /copied 3 file\(s\).*removed z\.json/);

  ({ lines, io } = capture());
  assert.equal(run(["--check", "--android", android], { sourceDir: source, ...io }), 0);
  assert.match(lines.out.join("\n"), /in sync/);

  // Bad input never touches anything.
  ({ lines, io } = capture());
  assert.equal(run(["--wat"], { sourceDir: source, ...io }), 2);
  assert.match(lines.err.join("\n"), /unknown argument/);
  ({ lines, io } = capture());
  assert.equal(run(["--check", "--android", join(dir, "nowhere")], { sourceDir: source, ...io }), 2);
  assert.match(lines.err.join("\n"), /not the Android repository/);
  assert.equal(isAndroidRepo(join(dir, "nowhere")), false);
  ({ lines, io } = capture());
  assert.equal(run(["--check", "--android", android], { sourceDir: join(dir, "empty"), ...io }), 2);
  assert.match(lines.err.join("\n"), /no golden files/);
});

test("the command line: exit codes and output of node scripts/sync-golden.mjs", (t) => {
  const dir = scratch(t);
  const android = fakeAndroid(dir, null);
  const node = (...args) => spawnSync(process.execPath, [SCRIPT, ...args], { encoding: "utf8" });

  const before = node("--check", "--android", android);
  assert.equal(before.status, 1);
  assert.match(before.stderr, /missing in Android: next-after-kickoff\.json/);

  const sync = node("--android", android);
  assert.equal(sync.status, 0, sync.stderr);
  assert.match(sync.stdout, /copied \d+ file\(s\)/);

  const after = node("--check", "--android", android);
  assert.equal(after.status, 0, after.stderr);
  assert.deepEqual(compareGolden(SOURCE_DIR, androidGoldenDir(android)), { missing: [], extra: [], different: [] });

  assert.equal(node("--android").status, 2);
  assert.equal(node("--check", "--android", join(dir, "nowhere")).status, 2);
});

test("the real Android copy equals test/golden (skipped when the Android repository is not on this machine)", (t) => {
  if (!isAndroidRepo(DEFAULT_ANDROID)) {
    t.skip(`no Android repository at ${DEFAULT_ANDROID}`);
    return;
  }
  const diff = compareGolden(SOURCE_DIR, androidGoldenDir(DEFAULT_ANDROID));
  assert.deepEqual(diff, { missing: [], extra: [], different: [] }, "golden files differ from the Android copy: run `npm run golden:sync`, then run the Kotlin MatchDayWorkerContractTest");
});
