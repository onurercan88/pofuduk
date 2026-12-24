import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { fold, createClubIndex, getClubIndex, LATE_SPELLINGS, MIN_PREFIX_LENGTH, nameForApps } from "../src/clubs.js";
import { fold as referenceFold } from "../../club-catalog/build.mjs";
import { catalogOf } from "./core-support.js";

const catalog = JSON.parse(readFileSync(fileURLToPath(new URL("../../club-catalog/out/clubs.json", import.meta.url)), "utf8"));

// ---------------------------------------------------------------------------------------------------------------------
// fold = build.mjs's fold (the one the Swift and Kotlin tests are compared with)
// ---------------------------------------------------------------------------------------------------------------------

test("fold gives the same text as build.mjs for every name, alias and stadium of the catalog", () => {
  let checked = 0;
  for (const club of catalog.clubs) {
    for (const name of [club.name, ...club.aliases, club.stadium.name]) {
      assert.equal(fold(name), referenceFold(name), `${club.id} ${JSON.stringify(name)}`);
      checked += 1;
    }
  }
  assert.ok(checked > 1500, `only ${checked} names checked`);
});

const BATTERY = [
  // the parity table of the Swift/Kotlin tests
  "Fenerbahçe", "FENERBAHÇE", "Kasımpaşa", "KASIMPAŞA", "Gençlerbirliği", "GENÇLERBİRLİĞİ", "Genclerbirligi",
  "İstanbul Başakşehir", "ISPARTA", "IĞDIR", "BEŞİKTAŞ", "I\u0307stanbul", "Eyüpspor", "Göztepe", "Çaykur Rizespor",
  "Atlético Madrid", "São Paulo", "Bayern München", "Kasımpas\u0327a", "Cafe\u0301", "  Genç-lerbirliği  ",
  "Bodrum.FK / 1461", "Real   Madrid", "", "  - . ", "Fenerbahçe SK", "İstanbul Başakşehir FK", "FC Barcelona", "AS Roma",
  "Galatasaray A.Ş.", "TRABZONSPOR A.Ş", "Ascoli", "Fkala", "Besiktas JK", "Skënderbeu", "Fenerbahçe S.K.", "Gaziantep F.K.",
  "Arsenal F.C.", "F.C. Barcelona", "A.S. Roma", "Bodrum F K", "S K Samsun", "Atlas K", "S Roma K", "K.S. Cracovia", "F Troop",
  "Sporting S.Kulübü", "Ask Kayseri", "FC", "fk", "A.Ş.", "S.K.", "F.K.", "F.C.", "FK SK", "AS FC", "FK Sivas",
  "ΟΛΥΜΠΙΑΚΟΣ", "ΑΣΤΕΡΑΣ", "a\u0301b", "a\u0903b", "a\u20DDb", "Þróttur Reykjavík", "Ħamrun",
  // more adversarial strings
  "ΟΔΥΣΣΕΥΣ Σ", "Σ", "ς", "İ", "I", "ı", "i", "İI ıi", "\u0130\u0307", "I\u0307", "i\u0307", "ǅ", "ǆ", "ß", "ẞ", "Æ ø Å", "ﬁ", "ﬀ",
  "ＦＣ Ｂａｓｅｌ", "٣٤٥", "①②", "x\u00a0y", "x\u200by", "x\u200dy", "\t\nFenerbahçe\r\n", "a\u0000b", "a--b__c", "1. FC Köln", "1.FC Köln",
  "😀 FC 😀", "\ud83d", "a\ud83db", "\ude00x", "日本 FC", "Ωmega A.Ş.", "A.Ş.", "a.s.", "AŞ", "FK FK FK", "fk a s", "a s fk",
  "x".repeat(2000), "FC ".repeat(300), "İ".repeat(300),
  "İSTANBUL", "ISTANBUL", "Istanbul", "istanbul", "ıstanbul", "Diyarbakır", "DIYARBAKIR", "Bodø/Glimt", "Rapid Wien (A)",
];

test("fold gives the same text as build.mjs for an adversarial battery", () => {
  for (const text of BATTERY) assert.equal(fold(text), referenceFold(text), JSON.stringify(text));
});

test("fold gives the same text as build.mjs for 6000 random strings", () => {
  const pools = [[0x20, 0x7e], [0xc0, 0x24f], [0x300, 0x36f], [0x370, 0x3ff], [0x400, 0x4ff], [0x1e00, 0x1eff], [0x2000, 0x206f],
    [0x4e00, 0x4e40], [0x1f600, 0x1f60f], [0x130, 0x131], [0x49, 0x49], [0x41, 0x5a]];
  let seed = 20261218;
  const next = () => {
    seed = (Math.imul(seed, 1103515245) + 12345) & 0x7fffffff;
    return seed / 0x80000000;
  };
  for (let i = 0; i < 6000; i += 1) {
    let text = "";
    for (let j = Math.floor(next() * 14); j > 0; j -= 1) {
      const [from, to] = pools[Math.floor(next() * pools.length)];
      text += String.fromCodePoint(from + Math.floor(next() * (to - from + 1)));
    }
    assert.equal(fold(text), referenceFold(text), JSON.stringify(text));
  }
});

