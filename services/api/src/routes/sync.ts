import { Router, type Request, type RequestHandler, type Response } from 'express';
import type pg from 'pg';
import { withTransaction } from '../db.js';
import { isWithinSameDayCutoff } from '../domain/dates.js';
import type { Block } from '../domain/rotation.js';
import { isValidDateString, isValidTimeZone } from '../utils/validation.js';

type TargetType = 'rep_entry' | 'stretch_session' | 'meditation_session';
type RejectedReason = 'day_locked' | 'invalid' | 'not_found';

interface RepEntryInput {
  type: 'rep_entry';
  id: string;
  local_date: string;
  timezone: string;
  block: Block;
  exercise_id: string;
  reps: number;
  occurred_at: string;
  device: string;
}

interface StretchSessionInput {
  type: 'stretch_session';
  id: string;
  local_date: string;
  timezone: string;
  set: 'A' | 'B';
  active_seconds: number;
  started_at: string;
  ended_at: string;
  occurred_at: string;
  device: string;
}

type MeditationPractice =
  | 'breath_observation'
  | 'body_scan'
  | 'breath_counting'
  | 'loving_kindness'
  | 'focus_reset';

interface MeditationSessionInput {
  type: 'meditation_session';
  id: string;
  local_date: string;
  timezone: string;
  practice: MeditationPractice;
  seconds: number;
  started_at: string;
  ended_at: string;
  occurred_at: string;
  device: string;
}

interface DeleteInput {
  type: 'delete';
  target_type: TargetType;
  id: string;
  occurred_at: string;
}

type SyncInputChange =
  | RepEntryInput
  | StretchSessionInput
  | MeditationSessionInput
  | DeleteInput;

interface RejectedItem {
  id: string;
  reason: RejectedReason;
}

interface PullRow {
  seq: string;
  type: TargetType;
  id: string;
  local_date: string;
  timezone: string;
  block: Block | null;
  exercise_id: string | null;
  reps: number | null;
  set_name: 'A' | 'B' | null;
  active_seconds: number | null;
  practice: MeditationPractice | null;
  seconds: number | null;
  started_at: Date | null;
  ended_at: Date | null;
  occurred_at: Date;
  deleted_at: Date | null;
  device: string;
}

const PULL_PAGE_LIMIT = 500;

function parseDateInstant(value: string): Date | null {
  const date = new Date(value);
  return Number.isNaN(date.getTime()) ? null : date;
}

function tableNameFor(targetType: TargetType): 'rep_entries' | 'stretch_sessions' | 'meditation_sessions' {
  switch (targetType) {
    case 'rep_entry':
      return 'rep_entries';
    case 'stretch_session':
      return 'stretch_sessions';
    case 'meditation_session':
      return 'meditation_sessions';
  }
}

async function consumeTombstoneIfAny(
  client: pg.PoolClient,
  userId: string,
  targetType: TargetType,
  targetId: string,
  localDate: string,
  timezone: string
): Promise<Date | null> {
  const res = await client.query<{ occurred_at: Date }>(
    `DELETE FROM tombstones
     WHERE user_id = $1 AND target_type = $2 AND target_id = $3
     RETURNING occurred_at`,
    [userId, targetType, targetId]
  );
  const row = res.rows[0];
  if (!row) {
    return null;
  }
  const tombstoneTime = new Date(row.occurred_at);
  return isWithinSameDayCutoff(localDate, timezone, tombstoneTime) ? tombstoneTime : null;
}

