import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { test } from 'node:test';
import {
  BuildError, COUNTRY_BOXES, COUNTRY_TIMEZONES, ZONE_RULES, MIN_COLOR_DISTANCE, buildCatalog, colorDistance, defaultPaths,
  extractKotlinJson, extractSwiftJson, fold, insideCountryBox, isValidTimeZone, loadJson, loadShards, renderKotlin, renderSwift, run,
  timezoneFor,
} from './build.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(HERE, '..', '..');
const paths = defaultPaths();

/** A shard club as the regional files have it. */
function shardClub(id, name, { aliases = [], country = 'TR', lat = 41.0, lon = 29.0, stadium = `${name} Stadium` } = {}) {
  return { id, name, aliases, country, league: 'x', stadium: { name: stadium, lat, lon }, source: 'wikidata', confidence: 'high', note: '' };
}
const shard = (...clubs) => [{ file: 'test.json', data: { region: 'test', clubs } }];
const build = (clubs, overrides = {}, colorFile = {}) => buildCatalog(shard(...clubs), overrides, colorFile);

function keysOf(club) {
  return [club.name, ...club.aliases].map(fold).filter((k) => k !== '');
}

// ---------------------------------------------------------------------------------------------------------------------
// fold: the same table as the Swift and Kotlin tests
// ---------------------------------------------------------------------------------------------------------------------

const FOLD_TABLE = [
  ['Fenerbahçe', 'fenerbahce'], ['FENERBAHÇE', 'fenerbahce'], ['Kasımpaşa', 'kasimpasa'], ['KASIMPAŞA', 'kasimpasa'],
  ['Gençlerbirliği', 'genclerbirligi'], ['GENÇLERBİRLİĞİ', 'genclerbirligi'], ['Genclerbirligi', 'genclerbirligi'],
  ['İstanbul Başakşehir', 'istanbul basaksehir'], ['ISPARTA', 'isparta'], ['IĞDIR', 'igdir'], ['BEŞİKTAŞ', 'besiktas'],
  ['I\u0307stanbul', 'istanbul'], ['Eyüpspor', 'eyupspor'], ['Göztepe', 'goztepe'], ['Çaykur Rizespor', 'caykur rizespor'],
  ['Atlético Madrid', 'atletico madrid'], ['São Paulo', 'sao paulo'], ['Bayern München', 'bayern munchen'],
  ['Kasımpas\u0327a', 'kasimpasa'], ['Cafe\u0301', 'cafe'],
  ['  Genç-lerbirliği  ', 'genc lerbirligi'], ['Bodrum.FK / 1461', 'bodrum 1461'], ['Real   Madrid', 'real madrid'],
  ['', ''], ['  - . ', ''],
  ['Fenerbahçe SK', 'fenerbahce'], ['İstanbul Başakşehir FK', 'istanbul basaksehir'], ['FC Barcelona', 'barcelona'],
  ['AS Roma', 'roma'], ['Galatasaray A.Ş.', 'galatasaray'], ['TRABZONSPOR A.Ş', 'trabzonspor'],
  ['Ascoli', 'ascoli'], ['Fkala', 'fkala'], ['Besiktas JK', 'besiktas jk'], ['Skënderbeu', 'skenderbeu'],
  ['Fenerbahçe S.K.', 'fenerbahce'], ['Gaziantep F.K.', 'gaziantep'], ['Arsenal F.C.', 'arsenal'], ['F.C. Barcelona', 'barcelona'],
  ['A.S. Roma', 'roma'], ['Bodrum F K', 'bodrum'], ['S K Samsun', 'samsun'],
  ['Atlas K', 'atlas k'], ['S Roma K', 's roma k'], ['K.S. Cracovia', 'k s cracovia'], ['F Troop', 'f troop'],
  ['Sporting S.Kulübü', 'sporting s kulubu'], ['Ask Kayseri', 'ask kayseri'],
  ['FC', 'fc'], ['fk', 'fk'], ['A.Ş.', 'a s'], ['S.K.', 's k'], ['F.K.', 'f k'], ['F.C.', 'f c'], ['FK SK', 'fk sk'],
  ['AS FC', 'as fc'], ['FK Sivas', 'sivas'],
  ['ΟΛΥΜΠΙΑΚΟΣ', 'ολυμπιακοσ'], ['ΑΣΤΕΡΑΣ', 'αστερασ'], // a Greek capital sigma stays σ, never final ς
  ['a\u0301b', 'ab'], ['a\u0903b', 'a b'], ['a\u20DDb', 'a b'], // only non-spacing marks go
  ['Þróttur Reykjavík', 'þrottur reykjavik'], ['Ħamrun', 'ħamrun'], // letters with no decomposition stay
];

test('fold: parity table (the same cases the Swift and Kotlin tests hold)', () => {
  for (const [input, expected] of FOLD_TABLE) assert.equal(fold(input), expected, JSON.stringify(input));
});

