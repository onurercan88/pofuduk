import test from "node:test";
import assert from "node:assert/strict";
import {
  isValidDate, utcSeconds, formatInstant, formatDate, dateOnlyOf, parseDateOnly, parseInstant, daysInMonth,
} from "../src/dates.js";

test("real calendar dates only", () => {
  assert.equal(isValidDate(2026, 12, 18), true);
  assert.equal(isValidDate(2028, 2, 29), true);
  assert.equal(isValidDate(2026, 2, 29), false);
  assert.equal(isValidDate(2100, 2, 29), false);
  assert.equal(isValidDate(2000, 2, 29), true);
  assert.equal(isValidDate(2026, 13, 1), false);
  assert.equal(isValidDate(2026, 4, 31), false);
  assert.equal(isValidDate(99, 1, 1), false);
  assert.equal(daysInMonth(2026, 2), 28);
});

test("instants round-trip through epoch seconds", () => {
  const seconds = utcSeconds(2026, 12, 18, 17, 0, 0);
  assert.equal(seconds, 1797613200);
  assert.equal(formatInstant(seconds), "2026-12-18T17:00:00Z");
  assert.equal(dateOnlyOf(seconds), "2026-12-18");
  assert.equal(formatDate(2026, 1, 5), "2026-01-05");
  assert.equal(formatInstant(0), "1970-01-01T00:00:00Z");
});

test("parseInstant: Z, offsets, fractions dropped", () => {
  assert.equal(parseInstant("2026-12-18T17:00:00Z"), 1797613200);
  assert.equal(parseInstant("2026-12-18T20:00:00+03:00"), 1797613200);
  assert.equal(parseInstant("2026-12-18T20:00:00+0300"), 1797613200);
  assert.equal(parseInstant("2026-12-18T12:00:00-05:00"), 1797613200);
  assert.equal(parseInstant("2026-12-18T17:00:00.987Z"), 1797613200);
});

test("parseInstant: refuses what it cannot read, never guesses", () => {
  for (const bad of ["", "2026-12-18", "2026-12-18T17:00:00", "2026-12-18t17:00:00Z", "2026-12-18T17:00:00z",
    "2026-12-18T17:00:60Z", "2026-02-30T10:00:00Z", "2026-12-18T24:00:00Z", "2026-12-18T17:60:00Z",
    "2026-12-18T17:00:00+24:00", "2026-12-18 17:00:00Z", "20261218T170000Z", "2026-12-18T17:00Z"]) {
    assert.equal(parseInstant(bad), null, JSON.stringify(bad));
  }
});

test("parseDateOnly", () => {
  assert.deepEqual(parseDateOnly("2026-12-18"), { year: 2026, month: 12, day: 18 });
  assert.equal(parseDateOnly("2026-02-30"), null);
  assert.equal(parseDateOnly("2026-12-18T00:00:00Z"), null);
  assert.equal(parseDateOnly("18.12.2026"), null);
});
