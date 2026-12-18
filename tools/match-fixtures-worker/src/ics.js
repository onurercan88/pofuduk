// Calendar (ICS, RFC 5545) fixture parser of the fixtures Worker. A JavaScript port of IcsFixtureParser in PofudukCore
// (Swift) and the Android core (Kotlin): same line rules, same SUMMARY / DTSTART / TEXT-escape rules, same sort order.
// One pass over the text with native searches (indexOf) and char codes, no regular expression: Workers Free gives a
// request only ~10 ms of CPU, and a season file holds a couple of thousand events. A line that is not one of the six
// properties the parser needs (BEGIN, END, SUMMARY, LOCATION, UID, DTSTART), and the folded lines after it, are skipped
// without building a string for their value.
//
// Differences from the Swift/Kotlin parser (all on purpose, listed in the README):
//   - A local time without "Z" (floating, or with a TZID) is SKIPPED and counted: the Worker does not resolve time
//     zones, the feeds are UTC. Swift/Kotlin resolve a zone they know.
//   - Years below 1000 are rejected (dates.js), Swift/Kotlin accept 1..9999.
//   - Fixtures are ordered by UTF-16 code units (like Kotlin); Swift orders by Unicode scalars (only differs for
//     characters beyond the BMP).
//   - The result also says how many events were skipped.
//
// Never throws on bad text: whatever cannot be read is skipped.

import { isValidDate, formatDate } from "./dates.js";

const TAB = 0x09, LF = 0x0A, CR = 0x0D, SPACE = 0x20, QUOTE = 0x22, CLOSE = 0x29, COMMA = 0x2C, HYPHEN = 0x2D;
const COLON = 0x3A, SEMICOLON = 0x3B, BACKSLASH = 0x5C, BOM = 0xFEFF;

// ---- character sets of Foundation (what the Swift and Kotlin parsers trim) --------------------------------------

/** `CharacterSet.whitespaces`: the Unicode space separators (Zs) and the tab. */
function isInlineSpace(c) {
  return c === SPACE || c === TAB || c === 0xA0 || c === 0x1680 || (c >= 0x2000 && c <= 0x200A)
    || c === 0x202F || c === 0x205F || c === 0x3000;
}

/** `CharacterSet.whitespacesAndNewlines`: inline spaces plus U+000A..U+000D, U+0085, U+2028 and U+2029. */
function isSpaceOrNewline(c) {
  return isInlineSpace(c) || (c >= LF && c <= CR) || c === 0x85 || c === 0x2028 || c === 0x2029;
}

function trimWith(text, isTrimmed) {
  let from = 0;
  let to = text.length;
  while (from < to && isTrimmed(text.charCodeAt(from))) from++;
  while (to > from && isTrimmed(text.charCodeAt(to - 1))) to--;
  return from === 0 && to === text.length ? text : text.slice(from, to);
}

/** Like Swift's `trimmingCharacters(in: .whitespacesAndNewlines)` (not like String.prototype.trim: U+FEFF stays). */
export function trimSpacesAndNewlines(text) {
  return trimWith(text, isSpaceOrNewline);
}

// ---- shared by the ICS and Odds parsers -----------------------------------------------------------------------------

/**
 * Orders {key, fixture} entries by key (epoch seconds of the kick-off, or of 00:00 UTC of a date-only day), then home,
 * away and id (UTF-16 code unit order). The entry list is sorted in place; the fixtures come back in that order.
 */
export function sortedFixtures(entries) {
  entries.sort((a, b) => {
    if (a.key !== b.key) return a.key < b.key ? -1 : 1;
    const x = a.fixture;
    const y = b.fixture;
    if (x.home !== y.home) return x.home < y.home ? -1 : 1;
    if (x.away !== y.away) return x.away < y.away ? -1 : 1;
    if (x.id !== y.id) return x.id < y.id ? -1 : 1;
    return 0;
  });
  const fixtures = new Array(entries.length);
  for (let i = 0; i < entries.length; i++) fixtures[i] = entries[i].fixture;
  return fixtures;
}

