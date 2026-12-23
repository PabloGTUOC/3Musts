import { Router, type Request, type RequestHandler, type Response } from 'express';
import type pg from 'pg';
import { HttpError } from '../errors.js';

type ExportTable =
  | 'rep_entries'
  | 'stretch_sessions'
  | 'meditation_sessions'
  | 'daily_plans';

const EXPORT_TABLES: ReadonlySet<string> = new Set([
  'rep_entries',
  'stretch_sessions',
  'meditation_sessions',
  'daily_plans',
]);

function escapeCsvCell(value: unknown): string {
  if (value === null || value === undefined) {
    return '';
  }
  const str =
    value instanceof Date
      ? value.toISOString()
      : typeof value === 'object'
        ? JSON.stringify(value)
        : String(value);

  if (/[",\n\r]/.test(str)) {
    return `"${str.replace(/"/g, '""')}"`;
  }
  return str;
}

function toCsv(columns: readonly string[], rows: ReadonlyArray<Record<string, unknown>>): string {
  const header = columns.join(',');
  const lines = rows.map((row) =>
    columns.map((col) => escapeCsvCell(row[col])).join(',')
  );
  return [header, ...lines].join('\r\n') + '\r\n';
}

export function createExportRouter(pool: pg.Pool, authenticate: RequestHandler): Router {
  const router = Router();
  router.use(authenticate);

  router.get('/', async (req: Request, res: Response) => {
    const userId = req.user!.id;
    const format = (req.query.format as string | undefined) ?? 'json';

    if (format === 'csv') {
      const table = req.query.table as string | undefined;
      if (!table || !EXPORT_TABLES.has(table)) {
        throw new HttpError(
          400,
          'validation_error',
          'table query parameter is required for CSV export (rep_entries, stretch_sessions, meditation_sessions, daily_plans)'
        );
      }

      const selectedTable = table as ExportTable;
      let columns: string[];
      let rows: Array<Record<string, unknown>>;

      if (selectedTable === 'rep_entries') {
        columns = [
          'id',
          'local_date',
          'timezone',
          'block',
          'exercise_id',
          'reps',
          'occurred_at',
          'device',
          'deleted_at',
          'seq',
        ];
        const result = await pool.query(
          `SELECT id, to_char(local_date, 'YYYY-MM-DD') AS local_date, timezone, block,
                  exercise_id, reps, occurred_at, device, deleted_at, seq
           FROM rep_entries
           WHERE user_id = $1
           ORDER BY seq ASC`,
          [userId]
        );
        rows = result.rows;
      } else if (selectedTable === 'stretch_sessions') {
        columns = [
          'id',
          'local_date',
          'timezone',
          'set_name',
          'active_seconds',
          'started_at',
          'ended_at',
          'occurred_at',
          'device',
          'deleted_at',
          'seq',
        ];
        const result = await pool.query(
          `SELECT id, to_char(local_date, 'YYYY-MM-DD') AS local_date, timezone, set_name,
                  active_seconds, started_at, ended_at, occurred_at, device, deleted_at, seq
           FROM stretch_sessions
           WHERE user_id = $1
           ORDER BY seq ASC`,
          [userId]
        );
        rows = result.rows;
      } else if (selectedTable === 'meditation_sessions') {
        columns = [
          'id',
          'local_date',
          'timezone',
          'practice',
          'seconds',
          'started_at',
          'ended_at',
          'occurred_at',
          'device',
          'deleted_at',
          'seq',
        ];
        const result = await pool.query(
          `SELECT id, to_char(local_date, 'YYYY-MM-DD') AS local_date, timezone, practice,
                  seconds, started_at, ended_at, occurred_at, device, deleted_at, seq
           FROM meditation_sessions
           WHERE user_id = $1
           ORDER BY seq ASC`,
          [userId]
        );
        rows = result.rows;
      } else {
        columns = [
          'local_date',
          'stretch_set',
          'legs_exercise_id',
          'core_exercise_id',
          'upper_exercise_id',
          'stretch_target_seconds',
          'meditate_target_seconds',
          'move_target_reps',
          'swapped',
          'updated_at',
        ];
        const result = await pool.query(
          `SELECT to_char(local_date, 'YYYY-MM-DD') AS local_date, stretch_set,
                  legs_exercise_id, core_exercise_id, upper_exercise_id,
                  stretch_target_seconds, meditate_target_seconds, move_target_reps,
                  swapped, updated_at
           FROM daily_plans
           WHERE user_id = $1
           ORDER BY local_date ASC`,
          [userId]
        );
        rows = result.rows;
      }

      const csv = toCsv(columns, rows);
      res
        .status(200)
        .setHeader('Content-Type', 'text/csv; charset=utf-8')
        .setHeader('Content-Disposition', `attachment; filename="${selectedTable}.csv"`)
        .send(csv);
      return;
    }

    const [settingsRes, goalsRes, plansRes, repsRes, stretchRes, meditateRes] = await Promise.all([
      pool.query(
        `SELECT s.work_hours, s.nudge_interval, s.equipment, s.breath_holds, s.language,
                s.updated_at, u.timezone
         FROM user_settings s
         JOIN users u ON u.id = s.user_id
         WHERE s.user_id = $1`,
        [userId]
      ),
      pool.query(
        `SELECT must, to_char(valid_from, 'YYYY-MM-DD') AS valid_from, target
         FROM goal_schedule
         WHERE user_id = $1
         ORDER BY must ASC, valid_from ASC`,
        [userId]
      ),
      pool.query(
        `SELECT to_char(local_date, 'YYYY-MM-DD') AS local_date, stretch_set,
                legs_exercise_id, core_exercise_id, upper_exercise_id,
                stretch_target_seconds, meditate_target_seconds, move_target_reps,
                swapped, updated_at
         FROM daily_plans
         WHERE user_id = $1
         ORDER BY local_date ASC`,
        [userId]
      ),
      pool.query(
        `SELECT id, to_char(local_date, 'YYYY-MM-DD') AS local_date, timezone, block,
                exercise_id, reps, occurred_at, device, deleted_at, seq
         FROM rep_entries
         WHERE user_id = $1
         ORDER BY seq ASC`,
        [userId]
      ),
      pool.query(
        `SELECT id, to_char(local_date, 'YYYY-MM-DD') AS local_date, timezone,
                set_name AS set, active_seconds, started_at, ended_at, occurred_at,
                device, deleted_at, seq
         FROM stretch_sessions
         WHERE user_id = $1
         ORDER BY seq ASC`,
        [userId]
      ),
      pool.query(
        `SELECT id, to_char(local_date, 'YYYY-MM-DD') AS local_date, timezone,
                practice, seconds, started_at, ended_at, occurred_at,
                device, deleted_at, seq
         FROM meditation_sessions
         WHERE user_id = $1
         ORDER BY seq ASC`,
        [userId]
      ),
    ]);

    res.status(200).json({
      exported_at: new Date().toISOString(),
      user: {
        id: req.user!.id,
        name: req.user!.name,
        email: req.user!.email,
        role: req.user!.role,
        timezone: req.user!.timezone,
      },
      settings: settingsRes.rows[0] ?? null,
      goals: goalsRes.rows,
      daily_plans: plansRes.rows,
      rep_entries: repsRes.rows.map((r) => ({ ...r, seq: Number(r.seq) })),
      stretch_sessions: stretchRes.rows.map((r) => ({ ...r, seq: Number(r.seq) })),
      meditation_sessions: meditateRes.rows.map((r) => ({ ...r, seq: Number(r.seq) })),
    });
  });

  return router;
}
