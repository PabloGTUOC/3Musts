import { Router, type Request, type RequestHandler, type Response } from 'express';
import type pg from 'pg';
import { daysBetween, eachDateInRange, localDateInTimezone } from '../domain/dates.js';
import {
  computeStreaks,
  evaluateDay,
  type DayCompletionFlags,
  type DayMeditationEvent,
  type DayRepEvent,
  type DayStretchEvent,
  type DayTargets,
} from '../domain/days.js';
import type { GoalScheduleItem, Must } from '../domain/goals.js';
import { HttpError } from '../errors.js';
import { isValidDateString } from '../utils/validation.js';

const MAX_STATS_DAYS = 400;

interface PlanTargetRow {
  local_date: string;
  stretch_target_seconds: number;
  meditate_target_seconds: number;
  move_target_reps: number;
}

function resolveTargetsFromSchedule(
  goals: readonly GoalScheduleItem[],
  localDate: string
): DayTargets {
  const byMust: Partial<Record<Must, number>> = {};

  for (const must of ['stretch', 'meditate', 'move'] as const) {
    const rows = goals.filter((g) => g.must === must);
    let chosen: GoalScheduleItem | undefined;
    for (const row of rows) {
      if (row.valid_from <= localDate) {
        chosen = row;
      }
    }
    if (!chosen && rows.length > 0) {
      chosen = rows[0];
    }
    if (!chosen) {
      throw new Error(`Missing goal schedule for must ${must}`);
    }
    byMust[must] = chosen.target;
  }

  return {
    stretch_seconds: byMust.stretch!,
    meditate_seconds: byMust.meditate! * 60,
    move_reps: byMust.move!,
  };
}

function targetsForDate(
  localDate: string,
  planTargetsMap: Map<string, DayTargets>,
  goalSchedule: readonly GoalScheduleItem[]
): DayTargets {
  return planTargetsMap.get(localDate) ?? resolveTargetsFromSchedule(goalSchedule, localDate);
}

async function loadUserStatsInputs(
  pool: pg.Pool,
  userId: string,
  dateFilterSql: string,
  dateParams: unknown[]
) {
  const [plansRes, goalsRes, repsRes, stretchRes, meditateRes] = await Promise.all([
    pool.query<PlanTargetRow>(
      `SELECT to_char(local_date, 'YYYY-MM-DD') AS local_date,
              stretch_target_seconds, meditate_target_seconds, move_target_reps
       FROM daily_plans
       WHERE user_id = $1 ${dateFilterSql}`,
      [userId, ...dateParams]
    ),
    pool.query<GoalScheduleItem>(
      `SELECT must, to_char(valid_from, 'YYYY-MM-DD') AS valid_from, target
       FROM goal_schedule
       WHERE user_id = $1
       ORDER BY must ASC, valid_from ASC`,
      [userId]
    ),
    pool.query<DayRepEvent>(
      `SELECT to_char(local_date, 'YYYY-MM-DD') AS local_date, block, reps
       FROM rep_entries
       WHERE user_id = $1 AND deleted_at IS NULL ${dateFilterSql}`,
      [userId, ...dateParams]
    ),
    pool.query<DayStretchEvent>(
      `SELECT to_char(local_date, 'YYYY-MM-DD') AS local_date, active_seconds
       FROM stretch_sessions
       WHERE user_id = $1 AND deleted_at IS NULL ${dateFilterSql}`,
      [userId, ...dateParams]
    ),
    pool.query<DayMeditationEvent>(
      `SELECT to_char(local_date, 'YYYY-MM-DD') AS local_date, seconds
       FROM meditation_sessions
       WHERE user_id = $1 AND deleted_at IS NULL ${dateFilterSql}`,
      [userId, ...dateParams]
    ),
  ]);

  const planTargetsMap = new Map<string, DayTargets>();
  for (const row of plansRes.rows) {
    planTargetsMap.set(row.local_date, {
      stretch_seconds: row.stretch_target_seconds,
      meditate_seconds: row.meditate_target_seconds,
      move_reps: row.move_target_reps,
    });
  }

  return {
    planTargetsMap,
    goalSchedule: goalsRes.rows,
    repEntries: repsRes.rows,
    stretchSessions: stretchRes.rows,
    meditationSessions: meditateRes.rows,
  };
}

