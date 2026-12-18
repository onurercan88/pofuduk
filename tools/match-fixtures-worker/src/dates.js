// Date helpers shared by every module of the fixtures Worker. Plain UTC arithmetic, no time zones, no locale.
// Same rules as MatchDayDates in PofudukCore: an instant is "yyyy-MM-ddTHH:mm:ss" plus Z or an offset; fractions of a
// second are dropped; lower case, leap seconds and dates that do not exist are rejected (null), never guessed.

export function isLeapYear(year) {
  return (year % 4 === 0 && year % 100 !== 0) || year % 400 === 0;
}

export function daysInMonth(year, month) {
  if (month === 2) return isLeapYear(year) ? 29 : 28;
  return [4, 6, 9, 11].includes(month) ? 30 : 31;
}

/** A real calendar date (year 1000...9999). */
export function isValidDate(year, month, day) {
  return Number.isInteger(year) && Number.isInteger(month) && Number.isInteger(day)
    && year >= 1000 && year <= 9999 && month >= 1 && month <= 12 && day >= 1 && day <= daysInMonth(year, month);
}

/** Seconds since 1970-01-01T00:00:00Z of a UTC date and time. The date must be valid (isValidDate). */
export function utcSeconds(year, month, day, hour = 0, minute = 0, second = 0) {
  const t = new Date(0);
  t.setUTCFullYear(year, month - 1, day);
  t.setUTCHours(hour, minute, second, 0);
  return t.getTime() / 1000;
}

const pad = (value, width) => String(value).padStart(width, "0");

/** "yyyy-MM-dd". */
export function formatDate(year, month, day) {
  return `${pad(year, 4)}-${pad(month, 2)}-${pad(day, 2)}`;
}

/** "yyyy-MM-ddTHH:mm:ssZ" of a whole number of epoch seconds (always UTC, always seconds, always the Z). */
export function formatInstant(epochSeconds) {
  const t = new Date(epochSeconds * 1000);
  return `${formatDate(t.getUTCFullYear(), t.getUTCMonth() + 1, t.getUTCDate())}`
    + `T${pad(t.getUTCHours(), 2)}:${pad(t.getUTCMinutes(), 2)}:${pad(t.getUTCSeconds(), 2)}Z`;
}

/** The UTC calendar day ("yyyy-MM-dd") of an instant. */
export function dateOnlyOf(epochSeconds) {
  const t = new Date(epochSeconds * 1000);
  return formatDate(t.getUTCFullYear(), t.getUTCMonth() + 1, t.getUTCDate());
}

/** "yyyy-MM-dd" -> {year, month, day}, null when it is not a real date. */
export function parseDateOnly(text) {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(text));
  if (!m) return null;
  const [year, month, day] = [Number(m[1]), Number(m[2]), Number(m[3])];
  return isValidDate(year, month, day) ? { year, month, day } : null;
}

/**
 * "2026-12-18T17:00:00Z", "...+03:00", "...+0300", with or without a fraction of a second (dropped) -> epoch seconds.
 * Null for anything else (lower case t/z, a second of 60, a date that does not exist, an offset beyond 23:59).
 */
export function parseInstant(text) {
  const m = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.\d+)?(Z|[+-]\d{2}:?\d{2})$/.exec(String(text));
  if (!m) return null;
  const [year, month, day, hour, minute, second] = m.slice(1, 7).map(Number);
  if (!isValidDate(year, month, day) || hour > 23 || minute > 59 || second > 59) return null;
  let offsetSeconds = 0;
  if (m[7] !== "Z") {
    const sign = m[7][0] === "-" ? -1 : 1;
    const digits = m[7].slice(1).replace(":", "");
    const offsetHours = Number(digits.slice(0, 2));
    const offsetMinutes = Number(digits.slice(2, 4));
    if (offsetHours > 23 || offsetMinutes > 59) return null;
    offsetSeconds = sign * (offsetHours * 3600 + offsetMinutes * 60);
  }
  return utcSeconds(year, month, day, hour, minute, second) - offsetSeconds;
}
