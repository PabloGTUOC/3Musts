import { getDefaultPool, type Queryable } from '../db.js';

export type Must = 'stretch' | 'meditate' | 'move';

export interface GoalScheduleItem {
  must: Must;
  valid_from: string;
  target: number;
}

export interface MustTargets {
  stretch: number;
  meditate: number;
  move: number;
}

export const ALL_MUSTS: readonly Must[] = ['stretch', 'meditate', 'move'] as const;

export const DEFAULT_GOALS: readonly GoalScheduleItem[] = [
  { must: 'stretch', valid_from: '2000-01-01', target: 540 },
  { must: 'move', valid_from: '2000-01-01', target: 100 },
  { must: 'meditate', valid_from: '2000-01-01', target: 5 },
  { must: 'meditate', valid_from: '2027-04-01', target: 7 },
  { must: 'meditate', valid_from: '2027-07-01', target: 10 },
  { must: 'meditate', valid_from: '2027-10-01', target: 15 },
];

/**
 * Resolves the effective daily targets for a user on a given YYYY-MM-DD local date
 * using the latest goal_schedule row with valid_from <= localDate per must.
 */
export async function targetsFor(
  userId: string,
  localDate: string,
  db: Queryable = getDefaultPool()
): Promise<MustTargets> {
  const res = await db.query<{ must: Must; target: number }>(
    `SELECT DISTINCT ON (must) must, target
     FROM goal_schedule
     WHERE user_id = $1 AND valid_from <= $2::date
     ORDER BY must, valid_from DESC`,
    [userId, localDate]
  );

  const targets: Partial<MustTargets> = {};
  for (const row of res.rows) {
    targets[row.must] = row.target;
  }

  // Fallback to earliest configured row if a must only has future effective dates.
  const missing = ALL_MUSTS.filter((must) => targets[must] === undefined);
  if (missing.length > 0) {
    const fallbackRes = await db.query<{ must: Must; target: number }>(
      `SELECT DISTINCT ON (must) must, target
       FROM goal_schedule
       WHERE user_id = $1 AND must = ANY($2::text[])
       ORDER BY must, valid_from ASC`,
      [userId, missing]
    );
    for (const row of fallbackRes.rows) {
      targets[row.must] = row.target;
    }
  }

  if (
    targets.stretch === undefined ||
    targets.meditate === undefined ||
    targets.move === undefined
  ) {
    throw new Error(`Missing goal schedule rows for user ${userId}`);
  }

  return {
    stretch: targets.stretch,
    meditate: targets.meditate,
    move: targets.move,
  };
}