function groupByDate<T extends { local_date: string }>(items: readonly T[]): Map<string, T[]> {
  const map = new Map<string, T[]>();
  for (const item of items) {
    const bucket = map.get(item.local_date);
    if (bucket) bucket.push(item);
    else map.set(item.local_date, [item]);
  }
  return map;
}

export function createStatsRouter(pool: pg.Pool, authenticate: RequestHandler): Router {
  const router = Router();

  router.get('/summary', authenticate, async (req: Request, res: Response) => {
    const userId = req.user!.id;
    const rawToday = req.query.today;
    let userToday: string;
    if (rawToday === undefined) {
      userToday = localDateInTimezone(new Date(), req.user!.timezone);
    } else if (typeof rawToday === 'string' && isValidDateString(rawToday)) {
      userToday = rawToday;
    } else {
      throw new HttpError(400, 'validation_error', 'Invalid today query parameter');
    }

    const data = await loadUserStatsInputs(pool, userId, 'AND local_date <= $2::date', [
      userToday,
    ]);

    const repsByDate = groupByDate(data.repEntries);
    const stretchByDate = groupByDate(data.stretchSessions);
    const meditateByDate = groupByDate(data.meditationSessions);

    const activeDates = new Set<string>([
      userToday,
      ...repsByDate.keys(),
      ...stretchByDate.keys(),
      ...meditateByDate.keys(),
    ]);

    const dayMap = new Map<string, DayCompletionFlags>();
    let todayStatus = evaluateDay({
      localDate: userToday,
      targets: targetsForDate(userToday, data.planTargetsMap, data.goalSchedule),
      repEntries: repsByDate.get(userToday) ?? [],
      stretchSessions: stretchByDate.get(userToday) ?? [],
      meditationSessions: meditateByDate.get(userToday) ?? [],
    });

    for (const date of activeDates) {
      const status =
        date === userToday
          ? todayStatus
          : evaluateDay({
              localDate: date,
              targets: targetsForDate(date, data.planTargetsMap, data.goalSchedule),
              repEntries: repsByDate.get(date) ?? [],
              stretchSessions: stretchByDate.get(date) ?? [],
              meditationSessions: meditateByDate.get(date) ?? [],
            });
      dayMap.set(date, {
        stretch: status.stretch.done,
        meditate: status.meditate.done,
        move: status.move.done,
        complete: status.complete,
      });
    }

    const streaks = computeStreaks(dayMap, userToday);
    res.status(200).json({ today: todayStatus, streaks });
  });

  router.get('/days', authenticate, async (req: Request, res: Response) => {
    const userId = req.user!.id;
    const from = String(req.query.from ?? '');
    const to = String(req.query.to ?? '');

    if (!isValidDateString(from) || !isValidDateString(to)) {
      throw new HttpError(400, 'validation_error', 'Invalid from/to date');
    }
    if (from > to) {
      throw new HttpError(400, 'validation_error', 'from must be <= to');
    }
    if (daysBetween(from, to) + 1 > MAX_STATS_DAYS) {
      throw new HttpError(400, 'validation_error', `Date range cannot exceed ${MAX_STATS_DAYS} days`);
    }

    const data = await loadUserStatsInputs(
      pool,
      userId,
      'AND local_date >= $2::date AND local_date <= $3::date',
      [from, to]
    );

    const repsByDate = groupByDate(data.repEntries);
    const stretchByDate = groupByDate(data.stretchSessions);
    const meditateByDate = groupByDate(data.meditationSessions);

    const days = eachDateInRange(from, to).map((date) =>
      evaluateDay({
        localDate: date,
        targets: targetsForDate(date, data.planTargetsMap, data.goalSchedule),
        repEntries: repsByDate.get(date) ?? [],
        stretchSessions: stretchByDate.get(date) ?? [],
        meditationSessions: meditateByDate.get(date) ?? [],
      })
    );

    res.status(200).json({ days });
  });

  return router;
}
