#!/usr/bin/env node
// Club catalog builder for "Maç Günü": data/*.json (regional shards) + overrides.json + colors.json -> the club table the apps ship.
//
// Outputs (all deterministic; run again and nothing changes):
//   out/clubs.json                                   the shipped JSON (compact, no trailing newline)
//   out/report.json                                  what the build dropped, merged and overrode
//   PofudukCore/Sources/PofudukCore/Data/FootballClubs.swift         iOS: the same JSON text + ClubCatalog.bundled
//   <android>/core/src/main/kotlin/com/pofuduk/core/data/FootballClubs.kt   Android: the same JSON text + ClubCatalog.bundled
//
// Usage: node tools/club-catalog/build.mjs [--android <path to the Android repo>] [--check]
//   --check  writes nothing; exits 1 when a generated file is out of date.
// Plain Node (18+), no dependencies. See README.md.

import { createHash } from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(HERE, '..', '..');
export const DEFAULT_ANDROID_ROOT = 'C:\\Source\\PofudukAndroid';

// ---------------------------------------------------------------------------------------------------------------------
// ClubName.fold: the same rules as ClubName.swift and ClubName.kt (keep the three in step; the tests compare them).
// ---------------------------------------------------------------------------------------------------------------------

const LEGAL_WORDS = new Set(['fk', 'sk', 'fc', 'as']);
const LEGAL_PAIRS = new Set(['a s', 's k', 'f k', 'f c']);

/**
 * Turkish lower case (İ -> i, I -> ı; every other letter lower-cased on its own, so a Greek final sigma stays σ), NFD,
 * ı -> i, every non-spacing mark removed, everything that is not a letter or digit becomes a space, runs of spaces
 * collapse, then the words fk sk fc as and the pairs "a s" "s k" "f k" "f c" are dropped when they stand alone,
 * scanning from the left. If dropping would leave nothing the words are kept.
 */
export function fold(name) {
  let lowered = '';
  for (const ch of String(name)) {
    const cp = ch.codePointAt(0);
    if (cp === 0x130) lowered += 'i'; // İ
    else if (cp === 0x49) lowered += '\u0131'; // I -> ı
    else lowered += ch.toLowerCase(); // one code point at a time: no look at the neighbours (no final sigma)
  }
  let plain = '';
  for (const ch of lowered.normalize('NFD')) {
    if (ch === '\u0131') plain += 'i';
    else if (/^\p{Mn}$/u.test(ch)) continue;
    else if (/^[\p{L}\p{Nd}]$/u.test(ch)) plain += ch;
    else plain += ' ';
  }
  const words = plain.split(' ').filter((w) => w.length > 0);
  const kept = [];
  for (let i = 0; i < words.length;) {
    if (LEGAL_WORDS.has(words[i])) i += 1;
    else if (i + 1 < words.length && LEGAL_PAIRS.has(`${words[i]} ${words[i + 1]}`)) i += 2;
    else { kept.push(words[i]); i += 1; }
  }
  return (kept.length === 0 ? words : kept).join(' ');
}

// ---------------------------------------------------------------------------------------------------------------------
// Countries: bounding boxes (generous: a swapped lat/lon or a wrong country fails, a ground 20 km outside does not)
// and time zones. Box = [latMin, latMax, lonMin, lonMax]; a country may have several boxes (islands).
// ---------------------------------------------------------------------------------------------------------------------

export const COUNTRY_BOXES = {
  AD: [[42.4, 42.7, 1.4, 1.8]],
  AL: [[39.6, 42.7, 19.2, 21.1]],
  AM: [[38.8, 41.4, 43.4, 46.7]],
  AT: [[46.3, 49.1, 9.4, 17.3]],
  AZ: [[38.3, 41.95, 44.7, 51.0]],
  BA: [[42.4, 45.4, 15.6, 19.7]],
  BE: [[49.4, 51.6, 2.5, 6.5]],
  BG: [[41.2, 44.3, 22.3, 28.7]],
  BY: [[51.2, 56.2, 23.1, 32.8]],
  CH: [[45.7, 47.9, 5.9, 10.6]],
  CY: [[34.5, 35.8, 32.2, 34.7]],
  CZ: [[48.5, 51.2, 12.0, 18.9]],
  DE: [[47.2, 55.1, 5.8, 15.1]],
  DK: [[54.4, 57.9, 7.8, 15.4]],
  EE: [[57.4, 59.8, 21.7, 28.3]],
  ES: [[35.0, 44.0, -9.6, 4.6], [27.4, 29.6, -18.4, -13.2]], // mainland + Balearics + Ceuta/Melilla; Canary Islands
  FI: [[59.7, 70.2, 19.0, 31.7]],
  FO: [[61.2, 62.5, -7.8, -6.1]],
  FR: [[41.2, 51.2, -5.5, 9.8]],
  GB: [[49.5, 61.0, -8.8, 2.0]],
  GE: [[41.0, 43.7, 40.0, 46.8]],
  GI: [[36.0, 36.25, -5.45, -5.3]],
  GR: [[34.7, 41.9, 19.3, 28.4]],
  HR: [[42.3, 46.6, 13.4, 19.5]],
  HU: [[45.7, 48.7, 16.0, 23.0]],
  IE: [[51.2, 55.6, -10.8, -5.2]], // the island of Ireland: a League of Ireland club may play in Derry
  IL: [[29.4, 33.4, 34.2, 35.95]],
  IS: [[63.0, 66.8, -24.8, -13.2]],
  IT: [[35.4, 47.2, 6.5, 18.7]],
  KZ: [[40.5, 55.6, 46.4, 87.4]],
  LI: [[47.0, 47.3, 9.4, 9.7]],
  LT: [[53.8, 56.5, 20.9, 26.9]],
  LU: [[49.4, 50.2, 5.7, 6.6]],
  LV: [[55.6, 58.2, 20.9, 28.3]],
  MC: [[43.65, 43.8, 7.3, 7.55]],
  MD: [[45.4, 48.6, 26.5, 30.2]],
  ME: [[41.8, 43.6, 18.3, 20.4]],
  MK: [[40.8, 42.4, 20.4, 23.1]],
  MT: [[35.7, 36.2, 14.1, 14.7]],
  NL: [[50.7, 53.7, 3.2, 7.3]],
  NO: [[57.8, 71.5, 4.2, 31.5]],
  PL: [[48.9, 54.9, 14.0, 24.3]],
  PT: [[36.8, 42.3, -9.7, -6.0], [32.3, 33.3, -17.4, -16.2], [36.8, 39.9, -31.4, -24.8]], // mainland, Madeira, Azores
  RO: [[43.5, 48.4, 20.2, 29.8]],
  RS: [[42.2, 46.3, 18.7, 23.1]],
  SE: [[55.2, 69.2, 10.8, 24.3]],
  SI: [[45.3, 46.95, 13.3, 16.7]],
  SK: [[47.7, 49.7, 16.8, 22.7]],
  SM: [[43.85, 44.05, 12.35, 12.55]],
  TR: [[35.5, 42.5, 25.5, 45.0]],
  UA: [[44.2, 52.5, 22.0, 40.4]],
  XK: [[42.1, 43.3, 20.0, 21.9]],
};

