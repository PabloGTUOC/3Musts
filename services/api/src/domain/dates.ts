const ISO_DATE_RE = /^(\d{4})-(\d{2})-(\d{2})$/;
const MS_PER_DAY = 86_400_000;

const dtfCache = new Map<string, Intl.DateTimeFormat>();

function getDateFormatter(timezone: string): Intl.DateTimeFormat {
  let fmt = dtfCache.get(timezone);
  if (!fmt) {
    fmt = new Intl.DateTimeFormat('en-US', {
      timeZone: timezone,
      year: 'numeric',
      month: '2-digit',
      day: '2-digit',
      hourCycle: 'h23',
    });
    dtfCache.set(timezone, fmt);
  }
  return fmt;
}

function parseDateParts(dateStr: string): { year: number; month: number; day: number } {
  const match = ISO_DATE_RE.exec(dateStr);
  if (!match) {
    throw new Error(`Invalid YYYY-MM-DD date: ${dateStr}`);
  }
  return {
    year: Number(match[1]),
    month: Number(match[2]),
    day: Number(match[3]),
  };
}

function formatUtcDate(date: Date): string {
  const year = String(date.getUTCFullYear()).padStart(4, '0');
  const month = String(date.getUTCMonth() + 1).padStart(2, '0');
  const day = String(date.getUTCDate()).padStart(2, '0');
  return `${year}-${month}-${day}`;
}

/**
 * Adds a signed integer number of calendar days to a YYYY-MM-DD string.
 */
export function addDays(dateStr: string, deltaDays: number): string {
  const { year, month, day } = parseDateParts(dateStr);
  return formatUtcDate(new Date(Date.UTC(year, month - 1, day + deltaDays)));
}

/**
 * Returns the signed calendar day difference (toDate - fromDate).
 */
export function daysBetween(fromDateStr: string, toDateStr: string): number {
  const a = parseDateParts(fromDateStr);
  const b = parseDateParts(toDateStr);
  const utcA = Date.UTC(a.year, a.month - 1, a.day);
  const utcB = Date.UTC(b.year, b.month - 1, b.day);
  return Math.round((utcB - utcA) / MS_PER_DAY);
}

/**
 * Returns all calendar dates from `fromDateStr` through `toDateStr` inclusive.
 */
export function eachDateInRange(fromDateStr: string, toDateStr: string): string[] {
  const count = daysBetween(fromDateStr, toDateStr) + 1;
  if (count <= 0) {
    return [];
  }
  const dates: string[] = [];
  for (let i = 0; i < count; i += 1) {
    dates.push(addDays(fromDateStr, i));
  }
  return dates;
}

/**
 * Formats an instant as YYYY-MM-DD in the given IANA timezone.
 */
export function localDateInTimezone(instant: Date, timezone: string): string {
  const parts = getDateFormatter(timezone).formatToParts(instant);
  let year = '';
  let month = '';
  let day = '';
  for (const part of parts) {
    if (part.type === 'year') year = part.value;
    else if (part.type === 'month') month = part.value;
    else if (part.type === 'day') day = part.value;
  }
  return `${year}-${month}-${day}`;
}

/**
 * Canonical same-calendar-day midnight cut-off check.
 * A day with local_date D in timezone tz is open while occurred_at falls on D in tz:
 * occurred_at >= (D 00:00 in tz) and occurred_at < ((D + 1) 00:00 in tz).
 */
export function isWithinSameDayCutoff(
  localDate: string,
  timezone: string,
  occurredAt: Date
): boolean {
  if (Number.isNaN(occurredAt.getTime())) {
    return false;
  }
  return localDateInTimezone(occurredAt, timezone) === localDate;
}

/**
 * Alternates stretch sets A and B by parity of (localDate - 2027-01-01) in days.
 */
export function stretchSetForDate(localDate: string): 'A' | 'B' {
  const delta = daysBetween('2027-01-01', localDate);
  return ((delta % 2) + 2) % 2 === 0 ? 'A' : 'B';
}
