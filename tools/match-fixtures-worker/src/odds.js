// The Odds API events (GET /v4/sports/<sport>/events) -> fixtures of the fixtures Worker.
// An event is {id, sport_key, sport_title, commence_time, home_team, away_team}; the API sends no venue, no score and no
// status (see README). Parsing never trusts the shape: one bad event is skipped and counted, never fatal.

import { parseInstant, formatInstant, dateOnlyOf } from "./dates.js";
import { sortedFixtures, trimSpacesAndNewlines } from "./ics.js";

/** A non-empty string once trimmed, else null. */
function text(value) {
  if (typeof value !== "string") return null;
  const trimmed = trimSpacesAndNewlines(value);
  return trimmed === "" ? null : trimmed;
}

/** One event as {key, fixture}, null when it cannot be read. */
function readEvent(event, competition, uefa) {
  if (event === null || typeof event !== "object" || Array.isArray(event)) return null;
  const id = text(event.id);
  const home = text(event.home_team);
  const away = text(event.away_team);
  // A number is the unix format of dateFormat=unix (not requested): skipped like any other time that is not ISO text.
  const seconds = typeof event.commence_time === "string" ? parseInstant(trimSpacesAndNewlines(event.commence_time)) : null;
  if (id === null || home === null || away === null || seconds === null) return null;

  // A start at exactly 00:00:00 UTC is a placeholder for "some time that day": date only (the key is that midnight).
  const placeholder = seconds % 86400 === 0;
  return {
    key: seconds,
    fixture: {
      id: `odds:${id}`,
      competition,
      uefa,
      home,
      away,
      kickoffUtc: placeholder ? null : formatInstant(seconds),
      dateOnly: placeholder ? dateOnlyOf(seconds) : null,
      venueName: null,
      finished: false,
    },
  };
}

/**
 * The parsed JSON of an events answer (an array) -> {fixtures, skipped}. Throws Error("odds: not an array") for any other
 * value. Events without an id, without a team name (the schema allows null), with a time that is not ISO text, or that are
 * not objects are skipped and counted. Duplicate ids are kept as given. Sorted like the ICS parser:
 * (kick-off or midnight of the day, home, away, id). Fixture shape: see parseIcs in ics.js.
 */
export function parseOddsEvents(value, options) {
  if (!Array.isArray(value)) throw new Error("odds: not an array");
  const competition = typeof options?.competition === "string" ? options.competition : null;
  const uefa = options?.uefa === true;
  const entries = [];
  let skipped = 0;
  for (const event of value) {
    let entry = null;
    try {
      entry = readEvent(event, competition, uefa);
    } catch {
      entry = null; // an object whose properties cannot be read (never the case for parsed JSON)
    }
    if (entry === null) skipped++;
    else entries.push(entry);
  }
  return { fixtures: sortedFixtures(entries), skipped };
}
