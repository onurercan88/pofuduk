// Club names -> catalog club ids. The same rules as ClubName.fold + ClubCatalog.lookup in PofudukCore (Swift) and the
// Kotlin port: the app and the Worker must agree on which club a team name is.
//
// The Worker cannot import tools/club-catalog/build.mjs (it uses node:fs), so `fold` is a copy of the algorithm there;
// test/clubs.test.js compares the two for every name and alias of the catalog and a battery of odd strings.

const LEGAL_WORDS = new Set(["fk", "sk", "fc", "as"]);
const LEGAL_PAIRS = new Set(["a s", "s k", "f k", "f c"]);
const MARK = /^\p{Mn}$/u;
const LETTER_OR_DIGIT = /^[\p{L}\p{Nd}]$/u;

/** Plain ASCII text needs none of the Unicode steps: lower case and every non-alphanumeric run becomes one space. */
const ASCII_ONLY = /^[\x00-\x7f]*$/;
const NOT_ASCII_ALNUM = /[^a-z0-9]+/g;

/** The general case, one code point at a time. */
function plainText(text) {
  let lowered = "";
  for (const ch of text) {
    const cp = ch.codePointAt(0);
    if (cp === 0x130) lowered += "i"; // İ
    else if (cp === 0x49) lowered += "\u0131"; // I -> ı
    else lowered += ch.toLowerCase(); // one code point at a time: no look at the neighbours (no final sigma)
  }
  let plain = "";
  for (const ch of lowered.normalize("NFD")) {
    const cp = ch.codePointAt(0);
    if (cp < 0x80) plain += (cp >= 0x61 && cp <= 0x7a) || (cp >= 0x30 && cp <= 0x39) ? ch : " ";
    else if (cp === 0x131) plain += "i"; // ı
    else if (MARK.test(ch)) continue;
    else if (LETTER_OR_DIGIT.test(ch)) plain += ch;
    else plain += " ";
  }
  return plain;
}

/**
 * Turkish lower case (İ -> i, I -> ı; every other letter lower-cased on its own, so a Greek final sigma stays σ), NFD,
 * ı -> i, every non-spacing mark removed, everything that is not a letter or digit becomes a space, runs of spaces
 * collapse, then the words fk sk fc as and the pairs "a s" "s k" "f k" "f c" are dropped when they stand alone,
 * scanning from the left. If dropping would leave nothing the words are kept.
 */
export function fold(name) {
  const text = String(name);
  const plain = ASCII_ONLY.test(text) ? text.toLowerCase().replace(NOT_ASCII_ALNUM, " ") : plainText(text);
  const words = plain.split(" ").filter((w) => w.length > 0);
  const kept = [];
  for (let i = 0; i < words.length;) {
    if (LEGAL_WORDS.has(words[i])) i += 1;
    else if (i + 1 < words.length && LEGAL_PAIRS.has(`${words[i]} ${words[i + 1]}`)) i += 2;
    else { kept.push(words[i]); i += 1; }
  }
  return (kept.length === 0 ? words : kept).join(" ");
}

/** Shortest start of a name that may stand for a whole name (the app's ClubCatalog.minPrefixLength). */
export const MIN_PREFIX_LENGTH = 4;

/** Number of characters as the Swift side counts them for folded text (code points: folded text has no marks). */
function length(text) {
  let n = 0;
  for (const _ of text) n += 1; // eslint-disable-line no-unused-vars
  return n;
}

/** Version of the folded-key data (see buildClubKeys). */
export const KEYS_VERSION = 1;

/**
 * The part of an index that costs CPU: every club name and alias folded once. Result: {version, ids, exact} with
 * ids = the catalog club ids and exact = {foldedName: [ids of the clubs that have that folded name or alias]}, keys sorted.
 * The Worker ships this precomputed (src/club-keys.json, made by scripts/build-club-keys.mjs) because folding about 2,000
 * names takes about 9 ms on a cold isolate and Workers Free allows 10 ms CPU per invocation.
 */