export function createSyncRouter(pool: pg.Pool, authenticate: RequestHandler): Router {
  const router = Router();
  router.use(authenticate);

  router.post('/', async (req: Request, res: Response) => {
    const userId = req.user!.id;
    const { cursor: inputCursor, changes } = req.body as {
      cursor: number;
      changes: SyncInputChange[];
    };

    const payload = await withTransaction(pool, async (client) => {
      const lockRes = await client.query<{ last_seq: string }>(
        'SELECT last_seq FROM users WHERE id = $1 FOR UPDATE',
        [userId]
      );
      let lastSeq = Number(lockRes.rows[0].last_seq);
      const initialSeq = lastSeq;

      const exercisesRes = await client.query<{ id: string }>('SELECT id FROM exercises');
      const validExercises = new Set(exercisesRes.rows.map((r) => r.id));

      const rejected: RejectedItem[] = [];

      for (const change of changes) {
        if (change.type === 'rep_entry') {
          const occurredAt = parseDateInstant(change.occurred_at);
          if (
            !isValidDateString(change.local_date) ||
            !isValidTimeZone(change.timezone) ||
            !Number.isInteger(change.reps) ||
            change.reps < 1 ||
            change.reps > 1000 ||
            !validExercises.has(change.exercise_id) ||
            !occurredAt ||
            !change.device.trim()
          ) {
            rejected.push({ id: change.id, reason: 'invalid' });
            continue;
          }

          if (!isWithinSameDayCutoff(change.local_date, change.timezone, occurredAt)) {
            rejected.push({ id: change.id, reason: 'day_locked' });
            continue;
          }

          const existing = await client.query<{ user_id: string }>(
            'SELECT user_id FROM rep_entries WHERE id = $1',
            [change.id]
          );
          if (existing.rows[0]) {
            if (existing.rows[0].user_id !== userId) {
              rejected.push({ id: change.id, reason: 'invalid' });
            }
            continue;
          }

          const tombstoneDeletedAt = await consumeTombstoneIfAny(
            client,
            userId,
            'rep_entry',
            change.id,
            change.local_date,
            change.timezone
          );

          lastSeq += 1;
          await client.query(
            `INSERT INTO rep_entries (
               id, user_id, local_date, timezone, block, exercise_id, reps, occurred_at, device, deleted_at, seq
             )
             VALUES ($1, $2, $3::date, $4, $5, $6, $7, $8, $9, $10, $11)
             ON CONFLICT (id) DO NOTHING`,
            [
              change.id,
              userId,
              change.local_date,
              change.timezone,
              change.block,
              change.exercise_id,
              change.reps,
              occurredAt,
              change.device,
              tombstoneDeletedAt,
              lastSeq,
            ]
          );
        } else if (change.type === 'stretch_session') {
          const startedAt = parseDateInstant(change.started_at);
          const endedAt = parseDateInstant(change.ended_at);
          const occurredAt = parseDateInstant(change.occurred_at);

          if (
            !isValidDateString(change.local_date) ||
            !isValidTimeZone(change.timezone) ||
            !Number.isInteger(change.active_seconds) ||
            change.active_seconds < 0 ||
            change.active_seconds > 7200 ||
            !startedAt ||
            !endedAt ||
            !occurredAt ||
            endedAt.getTime() < startedAt.getTime() ||
            !change.device.trim()
          ) {
            rejected.push({ id: change.id, reason: 'invalid' });
            continue;
          }

          if (!isWithinSameDayCutoff(change.local_date, change.timezone, occurredAt)) {
            rejected.push({ id: change.id, reason: 'day_locked' });
            continue;
          }

          const existing = await client.query<{ user_id: string }>(
            'SELECT user_id FROM stretch_sessions WHERE id = $1',
            [change.id]
          );
          if (existing.rows[0]) {
            if (existing.rows[0].user_id !== userId) {
              rejected.push({ id: change.id, reason: 'invalid' });
            }
            continue;
          }

          const tombstoneDeletedAt = await consumeTombstoneIfAny(
            client,
            userId,
            'stretch_session',
            change.id,
            change.local_date,
            change.timezone
          );

          lastSeq += 1;
          await client.query(
            `INSERT INTO stretch_sessions (
               id, user_id, local_date, timezone, set_name, active_seconds,
               started_at, ended_at, occurred_at, device, deleted_at, seq
             )
             VALUES ($1, $2, $3::date, $4, $5, $6, $7, $8, $9, $10, $11, $12)
             ON CONFLICT (id) DO NOTHING`,
            [
              change.id,
              userId,
              change.local_date,
              change.timezone,
              change.set,
              change.active_seconds,
              startedAt,
              endedAt,
              occurredAt,
              change.device,
              tombstoneDeletedAt,
              lastSeq,
            ]
          );
        } else if (change.type === 'meditation_session') {
          const startedAt = parseDateInstant(change.started_at);
          const endedAt = parseDateInstant(change.ended_at);
          const occurredAt = parseDateInstant(change.occurred_at);

          if (
            !isValidDateString(change.local_date) ||
            !isValidTimeZone(change.timezone) ||
            !Number.isInteger(change.seconds) ||
            change.seconds < 0 ||
            change.seconds > 7200 ||
            !startedAt ||
            !endedAt ||
            !occurredAt ||
            endedAt.getTime() < startedAt.getTime() ||
            !change.device.trim()
          ) {
            rejected.push({ id: change.id, reason: 'invalid' });
            continue;
          }

          if (!isWithinSameDayCutoff(change.local_date, change.timezone, occurredAt)) {
            rejected.push({ id: change.id, reason: 'day_locked' });
            continue;
          }

          const existing = await client.query<{ user_id: string }>(
            'SELECT user_id FROM meditation_sessions WHERE id = $1',
            [change.id]
          );
          if (existing.rows[0]) {
            if (existing.rows[0].user_id !== userId) {
              rejected.push({ id: change.id, reason: 'invalid' });
            }
            continue;
          }

          const tombstoneDeletedAt = await consumeTombstoneIfAny(
            client,
            userId,
            'meditation_session',
            change.id,
            change.local_date,
            change.timezone
          );

          lastSeq += 1;
          await client.query(
            `INSERT INTO meditation_sessions (
               id, user_id, local_date, timezone, practice, seconds,
               started_at, ended_at, occurred_at, device, deleted_at, seq
             )
             VALUES ($1, $2, $3::date, $4, $5, $6, $7, $8, $9, $10, $11, $12)
             ON CONFLICT (id) DO NOTHING`,
            [
              change.id,
              userId,
              change.local_date,
              change.timezone,
              change.practice,
              change.seconds,
              startedAt,
              endedAt,
              occurredAt,
              change.device,
              tombstoneDeletedAt,
              lastSeq,
            ]
          );
        } else if (change.type === 'delete') {
          const occurredAt = parseDateInstant(change.occurred_at);
          if (!occurredAt) {
            rejected.push({ id: change.id, reason: 'invalid' });
            continue;
          }

          const table = tableNameFor(change.target_type);
          const targetRes = await client.query<{
            user_id: string;
            local_date: string;
            timezone: string;
            deleted_at: Date | null;
          }>(
            `SELECT user_id, to_char(local_date, 'YYYY-MM-DD') AS local_date, timezone, deleted_at
             FROM ${table}
             WHERE id = $1`,
            [change.id]
          );

          const target = targetRes.rows[0];
          if (!target) {
            await client.query(
              `INSERT INTO tombstones (user_id, target_type, target_id, occurred_at)
               VALUES ($1, $2, $3, $4)
               ON CONFLICT (user_id, target_type, target_id) DO NOTHING`,
              [userId, change.target_type, change.id, occurredAt]
            );
            continue;
          }

          if (target.user_id !== userId) {
            rejected.push({ id: change.id, reason: 'invalid' });
            continue;
          }

          if (target.deleted_at !== null) {
            continue;
          }

          if (!isWithinSameDayCutoff(target.local_date, target.timezone, occurredAt)) {
            rejected.push({ id: change.id, reason: 'day_locked' });
            continue;
          }

          lastSeq += 1;
          await client.query(
            `UPDATE ${table}
             SET deleted_at = $2, seq = $3
             WHERE id = $1 AND user_id = $4`,
            [change.id, occurredAt, lastSeq, userId]
          );
        }
      }

      if (lastSeq !== initialSeq) {
        await client.query('UPDATE users SET last_seq = $2 WHERE id = $1', [userId, lastSeq]);
      }

      const pullRes = await client.query<PullRow>(
        `SELECT seq, type, id, local_date, timezone,
                block, exercise_id, reps,
                set_name, active_seconds,
                practice, seconds,
                started_at, ended_at,
                occurred_at, deleted_at, device
         FROM (
           SELECT seq, 'rep_entry'::text AS type, id,
                  to_char(local_date, 'YYYY-MM-DD') AS local_date, timezone,
                  block, exercise_id, reps,
                  NULL::text AS set_name, NULL::int AS active_seconds,
                  NULL::text AS practice, NULL::int AS seconds,
                  NULL::timestamptz AS started_at, NULL::timestamptz AS ended_at,
                  occurred_at, deleted_at, device
           FROM rep_entries
           WHERE user_id = $1 AND seq > $2

           UNION ALL

           SELECT seq, 'stretch_session'::text AS type, id,
                  to_char(local_date, 'YYYY-MM-DD') AS local_date, timezone,
                  NULL::text AS block, NULL::text AS exercise_id, NULL::int AS reps,
                  set_name, active_seconds,
                  NULL::text AS practice, NULL::int AS seconds,
                  started_at, ended_at,
                  occurred_at, deleted_at, device
           FROM stretch_sessions
           WHERE user_id = $1 AND seq > $2

           UNION ALL

           SELECT seq, 'meditation_session'::text AS type, id,
                  to_char(local_date, 'YYYY-MM-DD') AS local_date, timezone,
                  NULL::text AS block, NULL::text AS exercise_id, NULL::int AS reps,
                  NULL::text AS set_name, NULL::int AS active_seconds,
                  practice, seconds,
                  started_at, ended_at,
                  occurred_at, deleted_at, device
           FROM meditation_sessions
           WHERE user_id = $1 AND seq > $2
         ) combined
         ORDER BY seq ASC
         LIMIT $3`,
        [userId, inputCursor, PULL_PAGE_LIMIT + 1]
      );

      const hasMore = pullRes.rows.length > PULL_PAGE_LIMIT;
      const slicedRows = hasMore ? pullRes.rows.slice(0, PULL_PAGE_LIMIT) : pullRes.rows;

      const pulledChanges = slicedRows.map((row) => {
        const deletedAt = row.deleted_at ? new Date(row.deleted_at).toISOString() : null;
        const occurredAt = new Date(row.occurred_at).toISOString();
        const seq = Number(row.seq);

        if (row.type === 'rep_entry') {
          return {
            seq,
            type: 'rep_entry' as const,
            id: row.id,
            local_date: row.local_date,
            timezone: row.timezone,
            block: row.block!,
            exercise_id: row.exercise_id!,
            reps: row.reps!,
            occurred_at: occurredAt,
            deleted_at: deletedAt,
            device: row.device,
          };
        }
        if (row.type === 'stretch_session') {
          return {
            seq,
            type: 'stretch_session' as const,
            id: row.id,
            local_date: row.local_date,
            timezone: row.timezone,
            set: row.set_name!,
            active_seconds: row.active_seconds!,
            started_at: new Date(row.started_at!).toISOString(),
            ended_at: new Date(row.ended_at!).toISOString(),
            occurred_at: occurredAt,
            deleted_at: deletedAt,
            device: row.device,
          };
        }
        return {
          seq,
          type: 'meditation_session' as const,
          id: row.id,
          local_date: row.local_date,
          timezone: row.timezone,
          practice: row.practice!,
          seconds: row.seconds!,
          started_at: new Date(row.started_at!).toISOString(),
          ended_at: new Date(row.ended_at!).toISOString(),
          occurred_at: occurredAt,
          deleted_at: deletedAt,
          device: row.device,
        };
      });

      const nextCursor =
        pulledChanges.length > 0 ? pulledChanges[pulledChanges.length - 1].seq : inputCursor;

      const plansMetaRes = await client.query<{ plans_updated_at: Date | null }>(
        'SELECT MAX(updated_at) AS plans_updated_at FROM daily_plans WHERE user_id = $1',
        [userId]
      );
      const settingsMetaRes = await client.query<{ updated_at: Date | null }>(
        'SELECT updated_at FROM user_settings WHERE user_id = $1',
        [userId]
      );

      const plansUpdatedAt = plansMetaRes.rows[0]?.plans_updated_at
        ? new Date(plansMetaRes.rows[0].plans_updated_at).toISOString()
        : null;
      const settingsUpdatedAt = settingsMetaRes.rows[0]?.updated_at
        ? new Date(settingsMetaRes.rows[0].updated_at).toISOString()
        : null;

      return {
        cursor: nextCursor,
        changes: pulledChanges,
        has_more: hasMore,
        rejected,
        plans_updated_at: plansUpdatedAt,
        settings_updated_at: settingsUpdatedAt,
      };
    });

    res.status(200).json(payload);
  });

  return router;
}