// ---- parsing -----------------------------------------------------------------------------------------------------------

/**
 * Every VEVENT with a readable "Home - Away" SUMMARY and a readable UTC or date-only DTSTART.
 * Returns {fixtures, skipped}: `skipped` is the number of VEVENT blocks that gave no fixture (no or unreadable SUMMARY
 * or DTSTART, a local time without "Z", an event cut off before its END:VEVENT or restarted by the next BEGIN:VEVENT).
 * Fixtures: {id, competition, uefa, home, away, kickoffUtc, dateOnly, venueName, finished}; exactly one of kickoffUtc
 * ("YYYY-MM-DDTHH:mm:ssZ") and dateOnly ("YYYY-MM-DD") is set. A start at exactly 00:00:00 UTC is a placeholder:
 * date only. Sorted by (kick-off or midnight of the day, home, away, id).
 */
export function parseIcs(text, options) {
  const competition = typeof options?.competition === "string" ? options.competition : null;
  const uefa = options?.uefa === true;
  const reader = new EventReader(competition, uefa);
  if (typeof text === "string") readLines(text, reader);
  return { fixtures: sortedFixtures(reader.found), skipped: reader.begun - reader.found.length };
}

const NONE = 0, BEGIN = 1, END = 2, SUMMARY = 3, LOCATION = 4, UID = 5, DTSTART = 6;

function kindOfUpperName(name) {
  switch (name) {
    case "BEGIN": return BEGIN;
    case "END": return END;
    case "SUMMARY": return SUMMARY;
    case "LOCATION": return LOCATION;
    case "UID": return UID;
    case "DTSTART": return DTSTART;
    default: return NONE;
  }
}

/**
 * Which property the name s[from, nameEnd) is, in any letter case (NONE for every other name). Full Unicode case
 * mapping, like uppercased() in Swift, so "dtſtart" and "uıd" count too. Case mapping never shortens a name and none of
 * the six is longer than 8, so a longer name is not one of them.
 */
function kindOfName(s, from, nameEnd) {
  const length = nameEnd - from;
  return length > 8 ? NONE : kindOfUpperName(s.slice(from, nameEnd).toUpperCase());
}

// Results of the general path (module-level so the hot loop allocates nothing; the parser is not re-entrant).
let nameEndFound = -1;
let nextLineStart = 0;

/**
 * The general path, character by character: "NAME;PARAM=x:value", the name ends at the first ';' or ':' that is not
 * inside quotes, the value starts after the first ':' outside quotes. Looks at s[from, to) and returns the index of that
 * colon, -1 when there is none (the rest of the line may still come from a continuation line). Sets nameEndFound.
 */
function scanName(s, from, to) {
  let nameEnd = -1;
  let colon = -1;
  let quoted = false;
  for (let i = from; i < to; i++) {
    const c = s.charCodeAt(i);
    if (c === QUOTE) {
      quoted = !quoted;
    } else if (!quoted) {
      if (c === SEMICOLON) {
        if (nameEnd < 0) nameEnd = i;
      } else if (c === COLON) {
        colon = i;
        break;
      }
    }
  }
  nameEndFound = nameEnd < 0 ? colon : nameEnd;
  return colon;
}

/**
 * RFC 5545 unfolding for the general path: the physical lines that follow a line (from `next` on) and start with a space
 * or a tab continue it; that first space or tab is dropped. Returns `value` plus their text, sets nextLineStart to the
 * start of the first physical line that does not continue it.
 */
function joinContinuations(text, next, value) {
  const length = text.length;
  while (next < length) {
    const first = text.charCodeAt(next);
    if (first !== SPACE && first !== TAB) break;
    let end = text.indexOf("\n", next);
    if (end < 0) end = length;
    value += text.slice(next + 1, text.charCodeAt(end - 1) === CR ? end - 1 : end);
    next = end + 1;
  }
  nextLineStart = next;
  return value;
}