export function insideCountryBox(country, lat, lon) {
  const boxes = COUNTRY_BOXES[country];
  if (!boxes) return false;
  return boxes.some(([latMin, latMax, lonMin, lonMax]) => lat >= latMin && lat <= latMax && lon >= lonMin && lon <= lonMax);
}

/** The default IANA zone of each country. Countries with more than one zone also appear in ZONE_RULES. */
export const COUNTRY_TIMEZONES = {
  AD: 'Europe/Andorra', AL: 'Europe/Tirane', AM: 'Asia/Yerevan', AT: 'Europe/Vienna', AZ: 'Asia/Baku',
  BA: 'Europe/Sarajevo', BE: 'Europe/Brussels', BG: 'Europe/Sofia', BY: 'Europe/Minsk', CH: 'Europe/Zurich',
  CY: 'Asia/Nicosia', CZ: 'Europe/Prague', DE: 'Europe/Berlin', DK: 'Europe/Copenhagen', EE: 'Europe/Tallinn',
  ES: 'Europe/Madrid', FI: 'Europe/Helsinki', FO: 'Atlantic/Faroe', FR: 'Europe/Paris', GB: 'Europe/London',
  GE: 'Asia/Tbilisi', GI: 'Europe/Gibraltar', GR: 'Europe/Athens', HR: 'Europe/Zagreb', HU: 'Europe/Budapest',
  IE: 'Europe/Dublin', IL: 'Asia/Jerusalem', IS: 'Atlantic/Reykjavik', IT: 'Europe/Rome', KZ: 'Asia/Almaty',
  LI: 'Europe/Vaduz', LT: 'Europe/Vilnius', LU: 'Europe/Luxembourg', LV: 'Europe/Riga', MC: 'Europe/Monaco',
  MD: 'Europe/Chisinau', ME: 'Europe/Podgorica', MK: 'Europe/Skopje', MT: 'Europe/Malta', NL: 'Europe/Amsterdam',
  NO: 'Europe/Oslo', PL: 'Europe/Warsaw', PT: 'Europe/Lisbon', RO: 'Europe/Bucharest', RS: 'Europe/Belgrade',
  SE: 'Europe/Stockholm', SI: 'Europe/Ljubljana', SK: 'Europe/Bratislava', SM: 'Europe/San_Marino',
  TR: 'Europe/Istanbul', UA: 'Europe/Kiev', XK: 'Europe/Belgrade', // tzdata has no zone of its own for Kosovo
};

/**
 * Android 8 and 9 never get newer zone data, so only zone names from before 2018 may be shipped: 'Europe/Kyiv' (2022) and
 * 'Asia/Qostanay' (2018) are unknown there, and a ground with an unknown zone has no weather.
 *
 * Countries with several zones: the first rule whose box holds the ground wins, else the country default.
 * Kazakhstan has had one clock (UTC+5) since 2024-03-01; its zones stay separate in tzdata, so the ground picks the
 * tzdata zone of its region (west to east: Aqtau, Atyrau, Oral, Aqtobe with Qostanay, Qyzylorda, else Almaty).
 */
export const ZONE_RULES = {
  ES: [{ zone: 'Atlantic/Canary', box: [27.4, 29.6, -18.4, -13.2] }],
  PT: [
    { zone: 'Atlantic/Azores', box: [36.8, 39.9, -31.4, -24.8] },
    { zone: 'Atlantic/Madeira', box: [32.3, 33.3, -17.4, -16.2] },
  ],
  KZ: [
    { zone: 'Asia/Aqtau', box: [40.5, 45.5, 46.4, 54.0] },
    { zone: 'Asia/Atyrau', box: [45.5, 49.5, 46.4, 54.0] },
    { zone: 'Asia/Oral', box: [49.5, 55.6, 46.4, 54.0] },
    { zone: 'Asia/Aqtobe', box: [46.0, 52.0, 54.0, 62.0] },
    { zone: 'Asia/Aqtobe', box: [50.0, 55.6, 62.0, 68.0] },
    { zone: 'Asia/Qyzylorda', box: [41.0, 47.0, 58.0, 68.0] },
  ],
};

