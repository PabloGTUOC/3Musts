import { Router, type Request, type RequestHandler, type Response } from 'express';
import type pg from 'pg';
import { withTransaction } from '../db.js';
import { localDateInTimezone } from '../domain/dates.js';
import { ALL_MUSTS, type GoalScheduleItem, type Must } from '../domain/goals.js';
import { HttpError } from '../errors.js';
import { refreshFutureUnstartedPlanTargets } from '../services/plans.js';
import { isValidDateString, isValidTimeZone } from '../utils/validation.js';

interface WorkHours {
  start: string;
  end: string;
  days: number[];
}

interface SettingsRow {
  work_hours: WorkHours;
  nudge_interval: number;
  equipment: string[];
  breath_holds: boolean;
  language: 'en' | 'de' | 'es';
  timezone: string;
  updated_at: Date;
}

interface SettingsPatchBody {
  work_hours?: WorkHours;
  nudge_interval?: number;
  equipment?: string[];
  breath_holds?: boolean;
  language?: 'en' | 'de' | 'es';
  timezone?: string;
}

function serializeSettings(row: SettingsRow) {
  return {
    work_hours: row.work_hours,
    nudge_interval: row.nudge_interval,
    equipment: row.equipment,
    breath_holds: row.breath_holds,
    language: row.language,
    timezone: row.timezone,
    updated_at: new Date(row.updated_at).toISOString(),
  };
}

export function createProfileRouter(pool: pg.Pool, authenticate: RequestHandler): Router {
  const router = Router();
  router.use(authenticate);

  router.get('/settings', async (req: Request, res: Response) => {
    const userId = req.user!.id;
    const result = await pool.query<SettingsRow>(
      `SELECT s.work_hours, s.nudge_interval, s.equipment, s.breath_holds, s.language, s.updated_at, u.timezone
       FROM user_settings s
       JOIN users u ON u.id = s.user_id
       WHERE s.user_id = $1`,
      [userId]
    );

    const row = result.rows[0];
    if (!row) {
      throw new HttpError(404, 'not_found', 'Settings not found');
    }

    res.status(200).json(serializeSettings(row));
  });

  router.patch('/settings', async (req: Request, res: Response) => {
    const userId = req.user!.id;
    const patch = req.body as SettingsPatchBody;

    if (patch.timezone !== undefined && !isValidTimeZone(patch.timezone)) {
      throw new HttpError(400, 'validation_error', 'Invalid IANA timezone');
    }

    if (patch.work_hours !== undefined) {
      const uniqueDays = new Set(patch.work_hours.days);
      if (uniqueDays.size !== patch.work_hours.days.length) {
        throw new HttpError(400, 'validation_error', 'work_hours.days must not contain duplicates');
      }
      if (patch.work_hours.start >= patch.work_hours.end) {
        throw new HttpError(400, 'validation_error', 'work_hours.start must be before work_hours.end');
      }
    }

    const updated = await withTransaction(pool, async (client) => {
      if (patch.timezone !== undefined) {
        await client.query(
          'UPDATE users SET timezone = $2 WHERE id = $1',
          [userId, patch.timezone]
        );
      }

      const resRow = await client.query<SettingsRow>(
        `UPDATE user_settings s
         SET work_hours = COALESCE($2::jsonb, s.work_hours),
             nudge_interval = COALESCE($3::int, s.nudge_interval),
             equipment = COALESCE($4::jsonb, s.equipment),
             breath_holds = COALESCE($5::boolean, s.breath_holds),
             language = COALESCE($6::text, s.language),
             updated_at = now()
         FROM users u
         WHERE s.user_id = $1 AND u.id = s.user_id
         RETURNING s.work_hours, s.nudge_interval, s.equipment, s.breath_holds, s.language, s.updated_at, u.timezone`,
        [
          userId,
          patch.work_hours !== undefined ? JSON.stringify(patch.work_hours) : null,
          patch.nudge_interval ?? null,
          patch.equipment !== undefined ? JSON.stringify(patch.equipment) : null,
          patch.breath_holds ?? null,
          patch.language ?? null,
        ]
      );

      return resRow.rows[0];
    });

    if (!updated) {
      throw new HttpError(404, 'not_found', 'Settings not found');
    }

    res.status(200).json(serializeSettings(updated));
  });

  router.get('/goals', async (req: Request, res: Response) => {
    const userId = req.user!.id;
    const result = await pool.query<GoalScheduleItem>(
      `SELECT must, to_char(valid_from, 'YYYY-MM-DD') AS valid_from, target
       FROM goal_schedule
       WHERE user_id = $1
       ORDER BY must ASC, valid_from ASC`,
      [userId]
    );

    res.status(200).json({ goals: result.rows });
  });

  router.put('/goals', async (req: Request, res: Response) => {
    const userId = req.user!.id;
    const { goals } = req.body as { goals: GoalScheduleItem[] };

    const seenMusts = new Set<Must>();
    const seenKeys = new Set<string>();

    for (const item of goals) {
      if (!isValidDateString(item.valid_from)) {
        throw new HttpError(400, 'validation_error', `Invalid date: ${item.valid_from}`);
      }
      const key = `${item.must}:${item.valid_from}`;
      if (seenKeys.has(key)) {
        throw new HttpError(
          400,
          'validation_error',
          `Duplicate goal schedule entry for ${item.must} on ${item.valid_from}`
        );
      }
      seenKeys.add(key);
      seenMusts.add(item.must);
    }

    for (const must of ALL_MUSTS) {
      if (!seenMusts.has(must)) {
        throw new HttpError(
          400,
          'validation_error',
          `Goal schedule must include at least one entry for ${must}`
        );
      }
    }

    const userToday = localDateInTimezone(new Date(), req.user!.timezone);

    const savedGoals = await withTransaction(pool, async (client) => {
      await client.query('DELETE FROM goal_schedule WHERE user_id = $1', [userId]);

      for (const item of goals) {
        await client.query(
          `INSERT INTO goal_schedule (user_id, must, valid_from, target)
           VALUES ($1, $2, $3::date, $4)`,
          [userId, item.must, item.valid_from, item.target]
        );
      }

      await refreshFutureUnstartedPlanTargets(client, userId, userToday);

      const resRows = await client.query<GoalScheduleItem>(
        `SELECT must, to_char(valid_from, 'YYYY-MM-DD') AS valid_from, target
         FROM goal_schedule
         WHERE user_id = $1
         ORDER BY must ASC, valid_from ASC`,
        [userId]
      );
      return resRows.rows;
    });

    res.status(200).json({ goals: savedGoals });
  });

  return router;
}