/** The general path for one physical line [start, contentEnd): unfold it, then read the logical line. Returns the start of the next line. */
function readLogicalLine(text, start, end, contentEnd, reader) {
  const logical = joinContinuations(text, end + 1, text.slice(start, contentEnd));
  const colon = scanName(logical, 0, logical.length);
  if (colon > 0) {
    const kind = kindOfName(logical, 0, nameEndFound);
    if (kind !== NONE && reader.wants(kind)) reader.handle(kind, logical.slice(colon + 1));
  }
  return nextLineStart;
}

/**
 * Walks the text line by line and hands the value of each property the reader wants to it. One byte order mark at the
 * very start is dropped; a line ends at LF or CRLF only (a lone CR stays in the line); a physical line that starts with
 * a space or a tab continues the line before it.
 *
 * Most lines have the shape "NAME:value" or "NAME;PARAM=x:value" with no quote before the colon: those are read with
 * native searches (indexOf) for the colon, the first ';' and the first quote, which are remembered until the walk has
 * passed them, so every character of the text is searched at most once. Anything else (no colon on the physical line,
 * a colon first on the line, a quote before the colon) goes the general way, character by character, over the unfolded
 * line. Both ways give the same answer; the fuzz tests hold them to it.
 */
function readLines(text, reader) {
  const length = text.length;
  let start = text.charCodeAt(0) === BOM ? 1 : 0;
  // The next ':' ';' and '"' at or after `start`; Infinity when there is none. Stale (before start) values are refreshed.
  let colonAt = -1;
  let semicolonAt = -1;
  let quoteAt = -1;
  while (start < length) {
    let end = text.indexOf("\n", start);
    if (end < 0) end = length;
    const contentEnd = end > start && text.charCodeAt(end - 1) === CR ? end - 1 : end;
    if (colonAt < start) {
      colonAt = text.indexOf(":", start);
      if (colonAt < 0) colonAt = Infinity;
    }
    if (colonAt > start && colonAt < contentEnd) {
      if (quoteAt < start) {
        quoteAt = text.indexOf("\"", start);
        if (quoteAt < 0) quoteAt = Infinity;
      }
      if (quoteAt > colonAt) {
        if (semicolonAt < start) {
          semicolonAt = text.indexOf(";", start);
          if (semicolonAt < 0) semicolonAt = Infinity;
        }
        const kind = kindOfName(text, start, semicolonAt < colonAt ? semicolonAt : colonAt);
        const wanted = kind !== NONE && reader.wants(kind);
        let value = wanted ? text.slice(colonAt + 1, contentEnd) : "";
        let next = end + 1;
        while (next < length) {
          const first = text.charCodeAt(next);
          if (first !== SPACE && first !== TAB) break;
          let lineEnd = text.indexOf("\n", next);
          if (lineEnd < 0) lineEnd = length;
          if (wanted) value += text.slice(next + 1, text.charCodeAt(lineEnd - 1) === CR ? lineEnd - 1 : lineEnd);
          next = lineEnd + 1;
        }
        if (wanted) reader.handle(kind, value);
        start = next;
        continue;
      }
    }
    start = readLogicalLine(text, start, end, contentEnd, reader);
  }
}

class EventReader {
  constructor(competition, uefa) {
    this.competition = competition;
    this.uefa = uefa;
    /** Finished events: {key, fixture}. */
    this.found = [];
    /** Number of BEGIN:VEVENT lines seen. */
    this.begun = 0;
    this.inEvent = false;
    /** Depth of components inside the event (a VALARM has its own SUMMARY that is not the match). */
    this.nested = 0;
    this.summary = null;
    this.start = null;
    this.location = null;
    this.uid = null;
  }

  /** Whether a line of this kind matters now (only the first SUMMARY / LOCATION / UID / DTSTART of an event do). */
  wants(kind) {
    switch (kind) {
      case BEGIN: return true;
      case END: return this.inEvent;
      case SUMMARY: return this.inEvent && this.nested === 0 && this.summary === null;
      case LOCATION: return this.inEvent && this.nested === 0 && this.location === null;
      case UID: return this.inEvent && this.nested === 0 && this.uid === null;
      case DTSTART: return this.inEvent && this.nested === 0 && this.start === null;
      default: return false;
    }
  }

