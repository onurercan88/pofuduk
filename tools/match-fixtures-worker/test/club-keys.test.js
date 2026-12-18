// src/club-keys.json is the catalog's folded names, made once by scripts/build-club-keys.mjs so that the Worker folds
// nothing at run time. These tests keep it identical to what the catalog and the fold rules give today.

import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { KEYS_VERSION, buildClubKeys, createClubIndex, createClubIndexFromKeys, fold } from "../src/clubs.js";
import { expectedClubKeysText } from "../scripts/build-club-keys.mjs";
import clubKeys from "../src/club-keys.json" with { type: "json" };

const read = (relative) => readFileSync(fileURLToPath(new URL(relative, import.meta.url)), "utf8");
const catalog = JSON.parse(read("../../club-catalog/out/clubs.json"));

test("src/club-keys.json is exactly what the catalog gives now (run `npm run keys` after a catalog or fold change)", () => {
  assert.equal(read("../src/club-keys.json").replace(/\r\n/g, "\n"), expectedClubKeysText());
});

test("the generated data has the documented shape", () => {
  assert.equal(clubKeys.version, KEYS_VERSION);
  assert.deepEqual(clubKeys.ids, catalog.clubs.map((club) => club.id));
  const keys = Object.keys(clubKeys.exact);
  assert.deepEqual(keys, [...keys].sort(), "keys are sorted (stable diffs)");
  const known = new Set(clubKeys.ids);
  for (const [key, owners] of Object.entries(clubKeys.exact)) {
    assert.equal(fold(key), key, `${key} is already folded`);
    assert.ok(Array.isArray(owners) && owners.length >= 1, key);
    for (const id of owners) assert.ok(known.has(id), `${key} -> ${id}`);
  }
});

test("every club has at least one key (so every club can be matched)", () => {
  const withKey = new Set(Object.values(clubKeys.exact).flat());
  for (const club of catalog.clubs) assert.ok(withKey.has(club.id), club.id);
});

test("the index over the keys answers exactly like the index over the catalog (names, aliases, odd strings)", () => {
  const fromCatalog = createClubIndex(catalog);
  const fromKeys = createClubIndexFromKeys(clubKeys);
  assert.equal(fromKeys.size, fromCatalog.size);
  const probes = [];
  for (const club of catalog.clubs) {
    assert.equal(fromKeys.has(club.id), true, club.id);
    for (const name of [club.name, ...club.aliases]) {
      probes.push(name, name.toUpperCase(), name.slice(0, Math.max(1, name.length - 2)), name.slice(0, 4), `${name} U19`, `FC ${name}`);
    }
  }
  probes.push("", " ", "FC", "A.Ş.", "Fener", "Fenerbah", "Gala", "Besik", "Real", "Real Madrid", "Madrid", "Sporting", "Dinamo", "United", "City",
    "constructor", "__proto__", "toString", "hasOwnProperty", "İSTANBUL", "ıııı", "Ünal Karaman", "日本", "😀😀😀😀", "FSV Mainz", "Zrinjski",
    "Leicester City", "Heidenheim", "PAOK Salonica", "Sporting Lisbon", "Stade Rennais");
  for (const probe of probes) {
    assert.deepEqual(fromKeys.lookup(probe), fromCatalog.lookup(probe), JSON.stringify(probe));
  }
  for (const odd of [null, undefined, 42, {}, []]) assert.equal(fromKeys.match(odd), null);
});

test("an index over missing or broken key data is empty, never a crash", () => {
  for (const broken of [null, undefined, {}, { ids: "x", exact: 5 }, { ids: [1, "", null], exact: null }]) {
    const index = createClubIndexFromKeys(broken);
    assert.equal(index.size, 0);
    assert.equal(index.match("Fenerbahçe"), null);
    assert.equal(index.has("Q6601875"), false);
  }
});

test("buildClubKeys is deterministic and keeps a club's id once per key", () => {
  const tiny = { clubs: [
    { id: "A", name: "Alpha FC", aliases: ["Alpha", "ALPHA", "Alpha SK"] },
    { id: "B", name: "Beta", aliases: [7, null, "Beta Town"] },
    { id: "C", name: "Beta" },
    null, { id: "", name: "x" },
  ] };
  const keys = buildClubKeys(tiny);
  assert.deepEqual(keys, buildClubKeys(tiny));
  assert.deepEqual(keys, { version: KEYS_VERSION, ids: ["A", "B", "C"], exact: { alpha: ["A"], beta: ["B", "C"], "beta town": ["B"] } });
  assert.equal(createClubIndexFromKeys(keys).match("Beta"), null, "two clubs on one name match nothing");
  assert.equal(createClubIndexFromKeys(keys).match("Alpha"), "A");
  assert.deepEqual(createClubIndexFromKeys(keys).lookup("Beta Tow"), { id: "B", approximate: true });
});