export function isValidTimeZone(zone) {
  if (typeof zone !== 'string' || !/^[A-Za-z_]+(\/[A-Za-z0-9_+-]+)+$/.test(zone)) return false;
  try {
    new Intl.DateTimeFormat('en-US', { timeZone: zone });
    return true;
  } catch {
    return false;
  }
}

/** The IANA zone for a ground; null for a country the table does not know (the build then fails: decide it by hand). */
export function timezoneFor(country, lat, lon) {
  const base = COUNTRY_TIMEZONES[country];
  if (!base) return null;
  for (const rule of ZONE_RULES[country] ?? []) {
    const [latMin, latMax, lonMin, lonMax] = rule.box;
    if (lat >= latMin && lat <= latMax && lon >= lonMin && lon <= lonMax) return rule.zone;
  }
  return base;
}

// ---------------------------------------------------------------------------------------------------------------------
// Reading and checking clubs
// ---------------------------------------------------------------------------------------------------------------------

export class BuildError extends Error {
  constructor(errors) {
    super(`${errors.length} problem${errors.length === 1 ? '' : 's'}:\n  ${errors.join('\n  ')}`);
    this.name = 'BuildError';
    this.errors = errors;
  }
}

const SHARD_ID = /^Q[1-9]\d*$/;
const MANUAL_ID = /^manual:[a-z0-9]+(-[a-z0-9]+)*$/;
const FORBIDDEN_CHARS = /[\p{Cc}\p{Cf}\p{Co}\p{Cn}\p{Cs}]/u;
const CONFIDENCE = new Set(['high', 'medium', 'low']);

export function distanceKm(a, b) {
  const rad = Math.PI / 180;
  const dLat = (b.lat - a.lat) * rad;
  const dLon = (b.lon - a.lon) * rad;
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(a.lat * rad) * Math.cos(b.lat * rad) * Math.sin(dLon / 2) ** 2;
  return 2 * 6371.0088 * Math.asin(Math.min(1, Math.sqrt(h)));
}

function cleanText(value) {
  return value.normalize('NFC').replace(/\s+/g, ' ').trim();
}

/** A club of a shard or a manual club, checked and cleaned; null (with the problems in `errors`) when it is unusable. */
function readClub(raw, where, errors, { manual }) {
  const problems = [];
  const fail = (message) => problems.push(`${where}: ${message}`);
  if (raw === null || typeof raw !== 'object' || Array.isArray(raw)) {
    errors.push(`${where}: not an object`);
    return null;
  }
  const text = (value, label) => {
    if (typeof value !== 'string') { fail(`${label} is not text`); return ''; }
    const cleaned = cleanText(value);
    if (cleaned === '') fail(`${label} is empty`);
    if (FORBIDDEN_CHARS.test(cleaned)) fail(`${label} has a control, format or private-use character: ${JSON.stringify(cleaned)}`);
    return cleaned;
  };
  const id = typeof raw.id === 'string' ? raw.id.trim() : '';
  if (!(manual ? MANUAL_ID : SHARD_ID).test(id)) fail(`id ${JSON.stringify(raw.id)} is not ${manual ? '"manual:<slug>"' : 'a Wikidata item (Q123)'}`);
  const name = text(raw.name, 'name');
  const aliases = [];
  if (raw.aliases !== undefined && raw.aliases !== null) {
    if (!Array.isArray(raw.aliases)) fail('aliases is not a list');
    else raw.aliases.forEach((alias, index) => aliases.push(text(alias, `aliases[${index}]`)));
  }
  const country = typeof raw.country === 'string' ? raw.country.trim() : '';
  if (!/^[A-Z]{2}$/.test(country)) fail(`country ${JSON.stringify(raw.country)} is not an ISO 3166-1 alpha-2 code`);
  else if (!COUNTRY_BOXES[country]) fail(`country ${country} has no bounding box in build.mjs: add it (and its time zone) first`);
  const stadiumRaw = raw.stadium;
  let stadium = { name: '', lat: NaN, lon: NaN };
  if (stadiumRaw === null || typeof stadiumRaw !== 'object' || Array.isArray(stadiumRaw)) fail('stadium is not an object');
  else {
    stadium = { name: text(stadiumRaw.name, 'stadium.name'), lat: stadiumRaw.lat, lon: stadiumRaw.lon };
    if (typeof stadium.lat !== 'number' || !Number.isFinite(stadium.lat) || stadium.lat < -90 || stadium.lat > 90) fail(`stadium.lat ${JSON.stringify(stadiumRaw.lat)} is not a number in -90..90`);
    if (typeof stadium.lon !== 'number' || !Number.isFinite(stadium.lon) || stadium.lon < -180 || stadium.lon > 180) fail(`stadium.lon ${JSON.stringify(stadiumRaw.lon)} is not a number in -180..180`);
  }
  let timezone;
  if (raw.timezone !== undefined) {
    if (typeof raw.timezone === 'string' && isValidTimeZone(raw.timezone.trim())) timezone = raw.timezone.trim();
    else fail(`timezone ${JSON.stringify(raw.timezone)} is not an IANA zone this Node knows`);
  }
  if (raw.confidence !== undefined && !CONFIDENCE.has(raw.confidence)) fail(`confidence ${JSON.stringify(raw.confidence)} is not high, medium or low`);
  errors.push(...problems);
  if (problems.length > 0) return null;
  return {
    id, name, aliases, country, stadium, timezone,
    confidence: raw.confidence ?? 'high', note: typeof raw.note === 'string' ? raw.note : '', origin: where.split('#')[0],
  };
}