test("fold: the documented cases", () => {
  assert.equal(fold("Fenerbahçe S.K."), "fenerbahce");
  assert.equal(fold("İstanbul Başakşehir FK"), "istanbul basaksehir");
  assert.equal(fold("Galatasaray A.Ş."), "galatasaray");
  assert.equal(fold("FC"), "fc"); // never folded to nothing
  assert.equal(fold(""), "");
  assert.equal(fold(null), "null"); // a stray value is text, never a crash
});

// ---------------------------------------------------------------------------------------------------------------------
// lookup semantics
// ---------------------------------------------------------------------------------------------------------------------

const small = createClubIndex(catalogOf([
  ["A", "Fenerbahçe", ["Fenerbahçe Istanbul"]],
  ["B", "Ankara Spor"],
  ["C", "Ankaragücü", ["MKE Ankaragucu"]],
  ["D", "Genclerbirligi"],
  ["E", "Alpha United", ["Alpha Utd", "Alpha United FC"]],
  ["F", "Twin City"],
  ["G", "Twin Town", ["Twin City"]], // F and G both own the key "twin city"
  ["H", "Deniz Kartal"],
  ["I", "Deniz Kaplan"],
  ["J", "Ankara"],
]));

test("an exact folded name or alias resolves to its club", () => {
  assert.equal(small.match("Fenerbahçe"), "A");
  assert.equal(small.match("FENERBAHCE SK"), "A");
  assert.equal(small.match("fenerbahce istanbul"), "A");
  assert.equal(small.match("MKE Ankaragücü"), "C"); // folds to the alias "mke ankaragucu"
  assert.equal(small.match("MKE ANKARAGUCU"), "C");
  assert.deepEqual(small.lookup("Fenerbahçe"), { id: "A", approximate: false });
});

test("a club listed under several keys counts once: the alias and the folded name that fold alike are one club", () => {
  assert.equal(small.match("Alpha United"), "E");
  assert.equal(small.match("Alpha Utd"), "E");
  assert.equal(small.match("Alpha United FC"), "E");
  // "alpha" starts both "alpha united" and "alpha utd": still one club
  assert.deepEqual(small.lookup("Alpha"), { id: "E", approximate: true });
});

test("two clubs with the same folded name are ambiguous: null, never a guess", () => {
  assert.equal(small.match("Twin City"), null);
  assert.equal(small.match("TWIN CITY FC"), null);
  assert.equal(small.lookup("Twin City"), null);
  assert.equal(small.match("Twin Town"), "G");
});

test("no exact match: the one club whose name starts with it (4+ characters) is found, approximately", () => {
  assert.deepEqual(small.lookup("Fenerbah"), { id: "A", approximate: true });
  assert.deepEqual(small.lookup("MKE Ankara"), { id: "C", approximate: true });
  assert.deepEqual(small.lookup("Gencler"), { id: "D", approximate: true });
  assert.equal(small.match("Gencler"), "D");
});

test("two clubs that fit a prefix equally well are ambiguous: null", () => {
  assert.equal(small.match("Deniz Ka"), null); // Kartal and Kaplan
  assert.equal(small.match("Deniz Kar"), "H");
  assert.equal(small.match("Deniz Kap"), "I");
});

test("an exact match wins over a prefix match", () => {
  assert.equal(small.match("Ankara"), "J"); // "ankara spor" and "ankaragucu" also start with it
  assert.equal(small.match("Ankara Spor"), "B");
  assert.equal(small.match("Ankarag"), "C");
});

test("a prefix shorter than 4 characters never matches", () => {
  assert.equal(MIN_PREFIX_LENGTH, 4);
  assert.equal(small.match("Fen"), null);
  assert.equal(small.match("Gen"), null);
  assert.equal(small.match("Fene"), "A"); // 4 characters
  assert.equal(small.match("F.C. Fen"), null); // folds to "fen"
});

test("the length counts characters, not UTF-16 units", () => {
  const index = createClubIndex(catalogOf([["X", "日本代表チーム"]]));
  assert.equal(index.match("日本代"), null); // 3 characters
  assert.deepEqual(index.lookup("日本代表"), { id: "X", approximate: true });
  // an astral-plane case is in test/review-gaps.test.js
});

test("nothing found, nothing folded, nothing usable: null", () => {
  for (const name of ["Real Madrid", "", "   ", "FC", "A.Ş.", null, undefined, 42, {}]) assert.equal(small.match(name), null, String(name));
  assert.equal(small.lookup(undefined), null);
});