export function buildClubKeys(catalog) {
  const clubs = Array.isArray(catalog?.clubs) ? catalog.clubs : [];
  const ids = new Set();
  const owners = new Map(); // folded key -> [club ids] (a club once per key)
  for (const club of clubs) {
    if (!club || typeof club.id !== "string" || club.id === "") continue;
    ids.add(club.id);
    const seen = new Set();
    const names = [club.name, ...(Array.isArray(club.aliases) ? club.aliases : [])];
    for (const name of names) {
      if (typeof name !== "string") continue;
      const folded = fold(name);
      if (folded === "" || seen.has(folded)) continue;
      seen.add(folded);
      const list = owners.get(folded);
      if (list) list.push(club.id);
      else owners.set(folded, [club.id]);
    }
  }
  const exact = {};
  for (const key of [...owners.keys()].sort()) exact[key] = owners.get(key);
  return { version: KEYS_VERSION, ids: [...ids], exact };
}

/** lookup() over the folded keys; `keysOf` returns the {key: [ids]} object (called on every lookup, so it may be lazy). */
function indexOver(idSet, keysOf) {
  let keyList = null;

  function lookup(name) {
    if (typeof name !== "string") return null;
    const wanted = fold(name);
    if (wanted === "") return null;
    const exact = keysOf();
    if (Object.hasOwn(exact, wanted)) {
      const owners = exact[wanted];
      return owners.length === 1 ? { id: owners[0], approximate: false } : null;
    }
    if (length(wanted) < MIN_PREFIX_LENGTH) return null;
    if (keyList === null) keyList = Object.keys(exact);
    let found = null;
    for (const key of keyList) {
      if (!key.startsWith(wanted)) continue;
      for (const id of exact[key]) {
        if (found !== null && found !== id) return null; // two clubs fit equally well
        found = id;
      }
    }
    return found === null ? null : { id: found, approximate: true };
  }

  return {
    size: idSet.size,
    has: (id) => typeof id === "string" && idSet.has(id),
    lookup,
    match: (name) => lookup(name)?.id ?? null,
  };
}

/**
 * Index over the catalog `{clubs:[{id,name,aliases,...}]}`.
 *   has(id)      is it a catalog club id? (cheap: a Set of the ids, built at once)
 *   lookup(name) {id, approximate} | null
 *   match(name)  the club id | null
 * The folded names are built on the first lookup, not before: answering /next only needs has().
 *
 * lookup: fold the name; exactly one club with that folded name or alias -> it; several -> null (a wrong stadium is
 * worse than none); none: if the folded text has at least MIN_PREFIX_LENGTH characters and exactly one club has a
 * folded name or alias that starts with it -> that club (approximate), else null.
 */
export function createClubIndex(catalog) {
  const clubs = Array.isArray(catalog?.clubs) ? catalog.clubs : [];
  const ids = new Set();
  for (const club of clubs) if (club && typeof club.id === "string" && club.id !== "") ids.add(club.id);
  let exact = null;
  return indexOver(ids, () => (exact ??= buildClubKeys(catalog).exact));
}

/** The same index over precomputed keys (buildClubKeys output): no folding of catalog names at all. */
export function createClubIndexFromKeys(data) {
  const ids = new Set(Array.isArray(data?.ids) ? data.ids.filter((id) => typeof id === "string" && id !== "") : []);
  const exact = data?.exact !== null && typeof data?.exact === "object" ? data.exact : {};
  return indexOver(ids, () => exact);
}

/**
 * Spellings that joined the catalog when apps were already out: folded spelling -> the club's catalog `name`, which every
 * app version knows. The apps find the ground (and which side the favourite club is) by the team's name in their own copy
 * of the catalog, so without this an app older than the alias has the match but no stadium. An entry may go once no app
 * version from before its date is in use. test/clubs.test.js keeps the names equal to the catalog's.
 */
export const LATE_SPELLINGS = Object.freeze({
  "erzurum bb": "Erzurumspor FK", // 2026-12-24, after iOS 1.0.24 and Android 1.0.22
  "torku konyaspor": "Konyaspor", // 2026-12-24, after iOS 1.0.24 and Android 1.0.22
});

/** The team name as /next sends it: the source's own spelling, but for the late ones. */
export function nameForApps(name) {
  if (typeof name !== "string") return name;
  const folded = fold(name);
  return Object.hasOwn(LATE_SPELLINGS, folded) ? LATE_SPELLINGS[folded] : name;
}

const cache = new WeakMap();

/** One index per catalog object and isolate: module-level cache (the Worker builds it on the first lookup only). */
export function getClubIndex(catalog) {
  let index = cache.get(catalog);
  if (!index) {
    index = createClubIndex(catalog);
    cache.set(catalog, index);
  }
  return index;
}