function summarize(club) {
  return `${club.name} [${club.country}] ${club.stadium.name} ${club.stadium.lat},${club.stadium.lon}${club.timezone ? ` ${club.timezone}` : ''}`;
}

// ---------------------------------------------------------------------------------------------------------------------
// Club colours (colors.json): Pofuduk's scarf on the match-day screen
// ---------------------------------------------------------------------------------------------------------------------

/** Two colours of a club nearer than this look like one on a scarf (navy and royal blue: 0.13, two shades of royal blue: 0.06). */
export const MIN_COLOR_DISTANCE = 0.08;

/** How different two "#RRGGBB" colours look: their distance in OKLab, 0 (the same) to 1 (black and white). */
export function colorDistance(a, b) {
  const lab = (hex) => {
    const [r, g, bl] = [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16) / 255)
      .map((v) => (v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4));
    const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * bl);
    const m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * bl);
    const s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * bl);
    return [
      0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
      1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
      0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
    ];
  };
  const [p, q] = [lab(a), lab(b)];
  return Math.hypot(p[0] - q[0], p[1] - q[1], p[2] - q[2]);
}

/** colors.json, checked: club id -> its one to three colours ("#RRGGBB", upper case). Problems go to `errors`. */
function readColors(file, clubs, errors) {
  const byId = new Map();
  for (const key of Object.keys(file)) if (!key.startsWith('_') && key !== 'colors') errors.push(`colors.json: unknown section "${key}"`);
  if (file.colors === undefined) return byId;
  if (file.colors === null || typeof file.colors !== 'object' || Array.isArray(file.colors)) { errors.push('colors.json: "colors" is not a map'); return byId; }
  const names = new Map(clubs.map((club) => [club.id, club.name]));
  for (const [id, entry] of Object.entries(file.colors)) {
    const where = `colors.json ${id}${names.has(id) ? ` ${names.get(id)}` : ''}`;
    if (!names.has(id)) { errors.push(`${where}: no such club (stale entry?)`); continue; }
    const list = entry?.colors;
    if (typeof entry?.source !== 'string' || entry.source.trim() === '') errors.push(`${where}: "source" is required`);
    if (!Array.isArray(list) || list.length < 1 || list.length > 3) { errors.push(`${where}: "colors" is not a list of one to three`); continue; }
    const bad = list.filter((color) => typeof color !== 'string' || !/^#[0-9A-Fa-f]{6}$/.test(color));
    if (bad.length > 0) { errors.push(`${where}: ${bad.map((color) => JSON.stringify(color)).join(', ')} is not "#RRGGBB"`); continue; }
    const colors = list.map((color) => color.toUpperCase());
    colors.forEach((color, i) => colors.slice(0, i).forEach((other) => {
      if (colorDistance(color, other) < MIN_COLOR_DISTANCE) errors.push(`${where}: ${other} and ${color} look alike on a scarf: keep one of them`);
    }));
    byId.set(id, colors);
  }
  return byId;
}

// ---------------------------------------------------------------------------------------------------------------------
// The build
// ---------------------------------------------------------------------------------------------------------------------

const PATCH_KEYS = new Set(['id', 'set', 'addAliases', 'removeAliases', 'reason']);
const SET_KEYS = new Set(['name', 'country', 'timezone', 'stadium']);
const MANUAL_KEYS = new Set(['id', 'name', 'aliases', 'country', 'stadium', 'timezone', 'reason']);

function compareText(a, b) {
  return a < b ? -1 : a > b ? 1 : 0;
}

/**
 * @param shards    [{ file, data }] in the order they are read (the first one wins a duplicate id); data = parsed shard JSON
 * @param overrides parsed overrides.json (patches, manualClubs, removeClubs, pinFirst)
 * @param colorFile parsed colors.json ({ colors: { "<club id>": { colors, source } } })
 * @returns { clubs, json, report } where clubs have the shipped shape and json is their compact text
 */
export function buildCatalog(shards, overrides = {}, colorFile = {}) {
  const errors = [];
  const report = {
    clubCount: 0,
    clubsPerCountry: {},
    droppedAliases: [],
    redundantAliasesRemoved: 0,
    mergedDuplicates: [],
    overridesApplied: [],
    clubsWithoutColors: [],
    jsonBytes: 0,
  };

  // 1. read the shards
  const byId = new Map();
  for (const shard of shards) {
    const list = shard.data?.clubs;
    if (!Array.isArray(list)) { errors.push(`${shard.file}: "clubs" is not a list`); continue; }
    list.forEach((raw, index) => {
      const club = readClub(raw, `${shard.file}#${index}${typeof raw?.id === 'string' ? ` ${raw.id}` : ''}`, errors, { manual: false });
      if (!club) return;
      const earlier = byId.get(club.id);
      if (!earlier) { byId.set(club.id, club); return; }
      if (earlier.origin === club.origin) errors.push(`${shard.file}: id ${club.id} (${club.name}) appears twice in the same shard`);
      else if (earlier.country === club.country && distanceKm(earlier.stadium, club.stadium) <= 0.5) {
        // the same club in two shards (e.g. Vaduz: Swiss league and Liechtenstein): the first shard's entry stays
        earlier.aliases.push(club.name, ...club.aliases);
        report.mergedDuplicates.push({ id: club.id, kept: earlier.name, keptFrom: earlier.origin, mergedFrom: club.origin, mergedName: club.name });
      } else {
        errors.push(`${club.id}: "${earlier.name}" (${earlier.origin}) and "${club.name}" (${club.origin}) have the same id but a different country or a ground more than 500 m apart`);
      }
    });
  }

  // 2. overrides
  for (const key of Object.keys(overrides)) {
    if (!key.startsWith('_') && !['patches', 'manualClubs', 'removeClubs', 'stadiumNames', 'pinFirst'].includes(key)) errors.push(`overrides.json: unknown section "${key}"`);
  }
  const needReason = (item, where) => {
    if (typeof item?.reason !== 'string' || item.reason.trim() === '') { errors.push(`${where}: "reason" is required`); return false; }
    return true;
  };
  (overrides.removeClubs ?? []).forEach((item, index) => {
    const where = `overrides.removeClubs[${index}]`;
    if (!needReason(item, where)) return;
    const club = byId.get(item.id);
    if (!club) { errors.push(`${where}: no club ${item.id} (stale override?)`); return; }
    byId.delete(item.id);
    report.overridesApplied.push(`remove ${club.id} ${club.name}: ${item.reason.trim()}`);
  });
  (overrides.patches ?? []).forEach((patch, index) => {
    const where = `overrides.patches[${index}]`;
    if (!needReason(patch, where)) return;
    for (const key of Object.keys(patch)) if (!PATCH_KEYS.has(key)) errors.push(`${where}: unknown key "${key}"`);
    const club = byId.get(patch.id);
    if (!club) { errors.push(`${where}: no club ${patch.id} (stale override?)`); return; }
    const before = summarize(club) + JSON.stringify(club.aliases);
    const edit = {
      id: club.id, name: club.name, country: club.country, timezone: club.timezone,
      aliases: [...club.aliases], stadium: { ...club.stadium },
    };
    const set = patch.set ?? {};
    for (const key of Object.keys(set)) if (!SET_KEYS.has(key)) errors.push(`${where}: unknown "set" key "${key}"`);
    for (const key of ['name', 'country', 'timezone']) if (set[key] !== undefined) edit[key] = set[key];
    if (set.stadium !== undefined) edit.stadium = { ...edit.stadium, ...set.stadium };
    if (patch.addAliases !== undefined) {
      if (!Array.isArray(patch.addAliases)) errors.push(`${where}: addAliases is not a list`);
      else edit.aliases.push(...patch.addAliases);
    }
    if (patch.removeAliases !== undefined) {
      if (!Array.isArray(patch.removeAliases)) errors.push(`${where}: removeAliases is not a list`);
      else {
        for (const alias of patch.removeAliases) {
          const key = typeof alias === 'string' ? fold(alias) : '';
          const left = edit.aliases.filter((a) => fold(a) !== key);
          if (left.length === edit.aliases.length) errors.push(`${where}: ${club.id} has no alias "${alias}" to remove (stale override?)`);
          edit.aliases = left;
        }
      }
    }
    const problems = [];
    const checked = readClub(edit, `${where} (${club.id})`, problems, { manual: false });
    if (!checked) { errors.push(...problems); return; }
    checked.confidence = club.confidence;
    checked.note = club.note;
    checked.origin = club.origin;
    byId.set(club.id, checked);
    const after = summarize(checked) + JSON.stringify(checked.aliases);
    report.overridesApplied.push(`${club.id} ${club.name}: ${after === before ? 'restates the shard (no change today)' : 'changed'} - ${patch.reason.trim()}`);
  });
  (overrides.manualClubs ?? []).forEach((item, index) => {
    const where = `overrides.manualClubs[${index}]`;
    if (!needReason(item, where)) return;
    for (const key of Object.keys(item)) if (!MANUAL_KEYS.has(key)) errors.push(`${where}: unknown key "${key}"`);
    const club = readClub(item, `${where} ${item?.id ?? ''}`.trim(), errors, { manual: true });
    if (!club) return;
    if (byId.has(club.id)) { errors.push(`${where}: id ${club.id} is used twice`); return; }
    club.origin = 'overrides.json';
    byId.set(club.id, club);
    report.overridesApplied.push(`manual club ${club.id} ${club.name}: ${item.reason.trim()}`);
  });

  let clubs = [...byId.values()];
  for (const club of clubs) club.stadium.aliases = [];
  if (overrides.stadiumNames !== undefined && needReason(overrides.stadiumNames, 'overrides.stadiumNames')) {
    for (const key of Object.keys(overrides.stadiumNames)) if (!['names', 'reason'].includes(key)) errors.push(`overrides.stadiumNames: unknown key "${key}"`);
    const { names } = overrides.stadiumNames;
    const isMap = names !== null && typeof names === 'object' && !Array.isArray(names);
    if (!isMap) errors.push('overrides.stadiumNames: "names" is not a map');
    // The shown name of a ground; the shard's name stays findable as an alias of the ground.
    for (const [from, to] of Object.entries(isMap ? names : {})) {
      const where = `overrides.stadiumNames ${JSON.stringify(from)}`;
      const shown = typeof to === 'string' ? cleanText(to) : '';
      if (shown === '' || FORBIDDEN_CHARS.test(shown)) { errors.push(`${where}: ${JSON.stringify(to)} is not a usable name`); continue; }
      const grounds = clubs.filter((club) => club.stadium.name === from);
      if (grounds.length === 0) { errors.push(`${where}: no club plays in a ground of this name (stale override?)`); continue; }
      if (fold(from) === fold(shown)) { errors.push(`${where}: folds like its new name, nothing to rename`); continue; }
      for (const club of grounds) club.stadium = { ...club.stadium, name: shown, aliases: [from] };
      report.overridesApplied.push(`ground ${from}: shown as ${shown} (${grounds.map((club) => club.id).join(', ')})`);
    }
  }

  // 3. the ground must be inside its country; the same stadium name must mean the same place
  for (const club of clubs) {
    if (!insideCountryBox(club.country, club.stadium.lat, club.stadium.lon)) {
      errors.push(`${club.id} ${club.name}: ground ${club.stadium.lat},${club.stadium.lon} is outside the bounding box of ${club.country}`);
    }
  }
  const stadiumsByKey = new Map();
  for (const club of clubs) {
    for (const key of new Set([club.stadium.name, ...club.stadium.aliases].map(fold))) {
      if (!stadiumsByKey.has(key)) stadiumsByKey.set(key, []);
      stadiumsByKey.get(key).push(club);
    }
  }
  for (const [key, group] of stadiumsByKey) {
    if (group.some((club) => distanceKm(group[0].stadium, club.stadium) > 1)) {
      errors.push(`stadium name "${key}" is used for places more than 1 km apart (${group.map((c) => `${c.id} ${c.name}`).join(', ')}): ClubCatalog.stadium(named:) would pick the wrong one; make the names unique`);
    }
  }

  // 4. aliases: no empty keys, no repeats of the club's own keys
  for (const club of clubs) {
    const nameKey = fold(club.name);
    if (nameKey === '') { errors.push(`${club.id}: the name ${JSON.stringify(club.name)} folds to nothing`); continue; }
    const seen = new Set([nameKey]);
    const kept = [];
    for (const alias of club.aliases) {
      const key = fold(alias);
      if (key === '') {
        report.droppedAliases.push({ id: club.id, club: club.name, alias, key, reason: 'the alias folds to nothing' });
      } else if (seen.has(key)) {
        report.redundantAliasesRemoved += 1;
      } else {
        seen.add(key);
        kept.push(alias);
      }
    }
    club.aliases = kept;
  }

  // 5. collisions: one folded key must mean one club. The alias goes, never the club.
  const owners = new Map(); // key -> [{ club, isName }]
  const addKey = (key, club, isName) => {
    if (!owners.has(key)) owners.set(key, []);
    owners.get(key).push({ club, isName });
  };
  for (const club of clubs) {
    if (fold(club.name) === '') continue;
    addKey(fold(club.name), club, true);
    for (const alias of club.aliases) addKey(fold(alias), club, false);
  }
  for (const [key, list] of [...owners].sort((a, b) => compareText(a[0], b[0]))) {
    if (new Set(list.map((o) => o.club.id)).size < 2) continue;
    const nameOwners = list.filter((o) => o.isName);
    if (nameOwners.length >= 2) {
      errors.push(`the names of ${nameOwners.map((o) => `${o.club.id} "${o.club.name}"`).join(' and ')} fold to the same key "${key}": rename one (overrides.json patch "set.name") or remove one`);
      continue;
    }
    const keeper = nameOwners[0]?.club ?? null;
    for (const { club } of list) {
      if (club === keeper) continue;
      const alias = club.aliases.find((a) => fold(a) === key);
      if (alias === undefined) continue;
      club.aliases = club.aliases.filter((a) => a !== alias);
      report.droppedAliases.push({
        id: club.id, club: club.name, alias, key,
        reason: keeper
          ? `same key as the name of ${keeper.id} "${keeper.name}"`
          : `same key as an alias of ${list.filter((o) => o.club !== club).map((o) => `${o.club.id} "${o.club.name}"`).join(', ')} (nobody's name)`,
      });
    }
  }

  // 6. time zones
  for (const club of clubs) {
    const zone = club.timezone ?? timezoneFor(club.country, club.stadium.lat, club.stadium.lon);
    if (!zone) errors.push(`${club.id} ${club.name}: country ${club.country} has no time zone in build.mjs`);
    else if (!isValidTimeZone(zone)) errors.push(`${club.id} ${club.name}: time zone ${zone} is not valid`);
    else club.timezone = zone;
  }

  // 7. order: pinned clubs, then the other Turkish clubs, then the rest; each group by folded name
  const pinned = [];
  const pin = overrides.pinFirst;
  if (pin !== undefined) {
    if (needReason(pin, 'overrides.pinFirst') && Array.isArray(pin.ids)) {
      for (const id of pin.ids) {
        const club = clubs.find((c) => c.id === id);
        if (!club) errors.push(`overrides.pinFirst: no club ${id} (stale override?)`);
        else if (pinned.includes(club)) errors.push(`overrides.pinFirst: ${id} is listed twice`);
        else pinned.push(club);
      }
      report.overridesApplied.push(`pin first ${pinned.map((c) => c.name).join(', ')}: ${pin.reason.trim()}`);
    } else if (!Array.isArray(pin.ids)) errors.push('overrides.pinFirst: "ids" is not a list');
  }
  const rest = clubs.filter((c) => !pinned.includes(c));
  const byName = (a, b) => compareText(fold(a.name), fold(b.name)) || compareText(a.id, b.id);
  clubs = [
    ...pinned,
    ...rest.filter((c) => c.country === 'TR').sort(byName),
    ...rest.filter((c) => c.country !== 'TR').sort(byName),
  ];

  // 8. colours
  const colorsById = readColors(colorFile, clubs, errors);
  report.clubsWithoutColors = clubs.filter((club) => !colorsById.has(club.id)).map((club) => `${club.id} ${club.name}`);

  if (errors.length > 0) throw new BuildError(errors);

  // 9. the shipped shape
  const shipped = clubs.map((club) => ({
    id: club.id,
    name: club.name,
    aliases: club.aliases,
    ...(colorsById.has(club.id) ? { colors: colorsById.get(club.id) } : {}),
    stadium: {
      name: club.stadium.name,
      ...(club.stadium.aliases.length > 0 ? { aliases: club.stadium.aliases } : {}),
      lat: Number(club.stadium.lat.toFixed(5)),
      lon: Number(club.stadium.lon.toFixed(5)),
      timezone: club.timezone,
    },
  }));
  const json = JSON.stringify({ clubs: shipped });
  if (json.includes('"""') || json.includes('$') || json.includes('\\#')) {
    throw new BuildError(['the JSON has """, $ or \\#, which the Swift/Kotlin string literals of the generated files cannot hold as they are']);
  }
  const perCountry = {};
  for (const club of clubs) perCountry[club.country] = (perCountry[club.country] ?? 0) + 1;
  report.clubCount = clubs.length;
  report.clubsPerCountry = Object.fromEntries(Object.entries(perCountry).sort((a, b) => compareText(a[0], b[0])));
  report.droppedAliases.sort((a, b) => compareText(a.id, b.id) || compareText(a.alias, b.alias));
  report.mergedDuplicates.sort((a, b) => compareText(a.id, b.id));
  report.overridesApplied.sort(compareText);
  report.jsonBytes = Buffer.byteLength(json, 'utf8');
  return { clubs: shipped, json, report };
}

// ---------------------------------------------------------------------------------------------------------------------
// The generated Swift and Kotlin files: one club per source line, the JSON text is the same on both platforms.
// ---------------------------------------------------------------------------------------------------------------------

/** The JSON split into lines at club boundaries; joined without a separator they give the JSON text again. */
export function jsonLines(json) {
  const { clubs } = JSON.parse(json);
  return ['{"clubs":[', ...clubs.map((club, i) => JSON.stringify(club) + (i < clubs.length - 1 ? ',' : '')), ']}'];
}

function fingerprint(json) {
  return createHash('sha256').update(json, 'utf8').digest('hex').slice(0, 12);
}

export function renderSwift(json, clubCount) {
  const lines = jsonLines(json);
  if (lines.join('') !== json) throw new Error('jsonLines does not give the JSON back');
  return `// GENERATED FILE - do not edit by hand.
// Source: tools/club-catalog (build.mjs reads data/*.json, overrides.json and colors.json). Regenerate: node tools/club-catalog/build.mjs
// ${clubCount} clubs, sha256 ${fingerprint(json)}. The Android core embeds the identical JSON text (core/.../data/FootballClubs.kt).

import Foundation

public extension ClubCatalog {
    /// The club table that ships with the app. A table that does not decode is a bug in the build, not something to
    /// recover from at run time, so it stops here with a message; \`MatchDayCatalogDataTests\` makes sure it never does.
    static let bundled: ClubCatalog = {
        guard let data = FootballClubsData.json.data(using: .utf8) else {
            preconditionFailure("FootballClubs.swift: the bundled club catalog is not UTF-8 text")
        }
        do {
            return try ClubCatalog.decode(from: data)
        } catch {
            preconditionFailure("FootballClubs.swift: the bundled club catalog does not decode (\\(error)); run node tools/club-catalog/build.mjs")
        }
    }()
}

enum FootballClubsData {
    /// \`{"clubs":[{"id","name","aliases","colors"?,"stadium":{"name","aliases"?,"lat","lon","timezone"}}]}\`, compact. One club per source line:
    /// each line but the last ends in \`\\#\`, which joins it to the next without a line break.
    static let json = #"""
${lines.map((line, i) => (i < lines.length - 1 ? `${line}\\#` : line)).join('\n')}
"""#
}
`;
}

export function renderKotlin(json, clubCount) {
  const lines = jsonLines(json);
  if (lines.join('') !== json) throw new Error('jsonLines does not give the JSON back');
  return `// GENERATED FILE - do not edit by hand.
// Source: tools/club-catalog in the WeatherTalking repo (build.mjs reads data/*.json, overrides.json and colors.json). Regenerate there: node tools/club-catalog/build.mjs
// ${clubCount} clubs, sha256 ${fingerprint(json)}. iOS embeds the identical JSON text (PofudukCore/Data/FootballClubs.swift).
package com.pofuduk.core.data

import com.pofuduk.core.matchday.ClubCatalog

/**
 * The club table that ships with the app. A table that does not decode is a bug in the build, not something to recover
 * from at run time, so it stops here with a message; \`MatchDayCatalogDataTest\` makes sure it never does.
 */
val ClubCatalog.Companion.bundled: ClubCatalog
    get() = bundledCatalog

private val bundledCatalog: ClubCatalog by lazy {
    try {
        ClubCatalog.decode(FootballClubsData.json)
    } catch (e: Exception) {
        throw IllegalStateException("FootballClubs.kt: the bundled club catalog does not decode; run node tools/club-catalog/build.mjs", e)
    }
}

internal object FootballClubsData {
    /** \`{"clubs":[{"id","name","aliases","colors"?,"stadium":{"name","aliases"?,"lat","lon","timezone"}}]}\`, compact. One club per source line, joined without a separator. */
    val json: String = listOf(
        // BEGIN JSON
${lines.map((line) => `        """${line}""",`).join('\n')}
        // END JSON
    ).joinToString("")
}
`;
}

/** The JSON text out of a generated Swift file (used by the tests: both platforms must hold the same text). */
export function extractSwiftJson(source) {
  const start = source.indexOf('static let json = #"""\n');
  const end = source.lastIndexOf('\n"""#');
  if (start < 0 || end < 0) throw new Error('no embedded JSON in the Swift file');
  return source.slice(start + 'static let json = #"""\n'.length, end).replaceAll('\\#\n', '');
}

/** The JSON text out of a generated Kotlin file. */
export function extractKotlinJson(source) {
  const start = source.indexOf('// BEGIN JSON');
  const end = source.indexOf('// END JSON');
  if (start < 0 || end < 0) throw new Error('no embedded JSON in the Kotlin file');
  return [...source.slice(start, end).matchAll(/"""([\s\S]*?)"""/g)].map((m) => m[1]).join('');
}

// ---------------------------------------------------------------------------------------------------------------------
// Files
// ---------------------------------------------------------------------------------------------------------------------

export function loadShards(dataDir) {
  return fs.readdirSync(dataDir)
    .filter((file) => file.endsWith('.json'))
    .sort(compareText)
    .map((file) => {
      const raw = fs.readFileSync(path.join(dataDir, file));
      if (raw[0] === 0xef && raw[1] === 0xbb && raw[2] === 0xbf) throw new BuildError([`${file}: starts with a byte order mark`]);
      try {
        return { file, data: JSON.parse(raw.toString('utf8')) };
      } catch (e) {
        throw new BuildError([`${file}: not valid JSON (${e.message})`]);
      }
    });
}

/** overrides.json or colors.json; {} when there is no such file. */
export function loadJson(file) {
  if (!fs.existsSync(file)) return {};
  try {
    return JSON.parse(fs.readFileSync(file, 'utf8'));
  } catch (e) {
    throw new BuildError([`${path.basename(file)}: not valid JSON (${e.message})`]);
  }
}

export function defaultPaths(androidRoot = DEFAULT_ANDROID_ROOT) {
  return {
    dataDir: path.join(HERE, 'data'),
    overridesFile: path.join(HERE, 'overrides.json'),
    colorsFile: path.join(HERE, 'colors.json'),
    outDir: path.join(HERE, 'out'),
    swiftFile: path.join(REPO_ROOT, 'PofudukCore', 'Sources', 'PofudukCore', 'Data', 'FootballClubs.swift'),
    kotlinFile: path.join(androidRoot, 'core', 'src', 'main', 'kotlin', 'com', 'pofuduk', 'core', 'data', 'FootballClubs.kt'),
    androidRoot,
  };
}

function writeIfChanged(file, text) {
  if (fs.existsSync(file) && fs.readFileSync(file, 'utf8') === text) return false;
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, text, 'utf8'); // UTF-8, no byte order mark, LF
  return true;
}