  handle(kind, value) {
    switch (kind) {
      case BEGIN:
        if (isVevent(value)) {
          this.begun++;
          this.reset();
          this.inEvent = true;
        } else if (this.inEvent) {
          this.nested++;
        }
        break;
      case END:
        if (isVevent(value)) {
          this.finishEvent();
          this.inEvent = false;
        } else {
          this.nested = Math.max(0, this.nested - 1);
        }
        break;
      case SUMMARY:
        this.summary = value;
        break;
      case LOCATION:
        this.location = value;
        break;
      case UID:
        this.uid = value;
        break;
      case DTSTART:
        // A TZID parameter is not read: a local time is skipped anyway (see startTime).
        this.start = value;
        break;
      default:
        break;
    }
  }

  reset() {
    this.nested = 0;
    this.summary = null;
    this.start = null;
    this.location = null;
    this.uid = null;
  }

  finishEvent() {
    const { summary, start, location, uid } = this;
    this.reset();
    if (summary === null || start === null) return;
    const teams = teamsInSummary(unescape(summary));
    if (teams === null) return;
    const when = startTime(start);
    if (when === null) return;

    const venue = location === null ? "" : trimSpacesAndNewlines(unescape(location));
    const given = uid === null ? "" : trimSpacesAndNewlines(uid);
    const stable = when.kickoffUtc !== null ? String(when.key) : when.dateOnly;
    this.found.push({
      key: when.key,
      fixture: {
        id: given === "" ? `${teams.home}|${teams.away}|${stable}` : given,
        competition: this.competition,
        uefa: this.uefa,
        home: teams.home,
        away: teams.away,
        kickoffUtc: when.kickoffUtc,
        dateOnly: when.dateOnly,
        venueName: venue === "" ? null : venue,
        finished: teams.finished,
      },
    });
  }
}

/** True when the value of a BEGIN / END line, trimmed of blanks, is VEVENT in any letter case. */
function isVevent(value) {
  return value === "VEVENT" || trimWith(value, isInlineSpace).toUpperCase() === "VEVENT";
}

// ---- SUMMARY -----------------------------------------------------------------------------------------------------------

/**
 * "Home - Away" (split on the first " - " with spaces on both sides, so "Bodrum-Spor" stays one name) with an optional
 * trailing score " (2-1)" that marks the match as played and is not part of the away name. Null when unreadable.
 */
function teamsInSummary(summary) {
  let text = trimSpacesAndNewlines(summary);
  let finished = false;
  const open = scoreStart(text);
  if (open >= 0) {
    text = trimSpacesAndNewlines(text.slice(0, open));
    finished = true;
  }
  if (text.length < 3) return null;
  const split = text.indexOf(" - ");
  if (split < 0) return null;
  const home = trimSpacesAndNewlines(text.slice(0, split));
  const away = trimSpacesAndNewlines(text.slice(split + 3));
  return home === "" || away === "" ? null : { home, away, finished };
}

const isDigit = (c) => c >= 0x30 && c <= 0x39;

/** Index of the "(" of a trailing "(2-1)" / "(2 - 1)", -1 when the text does not end in a score. */
function scoreStart(text) {
  const end = text.length - 1;
  if (end < 0 || text.charCodeAt(end) !== CLOSE) return -1;
  const open = text.lastIndexOf("(");
  if (open < 0) return -1;
  let i = open + 1;
  const digits = () => {
    const from = i;
    while (i < end && isDigit(text.charCodeAt(i))) i++;
    return i > from;
  };
  const spaces = () => {
    while (i < end && text.charCodeAt(i) === SPACE) i++;
  };
  if (!digits()) return -1;
  spaces();
  if (i >= end || text.charCodeAt(i) !== HYPHEN) return -1;
  i++;
  spaces();
  if (!digits() || i !== end) return -1;
  return open;
}

