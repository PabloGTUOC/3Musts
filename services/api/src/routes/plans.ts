import { Router, type Request, type RequestHandler, type Response } from 'express';
import type pg from 'pg';
import { withTransaction } from '../db.js';
import { daysBetween, eachDateInRange, localDateInTimezone } from '../domain/dates.js';
import type { Block } from '../domain/rotation.js';
import { HttpError } from '../errors.js';
import { ensurePlansForDates, getPlanAlternatives, swapPlanExercise } from '../services/plans.js';
import { isValidDateString } from '../utils/validation.js';

const MAX_PLAN_RANGE_DAYS = 31;

function resolveToday(rawToday: unknown, timezone: string): string {
  if (rawToday === undefined) {
    return localDateInTimezone(new Date(), timezone);
  }
  if (typeof rawToday !== 'string' || !isValidDateString(rawToday)) {
    throw new HttpError(400, 'validation_error', 'Invalid today query parameter');
  }
  return rawToday;
}

function parseBooleanParam(value: unknown): boolean {
  if (typeof value === 'boolean') return value;
  if (value === 'true') return true;
  return false;
}

export function createPlansRouter(pool: pg.Pool, authenticate: RequestHandler): Router {
  const router = Router();
  router.use(authenticate);

  router.get('/', async (req: Request, res: Response) => {
    const userId = req.user!.id;
    const from = String(req.query.from ?? '');
    const to = String(req.query.to ?? '');

    if (!isValidDateString(from) || !isValidDateString(to)) {
      throw new HttpError(400, 'validation_error', 'Invalid from/to date');
    }
    if (from > to) {
      throw new HttpError(400, 'validation_error', 'from must be <= to');
    }
    const span = daysBetween(from, to) + 1;
    if (span > MAX_PLAN_RANGE_DAYS) {
      throw new HttpError(400, 'validation_error', `Date range cannot exceed ${MAX_PLAN_RANGE_DAYS} days`);
    }

    const userToday = resolveToday(req.query.today, req.user!.timezone);
    const pastDatesInRange = eachDateInRange(from, to).filter((d) => d < userToday);

    const plans = await withTransaction(pool, async (client) => {
      const { plansByDate } = await ensurePlansForDates(client, {
        userId,
        userToday,
        extraDates: pastDatesInRange,
      });

      return Array.from(plansByDate.values())
        .filter((p) => p.local_date >= from && p.local_date <= to)
        .sort((a, b) => (a.local_date < b.local_date ? -1 : 1));
    });

    res.status(200).json({ plans });
  });

  router.get('/:date/alternatives', async (req: Request, res: Response) => {
    const userId = req.user!.id;
    const date = String(req.params.date ?? '');
    if (!isValidDateString(date)) {
      throw new HttpError(400, 'validation_error', 'Invalid date parameter');
    }

    const block = req.query.block as Block;
    if (block !== 'legs' && block !== 'core' && block !== 'upper') {
      throw new HttpError(400, 'validation_error', 'Invalid block parameter');
    }

    const standingOnly = parseBooleanParam(req.query.standing_only);
    const userToday = resolveToday(req.query.today, req.user!.timezone);

    const alternatives = await withTransaction(pool, (client) =>
      getPlanAlternatives(client, {
        userId,
        date,
        userToday,
        block,
        standingOnly,
      })
    );

    res.status(200).json({ alternatives });
  });

  router.post('/:date/swap', async (req: Request, res: Response) => {
    const userId = req.user!.id;
    const date = String(req.params.date ?? '');
    if (!isValidDateString(date)) {
      throw new HttpError(400, 'validation_error', 'Invalid date parameter');
    }

    const userToday = resolveToday(req.query.today, req.user!.timezone);
    const body = req.body as {
      block: Block;
      exercise_id?: string;
      standing_only?: boolean;
    };

    const result = await withTransaction(pool, (client) =>
      swapPlanExercise(client, {
        userId,
        date,
        userToday,
        block: body.block,
        exerciseId: body.exercise_id,
        standingOnly: Boolean(body.standing_only),
      })
    );

    res.status(200).json(result);
  });

  return router;
}