/**
 * Reads, builds and writes (or, with `check`, only compares). Returns { report, changed: [files] }.
 * `paths` as from defaultPaths(); tests give temporary ones.
 */
export function run({ paths, check = false }) {
  const { json, report } = buildCatalog(loadShards(paths.dataDir), loadJson(paths.overridesFile), loadJson(paths.colorsFile));
  if (!fs.existsSync(path.join(paths.androidRoot, 'core', 'src', 'main', 'kotlin'))) {
    throw new BuildError([`the Android core module was not found under ${paths.androidRoot} (pass --android <path to the Android repo>)`]);
  }
  const files = [
    [path.join(paths.outDir, 'clubs.json'), json],
    [path.join(paths.outDir, 'report.json'), `${JSON.stringify(report, null, 2)}\n`],
    [paths.swiftFile, renderSwift(json, report.clubCount)],
    [paths.kotlinFile, renderKotlin(json, report.clubCount)],
  ];
  const changed = [];
  for (const [file, text] of files) {
    if (check) {
      if (!fs.existsSync(file) || fs.readFileSync(file, 'utf8') !== text) changed.push(file);
    } else if (writeIfChanged(file, text)) {
      changed.push(file);
    }
  }
  return { report, changed };
}

function main(argv) {
  let android = DEFAULT_ANDROID_ROOT;
  let check = false;
  for (let i = 0; i < argv.length; i += 1) {
    if (argv[i] === '--android' && argv[i + 1]) { android = argv[i + 1]; i += 1; }
    else if (argv[i] === '--check') check = true;
    else { console.error(`unknown argument ${argv[i]}\nusage: node build.mjs [--android <path>] [--check]`); return 2; }
  }
  try {
    const { report, changed } = run({ paths: defaultPaths(path.resolve(android)), check });
    for (const drop of report.droppedAliases) console.log(`dropped alias "${drop.alias}" of ${drop.id} ${drop.club}: ${drop.reason}`);
    for (const merge of report.mergedDuplicates) console.log(`merged duplicate ${merge.id}: kept "${merge.kept}" (${merge.keptFrom}), also listed as "${merge.mergedName}" in ${merge.mergedFrom}`);
    console.log(JSON.stringify({ clubCount: report.clubCount, clubsPerCountry: report.clubsPerCountry, clubsWithoutColors: report.clubsWithoutColors.length, jsonBytes: report.jsonBytes }));
    if (check) {
      if (changed.length > 0) { console.error(`out of date:\n  ${changed.join('\n  ')}\nrun: node tools/club-catalog/build.mjs`); return 1; }
      console.log('generated files are up to date');
    } else {
      console.log(changed.length > 0 ? `written:\n  ${changed.join('\n  ')}` : 'nothing changed');
    }
    return 0;
  } catch (e) {
    if (e instanceof BuildError) { console.error(e.message); return 1; }
    throw e;
  }
}

if (process.argv[1] && pathToFileURL(path.resolve(process.argv[1])).href === import.meta.url) {
  process.exitCode = main(process.argv.slice(2));
}