// ---- DTSTART -----------------------------------------------------------------------------------------------------------

/** `count` ASCII digits of the text from `from` as a number; -1 when any is not a digit or the text is short. */
function number(text, from, count) {
  if (from < 0 || from + count > text.length) return -1;
  let value = 0;
  for (let i = from; i < from + count; i++) {
    const c = text.charCodeAt(i);
    if (!isDigit(c)) return -1;
    value = value * 10 + (c - 0x30);
  }
  return value;
}

/** Days between 1970-01-01 and a valid (proleptic Gregorian) date: integer arithmetic, no Date object (same result as dates.js). */
function daysSinceEpoch(year, month, day) {
  const y = month <= 2 ? year - 1 : year;
  const era = Math.floor(y / 400);
  const yearOfEra = y - era * 400;
  const dayOfYear = Math.floor((153 * (month > 2 ? month - 3 : month + 9) + 2) / 5) + day - 1;
  const dayOfEra = yearOfEra * 365 + Math.floor(yearOfEra / 4) - Math.floor(yearOfEra / 100) + dayOfYear;
  return era * 146097 + dayOfEra - 719468;
}

/**
 * "20261218T170000Z" (UTC) or "20261218" (a day). A start at exactly 00:00:00 UTC is a placeholder that stands for "some
 * time that day": date only. Returns {key, kickoffUtc, dateOnly} (key = epoch seconds of the kick-off or of 00:00 UTC of
 * the day) or null when unreadable. A local time without "Z" (floating or with a TZID) gives null as well: the Worker
 * does not resolve zones, and a time is never guessed.
 */
function startTime(value) {
  const v = trimSpacesAndNewlines(value);
  if (v.length < 8) return null;
  const year = number(v, 0, 4);
  const month = number(v, 4, 2);
  const day = number(v, 6, 2);
  if (year < 0 || month < 0 || day < 0 || !isValidDate(year, month, day)) return null;
  const midnight = daysSinceEpoch(year, month, day) * 86400;
  if (v.length === 8) return { key: midnight, kickoffUtc: null, dateOnly: formatDate(year, month, day) };

  if (v.length !== 16 || v.charCodeAt(8) !== 0x54 || v.charCodeAt(15) !== 0x5A) return null;
  const hour = number(v, 9, 2);
  const minute = number(v, 11, 2);
  const second = number(v, 13, 2);
  if (hour < 0 || minute < 0 || second < 0 || hour > 23 || minute > 59 || second > 59) return null;
  if (hour === 0 && minute === 0 && second === 0) {
    return { key: midnight, kickoffUtc: null, dateOnly: formatDate(year, month, day) };
  }
  // The digits are checked, so the canonical text is the same digits with the separators put in.
  const kickoffUtc = `${v.slice(0, 4)}-${v.slice(4, 6)}-${v.slice(6, 8)}T${v.slice(9, 11)}:${v.slice(11, 13)}:${v.slice(13, 15)}Z`;
  return { key: midnight + hour * 3600 + minute * 60 + second, kickoffUtc, dateOnly: null };
}

// ---- text escapes ------------------------------------------------------------------------------------------------------

/** iCalendar TEXT escapes: `\\` `\;` `\,` and `\n` / `\N` (a line break). Any other backslash stays as it is. */
function unescape(text) {
  if (text.indexOf("\\") < 0) return text;
  let out = "";
  let copied = 0;
  let i = 0;
  while (i < text.length) {
    if (text.charCodeAt(i) === BACKSLASH && i + 1 < text.length) {
      const next = text.charCodeAt(i + 1);
      if (next === 0x6E || next === 0x4E) {
        out += `${text.slice(copied, i)}\n`;
        i += 2;
        copied = i;
        continue;
      }
      if (next === BACKSLASH || next === SEMICOLON || next === COMMA) {
        out += text.slice(copied, i) + text[i + 1];
        i += 2;
        copied = i;
        continue;
      }
    }
    i++;
  }
  return out + text.slice(copied);
}