/** The fold cases of the two platforms' own tests: `fold("x")` next to its expected text. */
function foldCasesOf(file, pattern, unescape) {
  const cases = [];
  for (const match of fs.readFileSync(file, 'utf8').matchAll(pattern)) {
    const [input, expected] = [match[1], match[2]].map(unescape);
    if (input !== null && expected !== null) cases.push([input, expected]);
  }
  return cases;
}
function unescapeSwift(text) {
  if (/\\(?!u\{)/.test(text)) return null; // only \u{...} escapes are read
  return text.replace(/\\u\{([0-9A-Fa-f]+)\}/g, (_, hex) => String.fromCodePoint(parseInt(hex, 16)));
}
function unescapeKotlin(text) {
  if (/\\(?!u[0-9A-Fa-f]{4})/.test(text)) return null;
  return text.replace(/\\u([0-9A-Fa-f]{4})/g, (_, hex) => String.fromCodePoint(parseInt(hex, 16)));
}

const swiftClubTests = path.join(REPO_ROOT, 'PofudukCore', 'Tests', 'PofudukCoreTests', 'MatchDayClubTests.swift');
const kotlinClubTests = path.join(paths.androidRoot, 'core', 'src', 'test', 'kotlin', 'com', 'pofuduk', 'core', 'matchday', 'ClubCatalogTest.kt');

test('fold: every case of the Swift tests gives the same text here', { skip: !fs.existsSync(swiftClubTests) }, () => {
  const cases = foldCasesOf(swiftClubTests, /XCTAssertEqual\(fold\("((?:[^"\\]|\\.)*)"\), "((?:[^"\\]|\\.)*)"\)/g, unescapeSwift);
  assert.ok(cases.length >= 60, `only ${cases.length} cases read`);
  for (const [input, expected] of cases) assert.equal(fold(input), expected, JSON.stringify(input));
});

test('fold: every case of the Kotlin tests gives the same text here', { skip: !fs.existsSync(kotlinClubTests) }, () => {
  const cases = foldCasesOf(kotlinClubTests, /assertEquals\("((?:[^"\\]|\\.)*)", fold\("((?:[^"\\]|\\.)*)"\)\)/g, unescapeKotlin).map(([expected, input]) => [input, expected]);
  assert.ok(cases.length >= 60, `only ${cases.length} cases read`);
  for (const [input, expected] of cases) assert.equal(fold(input), expected, JSON.stringify(input));
});

// ---------------------------------------------------------------------------------------------------------------------
// Collisions: the alias goes, never the club
// ---------------------------------------------------------------------------------------------------------------------

test('collision: an alias that folds to another club\'s name is dropped from the club whose name it is not', () => {
  const { clubs, report } = build([
    shardClub('Q1', 'Fenerbahçe', { aliases: ['Fenerbahçe Istanbul'] }),
    shardClub('Q2', 'Fenerbahçe Kadın', { aliases: ['Fenerbahce SK', 'Kadin Istanbul'] }),
  ]);
  assert.equal(clubs.length, 2, 'both clubs stay');
  assert.deepEqual(clubs.find((c) => c.id === 'Q2').aliases, ['Kadin Istanbul'], 'only the colliding alias goes');
  assert.deepEqual(clubs.find((c) => c.id === 'Q1').aliases, ['Fenerbahçe Istanbul'], 'the owner keeps its own');
  assert.equal(report.droppedAliases.length, 1);
  const drop = report.droppedAliases.find((d) => d.alias === 'Fenerbahce SK');
  assert.equal(drop.id, 'Q2');
  assert.equal(drop.key, 'fenerbahce');
  assert.match(drop.reason, /name of Q1/);
});

test('collision: an alias two clubs share (neither is its name) is dropped from both', () => {
  const { clubs, report } = build([
    shardClub('Q1', 'Dinamo Zagreb', { aliases: ['Dinamo'] }),
    shardClub('Q2', 'Dinamo Minsk', { aliases: ['DİNAMO FK', 'Minsk'] }),
  ]);
  assert.deepEqual(clubs.find((c) => c.id === 'Q1').aliases, []);
  assert.deepEqual(clubs.find((c) => c.id === 'Q2').aliases, ['Minsk']);
  assert.deepEqual(report.droppedAliases.map((d) => d.id).sort(), ['Q1', 'Q2']);
  assert.match(report.droppedAliases[0].reason, /nobody's name/);
});

test('collision: two clubs with the same folded name fail the build (an alias cannot help)', () => {
  assert.throws(
    () => build([shardClub('Q1', 'Gençlerbirliği'), shardClub('Q2', 'GENCLERBIRLIGI SK')]),
    (error) => error instanceof BuildError && /Q1 "Gençlerbirliği" and Q2 "GENCLERBIRLIGI SK" fold to the same key "genclerbirligi"/.test(error.message),
  );
});

test('collision: an alias that folds to nothing is dropped, one that repeats the club\'s own key is just removed', () => {
  const { clubs, report } = build([shardClub('Q1', 'Arsenal', { aliases: ['Arsenal FC', '---', 'Arsenal London'], country: 'GB', lat: 51.5, lon: -0.1 })]);
  assert.deepEqual(clubs[0].aliases, ['Arsenal London']);
  assert.deepEqual(report.droppedAliases.map((d) => d.alias), ['---']);
  assert.equal(report.redundantAliasesRemoved, 1);
});

test('collision: whatever the input, no two clubs end up sharing a key', () => {
  const names = ['Real', 'Real Madrid', 'Real Madrid CF', 'Madrid', 'Atlético Madrid', 'Atletico Madrid', 'Inter', 'Inter Milan', 'FC Inter', 'AS Roma', 'Roma'];
  const clubs = names.map((name, i) => shardClub(`Q${i + 1}`, `${name} ${i}`, { aliases: names.filter((n) => n !== name), country: 'ES', lat: 40.4, lon: -3.7 }));
  const result = build(clubs);
  const owners = new Map();
  for (const club of result.clubs) for (const key of new Set(keysOf(club))) owners.set(key, (owners.get(key) ?? 0) + 1);
  assert.deepEqual([...owners].filter(([, n]) => n > 1), []);
  assert.equal(result.clubs.length, clubs.length);
});

test('collision: two clubs may not use one stadium name for places far apart', () => {
  assert.throws(
    () => build([
      shardClub('Q1', 'Salzburg', { country: 'AT', lat: 47.8, lon: 13.0, stadium: 'Red Bull Arena' }),
      shardClub('Q2', 'Leipzig', { country: 'DE', lat: 51.3, lon: 12.35, stadium: 'Red Bull Arena' }),
    ]),
    /red bull arena.*more than 1 km apart/,
  );
  // a shared ground is fine
  assert.equal(build([
    shardClub('Q1', 'Inter', { country: 'IT', lat: 45.478, lon: 9.124, stadium: 'San Siro' }),
    shardClub('Q2', 'AC Milan', { country: 'IT', lat: 45.478, lon: 9.124, stadium: 'San Siro' }),
  ]).clubs.length, 2);
});

// ---------------------------------------------------------------------------------------------------------------------
// Shape and bounding boxes
// ---------------------------------------------------------------------------------------------------------------------

test('shape: bad clubs are listed with where they are', () => {
  const bad = [
    { id: 'Q1', name: 'A', aliases: 'x', country: 'TR', stadium: { name: 's', lat: 41, lon: 29 } },
    { id: 'Q2', name: '', aliases: [], country: 'TR', stadium: { name: 's', lat: 41, lon: 29 } },
    { id: 'Q3', name: 'C', aliases: [], country: 'TR', stadium: { name: 's', lat: 91, lon: 29 } },
    { id: 'Q4', name: 'D', aliases: [], country: 'TR', stadium: { name: 's', lat: 41, lon: '29' } },
    { id: 'manual:x', name: 'E', aliases: [], country: 'TR', stadium: { name: 's', lat: 41, lon: 29 } },
    { id: 'Q6', name: 'F', aliases: [], country: 'tr', stadium: { name: 's', lat: 41, lon: 29 } },
    { id: 'Q7', name: 'G\u200B', aliases: [], country: 'TR', stadium: { name: 's', lat: 41, lon: 29 } },
    { id: 'Q8', name: 'H', aliases: [], country: 'TR' },
    'not an object',
  ];
  assert.throws(() => build(bad), (error) => error instanceof BuildError && error.errors.length >= 9
    && error.errors.some((e) => /test\.json#0 Q1: aliases is not a list/.test(e))
    && error.errors.some((e) => /Q3: stadium\.lat 91/.test(e))
    && error.errors.some((e) => /Q7: name has a control, format/.test(e)));
});

test('shape: a text is cleaned (NFC, one space, trimmed) before anything is compared', () => {
  const { clubs } = build([shardClub('Q1', '  Kasımpas\u0327a   SK ', { aliases: ['Kasımpaşa  Spor'] })]);
  assert.equal(clubs[0].name, 'Kasımpaşa SK');
  assert.deepEqual(clubs[0].aliases, ['Kasımpaşa Spor']);
});

test('bounding box: a ground must lie inside its country', () => {
  assert.throws(() => build([shardClub('Q1', 'Swapped', { lat: 29.0, lon: 41.0 })]), /outside the bounding box of TR/);
  assert.throws(() => build([shardClub('Q1', 'Wrong country', { country: 'DE', lat: 41.0, lon: 29.0 })]), /outside the bounding box of DE/);
  assert.throws(() => build([shardClub('Q1', 'Nowhere', { country: 'ES', lat: 0, lon: 0 })]), /outside the bounding box/);
  assert.throws(() => build([shardClub('Q1', 'Unknown land', { country: 'ZZ' })]), /country ZZ has no bounding box/);
});

test('bounding box: islands and cross-border grounds are inside', () => {
  assert.ok(insideCountryBox('ES', 28.1, -15.45), 'Las Palmas');
  assert.ok(insideCountryBox('ES', 40.45, -3.69), 'Madrid');
  assert.ok(!insideCountryBox('ES', 40.45, -15.0), 'Atlantic');
  assert.ok(insideCountryBox('PT', 37.74, -25.67), 'Azores');
  assert.ok(insideCountryBox('PT', 32.65, -16.9), 'Madeira');
  assert.ok(insideCountryBox('IE', 54.99, -7.34), 'Derry (an IE club, ground in Northern Ireland)');
  assert.ok(insideCountryBox('GB', 52.87, -3.0), 'Oswestry (The New Saints, Welsh, in England)');
  assert.ok(insideCountryBox('TR', 41.0392, 28.9942), 'Beşiktaş');
  assert.ok(!insideCountryBox('TR', 40.0, 20.0), 'Albania is not Turkey');
});

test('bounding box: a box exists for every country with a time zone and the other way round', () => {
  assert.deepEqual(Object.keys(COUNTRY_BOXES).sort(), Object.keys(COUNTRY_TIMEZONES).sort());
  for (const [country, boxes] of Object.entries(COUNTRY_BOXES)) {
    for (const [latMin, latMax, lonMin, lonMax] of boxes) {
      assert.ok(latMin < latMax && lonMin < lonMax && latMin >= -90 && latMax <= 90 && lonMin >= -180 && lonMax <= 180, country);
    }
  }
});

// ---------------------------------------------------------------------------------------------------------------------
// Time zones
// ---------------------------------------------------------------------------------------------------------------------

test('time zones: single-zone countries by table', () => {
  assert.equal(timezoneFor('TR', 41.0, 29.0), 'Europe/Istanbul');
  assert.equal(timezoneFor('GB', 51.5, -0.1), 'Europe/London');
  assert.equal(timezoneFor('IE', 53.3, -6.2), 'Europe/Dublin');
  assert.equal(timezoneFor('DE', 52.5, 13.4), 'Europe/Berlin');
  assert.equal(timezoneFor('UA', 50.45, 30.5), 'Europe/Kiev'); // Android 8 and 9 do not know 'Europe/Kyiv'
  assert.equal(timezoneFor('IL', 32.08, 34.78), 'Asia/Jerusalem');
  assert.equal(timezoneFor('MC', 43.73, 7.42), 'Europe/Monaco');
  assert.equal(timezoneFor('XK', 42.66, 21.16), 'Europe/Belgrade');
  assert.equal(timezoneFor('ZZ', 0, 0), null);
});

test('time zones: Spain (Canary Islands), Portugal (Azores, Madeira) and Kazakhstan are read from the ground', () => {
  assert.equal(timezoneFor('ES', 40.45, -3.69), 'Europe/Madrid');
  assert.equal(timezoneFor('ES', 28.1, -15.45), 'Atlantic/Canary'); // Las Palmas
  assert.equal(timezoneFor('ES', 28.46, -16.25), 'Atlantic/Canary'); // Tenerife
  assert.equal(timezoneFor('PT', 38.75, -9.18), 'Europe/Lisbon');
  assert.equal(timezoneFor('PT', 37.76, -25.62), 'Atlantic/Azores'); // Santa Clara
  assert.equal(timezoneFor('PT', 32.65, -16.93), 'Atlantic/Madeira'); // Marítimo
  assert.equal(timezoneFor('KZ', 51.11, 71.43), 'Asia/Almaty'); // Astana
  assert.equal(timezoneFor('KZ', 43.24, 76.92), 'Asia/Almaty');
  assert.equal(timezoneFor('KZ', 42.34, 69.59), 'Asia/Almaty'); // Shymkent
  assert.equal(timezoneFor('KZ', 50.29, 57.16), 'Asia/Aqtobe');
  assert.equal(timezoneFor('KZ', 44.83, 65.5), 'Asia/Qyzylorda');
  assert.equal(timezoneFor('KZ', 53.23, 63.64), 'Asia/Aqtobe'); // Qostanay; its own zone name is too new for Android 8
  assert.equal(timezoneFor('KZ', 47.1, 51.9), 'Asia/Atyrau');
  assert.equal(timezoneFor('KZ', 43.65, 51.2), 'Asia/Aqtau');
  assert.equal(timezoneFor('KZ', 51.2, 51.4), 'Asia/Oral');
});

test('time zones: every zone in the tables is one this Node knows, and a bad id is refused', () => {
  const zones = new Set(Object.values(COUNTRY_TIMEZONES));
  for (const rules of Object.values(ZONE_RULES)) for (const rule of rules) zones.add(rule.zone);
  for (const zone of zones) assert.ok(isValidTimeZone(zone), zone);
  for (const bad of ['', 'Europe/Nowhere', 'EST', 'GMT+3', '+03:00', 'Istanbul', null, 3]) assert.ok(!isValidTimeZone(bad), String(bad));
});

test('time zones: the built clubs carry the zone of their ground, and an override can replace it', () => {
  const clubs = [
    shardClub('Q1', 'Las Palmas', { country: 'ES', lat: 28.1, lon: -15.45 }),
    shardClub('Q2', 'Derry City', { country: 'IE', lat: 54.99, lon: -7.34 }),
    shardClub('Q3', 'Fenerbahçe', { country: 'TR' }),
  ];
  const plain = build(clubs).clubs;
  assert.deepEqual(plain.map((c) => [c.name, c.stadium.timezone]), [['Fenerbahçe', 'Europe/Istanbul'], ['Derry City', 'Europe/Dublin'], ['Las Palmas', 'Atlantic/Canary']]);
  const patched = build(clubs, { patches: [{ id: 'Q2', set: { timezone: 'Europe/London' }, reason: 'ground in Derry' }] }).clubs;
  assert.equal(patched.find((c) => c.id === 'Q2').stadium.timezone, 'Europe/London');
  assert.throws(() => build(clubs, { patches: [{ id: 'Q2', set: { timezone: 'Mars/Olympus' }, reason: 'x' }] }), /timezone "Mars\/Olympus"/);
});

// ---------------------------------------------------------------------------------------------------------------------
// Overrides and order
// ---------------------------------------------------------------------------------------------------------------------

test('overrides: a patch changes the club and is reported; a stale or reasonless one fails', () => {
  const clubs = [shardClub('Q1', 'Göztepe', { aliases: ['Göztepe İzmir'], lat: 38.43, lon: 27.17, stadium: 'İzmir Atatürk Stadium' })];
  const patch = { id: 'Q1', set: { stadium: { name: 'Gürsel Aksel Stadium', lat: 38.3969, lon: 27.0757 } }, addAliases: ['Goztepe Izmir Spor'], removeAliases: ['Göztepe İzmir'], reason: 'left the old ground in 2016' };
  const { clubs: built, report } = build(clubs, { patches: [patch] });
  assert.deepEqual(built[0], { id: 'Q1', name: 'Göztepe', aliases: ['Goztepe Izmir Spor'], stadium: { name: 'Gürsel Aksel Stadium', lat: 38.3969, lon: 27.0757, timezone: 'Europe/Istanbul' } });
  assert.equal(report.overridesApplied.length, 1);
  assert.match(report.overridesApplied[0], /Q1 Göztepe: changed - left the old ground in 2016/);
  assert.throws(() => build(clubs, { patches: [{ ...patch, id: 'Q404' }] }), /no club Q404 \(stale override\?\)/);
  assert.throws(() => build(clubs, { patches: [{ ...patch, reason: ' ' }] }), /"reason" is required/);
  assert.throws(() => build(clubs, { patches: [{ id: 'Q1', set: { colour: 'red' }, reason: 'x' }] }), /unknown "set" key "colour"/);
  assert.throws(() => build(clubs, { patches: [{ id: 'Q1', removeAliases: ['Nothing'], reason: 'x' }] }), /has no alias "Nothing"/);
  assert.throws(() => build(clubs, { patches: [{ id: 'Q1', set: { stadium: { lat: 99 } }, reason: 'x' }] }), /stadium\.lat 99/);
});

test('overrides: a patch that restates the shard says so', () => {
  const clubs = [shardClub('Q1', 'Amed SFK', { stadium: 'Diyarbakır Stadium', lat: 37.942, lon: 40.12 })];
  const { report } = build(clubs, { patches: [{ id: 'Q1', set: { stadium: { name: 'Diyarbakır Stadium', lat: 37.942, lon: 40.12 } }, reason: 'pinned' }] });
  assert.match(report.overridesApplied[0], /restates the shard/);
});

test('overrides: manual clubs are added, checked and win a collision of their alias', () => {
  const manual = { id: 'manual:bucaspor-1928', name: 'Bucaspor 1928', aliases: ['Bucaspor'], country: 'TR', stadium: { name: 'Buca Arena', lat: 38.38, lon: 27.17 }, reason: 'item mix-up on Wikidata' };
  const { clubs, report } = build([shardClub('Q1', 'Fenerbahçe')], { manualClubs: [manual] });
  assert.deepEqual(clubs.map((c) => c.id), ['manual:bucaspor-1928', 'Q1']);
  assert.match(report.overridesApplied[0], /manual club manual:bucaspor-1928 Bucaspor 1928: item mix-up/);
  assert.throws(() => build([shardClub('Q1', 'A')], { manualClubs: [{ ...manual, id: 'Q5' }] }), /"manual:<slug>"/);
  assert.throws(() => build([shardClub('Q1', 'A')], { manualClubs: [manual, manual] }), /used twice/);
  assert.throws(() => build([shardClub('Q1', 'A')], { manualClubs: [{ ...manual, reason: '' }] }), /"reason" is required/);
  assert.throws(() => build([shardClub('Q1', 'A')], { manualClubs: [{ ...manual, stadium: { name: 'x', lat: 0, lon: 0 } }] }), /bounding box of TR/);
  // an alias of a shard club that is the manual club's name goes, the manual club stays
  const colliding = build([shardClub('Q1', 'Buca', { aliases: ['Bucaspor 1928'] })], { manualClubs: [manual] });
  assert.equal(colliding.clubs.length, 2);
  assert.deepEqual(colliding.report.droppedAliases.map((d) => [d.id, d.alias]), [['Q1', 'Bucaspor 1928']]);
});

test('overrides: a club can be removed; unknown sections are refused', () => {
  const clubs = [shardClub('Q1', 'A Club'), shardClub('Q2', 'B Club')];
  assert.deepEqual(build(clubs, { removeClubs: [{ id: 'Q2', reason: 'dissolved' }] }).clubs.map((c) => c.id), ['Q1']);
  assert.throws(() => build(clubs, { removeClubs: [{ id: 'Q9', reason: 'x' }] }), /no club Q9/);
  assert.throws(() => build(clubs, { surprise: [] }), /unknown section "surprise"/);
});

test('overrides: stadiumNames shows a ground under its Turkish name and keeps the shard\'s name as its alias', () => {
  const clubs = [
    shardClub('Q1', 'Altay', { stadium: 'Alsancak Stadium', lat: 38.43, lon: 27.14 }), shardClub('Q2', 'Karşıyaka', { stadium: 'Alsancak Stadium', lat: 38.43, lon: 27.14 }),
    shardClub('Q3', 'Göztepe', { stadium: 'Gürsel Aksel Stadium', lat: 38.3969, lon: 27.0757 }),
  ];
  const stadiumNames = { reason: 'said aloud in Turkish', names: { 'Alsancak Stadium': 'Alsancak Stadyumu' } };
  const { clubs: built, report } = build(clubs, { stadiumNames });
  const ground = (id) => built.find((c) => c.id === id).stadium;
  assert.deepEqual(ground('Q1'), { name: 'Alsancak Stadyumu', aliases: ['Alsancak Stadium'], lat: 38.43, lon: 27.14, timezone: 'Europe/Istanbul' });
  assert.deepEqual(ground('Q2'), ground('Q1'));
  assert.deepEqual(Object.keys(ground('Q3')), ['name', 'lat', 'lon', 'timezone'], 'no empty alias list in the shipped file');
  assert.match(report.overridesApplied[0], /ground Alsancak Stadium: shown as Alsancak Stadyumu \(Q1, Q2\)/);
  assert.throws(() => build(clubs, { stadiumNames: { ...stadiumNames, reason: '' } }), /"reason" is required/);
  assert.throws(() => build(clubs, { stadiumNames: { ...stadiumNames, names: { 'Old Ground': 'Eski Stat' } } }), /no club plays in a ground of this name/);
  assert.throws(() => build(clubs, { stadiumNames: { ...stadiumNames, names: { 'Alsancak Stadium': ' ' } } }), /is not a usable name/);
  assert.throws(() => build(clubs, { stadiumNames: { ...stadiumNames, names: { 'Alsancak Stadium': 'ALSANCAK STADIUM' } } }), /nothing to rename/);
  assert.throws(() => build(clubs, { stadiumNames: { reason: 'r', name: stadiumNames.names } }), /unknown key "name"[\s\S]*"names" is not a map/);
  assert.throws(() => build(clubs, { stadiumNames: { reason: 'r', names: [] } }), /"names" is not a map/);
  // an alias counts like a name: it may not lead to two places
  assert.throws(() => build(clubs, { stadiumNames: { ...stadiumNames, names: { 'Alsancak Stadium': 'Gürsel Aksel Stadium' } } }), /more than 1 km apart/);
});

test('order: pinned clubs first, then the other Turkish clubs, then the rest, each by folded name', () => {
  const clubs = [
    shardClub('Q1', 'Zeta Spor'), shardClub('Q2', 'Çaykur Rizespor'), shardClub('Q3', 'Ajax', { country: 'NL', lat: 52.3, lon: 4.9 }),
    shardClub('Q4', 'Adana Demirspor'), shardClub('Q5', 'Þróttur', { country: 'IS', lat: 64.1, lon: -21.9 }), shardClub('Q6', 'Arsenal', { country: 'GB', lat: 51.5, lon: -0.1 }),
    shardClub('Q7', 'Trabzonspor'), shardClub('Q8', 'Fenerbahçe'),
  ];
  const plain = build(clubs).clubs.map((c) => c.name);
  assert.deepEqual(plain, ['Adana Demirspor', 'Çaykur Rizespor', 'Fenerbahçe', 'Trabzonspor', 'Zeta Spor', 'Ajax', 'Arsenal', 'Þróttur']);
  const pinned = build(clubs, { pinFirst: { ids: ['Q8', 'Q7'], reason: 'big clubs' } }).clubs.map((c) => c.name);
  assert.deepEqual(pinned, ['Fenerbahçe', 'Trabzonspor', 'Adana Demirspor', 'Çaykur Rizespor', 'Zeta Spor', 'Ajax', 'Arsenal', 'Þróttur']);
  assert.throws(() => build(clubs, { pinFirst: { ids: ['Q8', 'Q8'], reason: 'x' } }), /listed twice/);
  assert.throws(() => build(clubs, { pinFirst: { ids: ['Q99'], reason: 'x' } }), /no club Q99/);
});

test('duplicates: the same club in two shards is merged, a clash is an error', () => {
  const a = [{ file: 'a.json', data: { clubs: [shardClub('Q216773', 'Vaduz', { country: 'LI', lat: 47.14, lon: 9.51 })] } }];
  const b = [{ file: 'b.json', data: { clubs: [shardClub('Q216773', 'FC Vaduz', { country: 'LI', lat: 47.1401, lon: 9.5101, aliases: ['Football Club Vaduz'] })] } }];
  const merged = buildCatalog([...a, ...b], {});
  assert.equal(merged.clubs.length, 1);
  assert.equal(merged.clubs[0].name, 'Vaduz');
  assert.deepEqual(merged.clubs[0].aliases, ['Football Club Vaduz']); // "FC Vaduz" folds to "vaduz": the same key as the name
  assert.equal(merged.report.mergedDuplicates.length, 1);
  const far = [{ file: 'b.json', data: { clubs: [shardClub('Q216773', 'FC Vaduz', { country: 'LI', lat: 47.2, lon: 9.6 })] } }];
  assert.throws(() => buildCatalog([...a, ...far], {}), /same id but a different country or a ground more than 500 m apart/);
  assert.throws(() => buildCatalog([{ file: 'a.json', data: { clubs: [shardClub('Q1', 'X'), shardClub('Q1', 'Y')] } }], {}), /appears twice in the same shard/);
});

// ---------------------------------------------------------------------------------------------------------------------
// Colours
// ---------------------------------------------------------------------------------------------------------------------

test('colours: a club gets its own in upper case, a club without an entry gets no key', () => {
  const clubs = [shardClub('Q1', 'Fenerbahçe'), shardClub('Q2', 'Karagümrük'), shardClub('Q3', 'Renksiz')];
  const colors = { Q1: { colors: ['#ffed00', '#00205b'], source: 'wikidata' }, Q2: { colors: ['#E30A17', '#000000', '#FFFFFF'], source: 'x' } };
  const { clubs: built, report, json } = build(clubs, {}, { _about: 'x', colors });
  const club = (id) => built.find((c) => c.id === id);
  assert.deepEqual(club('Q1').colors, ['#FFED00', '#00205B']);
  assert.deepEqual(club('Q2').colors, ['#E30A17', '#000000', '#FFFFFF']);
  assert.ok(!('colors' in club('Q3')), 'the apps read a missing key as "no colours"');
  assert.deepEqual(report.clubsWithoutColors, ['Q3 Renksiz']);
  // the colour text survives both source files
  assert.equal(extractSwiftJson(renderSwift(json, 3)), json);
  assert.equal(extractKotlinJson(renderKotlin(json, 3)), json);
  assert.deepEqual(build(clubs).clubs.map((c) => 'colors' in c), [false, false, false], 'no colours file: no colours');
});

test('colours: an unknown club, a wrong format, too many or too similar colours and a missing source stop the build', () => {
  const clubs = [shardClub('Q1', 'Fenerbahçe')];
  const colors = (list, id = 'Q1', source = 'x') => () => build(clubs, {}, { colors: { [id]: { colors: list, source } } });
  assert.throws(colors(['#FFED00'], 'Q9'), /colors\.json Q9: no such club/);
  for (const bad of ['FFED00', '#FFED0', '#FFED0G', '#FFED00FF', 'yellow', '', null, 5]) assert.throws(colors([bad]), /is not "#RRGGBB"/, String(bad));
  for (const bad of [[], ['#000000', '#FFFFFF', '#FF0000', '#00FF00'], '#FFED00', undefined]) assert.throws(colors(bad), /not a list of one to three/);
  assert.throws(colors(['#FFED00', '#ffed00']), /Q1 Fenerbahçe: #FFED00 and #FFED00 look alike/);
  assert.throws(colors(['#0057B8', '#FFFFFF', '#004D98']), /#0057B8 and #004D98 look alike/);
  assert.throws(colors(['#FFED00'], 'Q1', ' '), /"source" is required/);
  assert.throws(() => build(clubs, {}, { colours: {} }), /unknown section "colours"/);
  assert.throws(() => build(clubs, {}, { colors: [] }), /"colors" is not a map/);
  assert.equal(build(clubs, {}, { colors: { Q1: { colors: ['#A50044', '#004D98'], source: 'x' } } }).clubs[0].colors.length, 2, 'equally dark, still two colours');
});

test('colours: the distance is 0 for the same and 1 for black and white', () => {
  assert.equal(colorDistance('#A90432', '#A90432'), 0);
  assert.ok(Math.abs(colorDistance('#000000', '#FFFFFF') - 1) < 1e-6);
});

// ---------------------------------------------------------------------------------------------------------------------
// Determinism and the real data
// ---------------------------------------------------------------------------------------------------------------------

test('determinism: the same input gives the same bytes, in any order of the clubs inside a shard', () => {
  const clubs = [shardClub('Q1', 'Ajax', { country: 'NL', lat: 52.3, lon: 4.9 }), shardClub('Q2', 'Adana Demirspor'), shardClub('Q3', 'Arsenal', { country: 'GB', lat: 51.5, lon: -0.1 })];
  const first = build(clubs);
  assert.equal(build(clubs).json, first.json);
  assert.equal(build([...clubs].reverse()).json, first.json);
  assert.equal(JSON.stringify(build([...clubs].reverse()).report), JSON.stringify(first.report));
});

const realShards = loadShards(paths.dataDir);
const realOverrides = loadJson(paths.overridesFile);
const realColors = loadJson(paths.colorsFile);
const real = buildCatalog(realShards, realOverrides, realColors);

test('real data: the shipped shape, at least 250 clubs, unique ids, no key shared', () => {
  assert.ok(real.clubs.length >= 250, `${real.clubs.length} clubs`);
  assert.equal(new Set(real.clubs.map((c) => c.id)).size, real.clubs.length);
  for (const club of real.clubs) {
    assert.deepEqual(Object.keys(club).filter((key) => key !== 'colors'), ['id', 'name', 'aliases', 'stadium']);
    assert.deepEqual(Object.keys(club.stadium).filter((key) => key !== 'aliases'), ['name', 'lat', 'lon', 'timezone']);
    assert.ok(club.stadium.aliases === undefined || club.stadium.aliases.length > 0, club.id);
    assert.ok(club.stadium.lat >= -90 && club.stadium.lat <= 90 && club.stadium.lon >= -180 && club.stadium.lon <= 180);
    assert.ok(isValidTimeZone(club.stadium.timezone), club.id);
  }
  const owners = new Map();
  for (const club of real.clubs) for (const key of new Set(keysOf(club))) owners.set(key, [...(owners.get(key) ?? []), club.id]);
  assert.deepEqual([...owners].filter(([, ids]) => ids.length > 1), []);
  assert.equal(real.json, JSON.stringify({ clubs: real.clubs }), 'compact: no spaces or newlines');
  assert.ok(!/\n| {2}/.test(real.json));
  assert.ok(real.report.jsonBytes < 250_000, `${real.report.jsonBytes} bytes`);
});

test('real data: the big four first, then the Turkish clubs, then the others', () => {
  assert.deepEqual(real.clubs.slice(0, 4).map((c) => c.name), ['Fenerbahçe', 'Galatasaray', 'Beşiktaş', 'Trabzonspor']);
  const turkish = real.clubs.filter((c) => c.stadium.timezone === 'Europe/Istanbul').length;
  assert.ok(real.clubs.slice(0, turkish).every((c) => c.stadium.timezone === 'Europe/Istanbul'));
  const tail = real.clubs.slice(4, turkish).map((c) => fold(c.name));
  assert.deepEqual(tail, [...tail].sort());
});

test('real data: the grounds in Turkey carry no English name, and the English one still finds them', () => {
  for (const { name, stadium } of real.clubs.filter((c) => c.stadium.timezone === 'Europe/Istanbul')) {
    assert.ok(!/stadium|sports complex|\bnew\b|\bcity\b/i.test(stadium.name), `${name}: ${stadium.name}`);
  }
  const saracoglu = real.clubs[0].stadium;
  assert.deepEqual([saracoglu.name, saracoglu.aliases], ['Şükrü Saracoğlu Stadyumu', ['Şükrü Saracoğlu Stadium']]);
});

test('real data: the big clubs have their colours, and no club has two that look alike', () => {
  const missing = real.clubs.filter((c) => !c.colors);
  assert.equal(real.report.clubsWithoutColors.length, missing.length);
  assert.ok(missing.length < real.clubs.length / 4, `${missing.length} clubs without colours`);
  assert.ok(real.clubs.slice(0, 4).every((c) => c.colors?.length >= 2), 'Fenerbahçe, Galatasaray, Beşiktaş, Trabzonspor');
  for (const { id, colors = [] } of real.clubs) {
    assert.ok(colors.every((color, i) => colors.slice(0, i).every((other) => colorDistance(color, other) >= MIN_COLOR_DISTANCE)), id);
  }
});

test('real data: every override still applies and says why', () => {
  assert.ok(real.report.overridesApplied.length >= realOverrides.patches.length);
  for (const patch of realOverrides.patches) assert.ok(patch.reason.length > 40, patch.id);
});

test('real data: the generated files hold the same JSON text and are up to date', () => {
  const clubsJson = path.join(paths.outDir, 'clubs.json');
  assert.equal(fs.readFileSync(clubsJson, 'utf8'), real.json, 'out/clubs.json is out of date: node tools/club-catalog/build.mjs');
  const swift = fs.readFileSync(paths.swiftFile, 'utf8');
  assert.equal(swift, renderSwift(real.json, real.clubs.length));
  assert.equal(extractSwiftJson(swift), real.json);
  assert.ok(!swift.startsWith('\uFEFF') && !swift.includes('\r'));
  if (fs.existsSync(paths.kotlinFile)) {
    const kotlin = fs.readFileSync(paths.kotlinFile, 'utf8');
    assert.equal(kotlin, renderKotlin(real.json, real.clubs.length));
    assert.equal(extractKotlinJson(kotlin), real.json);
    assert.equal(extractKotlinJson(kotlin), extractSwiftJson(swift), 'both platforms embed the identical text');
    assert.ok(!kotlin.startsWith('\uFEFF') && !kotlin.includes('\r'));
  }
});

test('run: writes into the given places, and a second run changes nothing (--check agrees)', () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'club-catalog-'));
  try {
    fs.mkdirSync(path.join(tmp, 'android', 'core', 'src', 'main', 'kotlin'), { recursive: true });
    const temp = defaultPaths(path.join(tmp, 'android'));
    temp.outDir = path.join(tmp, 'out');
    temp.swiftFile = path.join(tmp, 'ios', 'FootballClubs.swift');
    const first = run({ paths: temp });
    assert.equal(first.changed.length, 4);
    const snapshot = [temp.outDir, path.dirname(temp.swiftFile), path.dirname(temp.kotlinFile)]
      .flatMap((dir) => fs.readdirSync(dir).map((f) => [path.join(dir, f), fs.readFileSync(path.join(dir, f), 'utf8')]));
    assert.deepEqual(run({ paths: temp }).changed, []);
    assert.deepEqual(run({ paths: temp, check: true }).changed, []);
    for (const [file, text] of snapshot) assert.equal(fs.readFileSync(file, 'utf8'), text, file);
    // the files are the repo's files: the same text
    assert.equal(fs.readFileSync(path.join(temp.outDir, 'clubs.json'), 'utf8'), real.json);
    assert.equal(fs.readFileSync(temp.swiftFile, 'utf8'), renderSwift(real.json, real.clubs.length));
    // a stale file is noticed
    fs.appendFileSync(temp.swiftFile, '// edited by hand\n');
    assert.deepEqual(run({ paths: temp, check: true }).changed, [temp.swiftFile]);
    // a missing Android core is an error, not a silent skip
    assert.throws(() => run({ paths: { ...temp, androidRoot: path.join(tmp, 'nowhere') } }), /Android core module was not found/);
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true });
  }
});

test('generated text: Swift and Kotlin literals cannot be broken by the JSON', () => {
  assert.ok(!real.json.includes('"""') && !real.json.includes('$') && !real.json.includes('\\#'));
  assert.throws(() => build([shardClub('Q1', 'Cost $5 Spor')]), /"""|\$/);
});