test("an index over an empty or broken catalog answers null and has() false", () => {
  for (const broken of [{}, { clubs: null }, null, undefined, { clubs: [null, {}, { id: 5 }, { id: "", name: "x" }] }]) {
    const index = createClubIndex(broken);
    assert.equal(index.match("Fenerbahçe"), null);
    assert.equal(index.has("A"), false);
    assert.equal(index.size, 0);
  }
  assert.equal(createClubIndex({ clubs: [{ id: "Z", name: "Zeta", aliases: "not a list" }] }).match("Zeta"), "Z");
});

test("has() knows exactly the catalog ids", () => {
  assert.equal(small.has("A"), true);
  assert.equal(small.has("J"), true);
  assert.equal(small.has("a"), false);
  assert.equal(small.has(""), false);
  assert.equal(small.has(" A"), false);
  assert.equal(small.has(undefined), false);
  assert.equal(small.has(7), false);
  assert.equal(small.size, 10);
});

test("the folded names are built on the first lookup, not before (/next only needs has())", () => {
  let reads = 0;
  const club = { id: "L", aliases: [], stadium: { name: "s", lat: 0, lon: 0, timezone: "UTC" } };
  Object.defineProperty(club, "name", { get() { reads += 1; return "Lazy Club"; }, enumerable: true });
  const index = createClubIndex({ clubs: [club] });
  assert.equal(index.has("L"), true);
  assert.equal(reads, 0);
  assert.equal(index.match("Lazy Club"), "L");
  assert.equal(reads, 1);
  index.match("Lazy");
  index.match("Other");
  assert.equal(reads, 1); // built once
});

test("getClubIndex builds one index per catalog object", () => {
  const first = { clubs: [] };
  assert.equal(getClubIndex(first), getClubIndex(first));
  assert.notEqual(getClubIndex(first), getClubIndex({ clubs: [] }));
});

// ---------------------------------------------------------------------------------------------------------------------
// the real catalog
// ---------------------------------------------------------------------------------------------------------------------

const real = createClubIndex(catalog);

test("every club of the real catalog resolves to itself by its name and by each alias, exactly", () => {
  assert.equal(real.size, catalog.clubs.length);
  for (const club of catalog.clubs) {
    assert.equal(real.has(club.id), true, club.id);
    for (const name of [club.name, ...club.aliases]) {
      assert.deepEqual(real.lookup(name), { id: club.id, approximate: false }, `${club.id} ${JSON.stringify(name)}`);
    }
  }
});

test("real feed spellings resolve to the right clubs (Odds API and fixtur.es style)", () => {
  const expected = [
    ["Galatasaray", "Q495299"], ["Kasimpasa SK", "Q138230"], ["Gazişehir Gaziantep", "Q824850"],
    ["Olympiakos Piraeus", "Q19628"], ["AGF Aarhus", "Q301431"], ["SC Braga", "Q75684"],
    ["FC Ararat-Armenia", "Q39056364"], ["Borussia Monchengladbach", "Q101959"], ["Inter Milan", "Q631"],
    ["Dundee FC", "Q335483"], ["BSC Young Boys", "Q190526"], ["Wrexham AFC", "Q18529"],
  ];
  for (const [name, id] of expected) assert.equal(real.match(name), id, name);
  assert.equal(real.match("Fenerbahçe"), "Q6601875");
  assert.equal(real.match("FENERBAHCE S.K."), "Q6601875");
});

test("a late spelling is sent to the apps as the catalog name of its club, every other name as written", () => {
  for (const [spelling, name] of Object.entries(LATE_SPELLINGS)) {
    assert.equal(fold(spelling), spelling, "the key is folded");
    const club = catalog.clubs.find((c) => c.id === real.match(spelling));
    assert.equal(club?.name, name, spelling); // fails when the club is renamed: apps that are out know only the old name
    assert.deepEqual(real.lookup(name), { id: club.id, approximate: false }, name);
  }
  assert.equal(nameForApps("Torku Konyaspor"), "Konyaspor");
  assert.equal(nameForApps("Erzurum BB"), "Erzurumspor FK");
  for (const club of catalog.clubs) assert.equal(nameForApps(club.name), club.name);
  for (const name of ["Genclerbirligi SK", "Erzurum", "Torku", "constructor", "__proto__", "", null, undefined]) {
    assert.equal(nameForApps(name), name, String(name));
  }
});

test("names of clubs outside the catalog are not forced onto another club", () => {
  for (const name of ["Dynamo Dresden", "Greuther Fürth", "Lokomotiv Moscow", "Rubin Kazan", "Bradford City", "Stade de Reims"]) {
    assert.equal(real.match(name), null, name);
  }
});
