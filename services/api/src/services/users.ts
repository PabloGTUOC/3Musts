import type pg from 'pg';
import { DEFAULT_GOALS } from '../domain/goals.js';
import { HttpError } from '../errors.js';
import { normalizeEmail } from '../utils/validation.js';

export type UserRole = 'admin' | 'member';

export interface UserRecord {
  id: string;
  name: string;
  email: string;
  role: UserRole;
  timezone: string;
}

export interface CreateUserInput {
  name: string;
  email: string;
  passwordHash: string;
  role: UserRole;
  timezone: string;
}

export const DEFAULT_WORK_HOURS = {
  start: '09:00',
  end: '18:00',
  days: [1, 2, 3, 4, 5],
} as const;

export const DEFAULT_SETTINGS = {
  work_hours: DEFAULT_WORK_HOURS,
  nudge_interval: 90,
  equipment: [] as string[],
  breath_holds: true,
  language: 'en' as const,
};

/**
 * Inserts a new user together with default user_settings and goal_schedule rows.
 */
export async function createUserWithDefaults(
  client: pg.PoolClient,
  input: CreateUserInput
): Promise<UserRecord> {
  const email = normalizeEmail(input.email);

  let userRes: pg.QueryResult<UserRecord>;
  try {
    userRes = await client.query<UserRecord>(
      `INSERT INTO users (name, email, password_hash, role, timezone)
       VALUES ($1, $2, $3, $4, $5)
       RETURNING id, name, email, role, timezone`,
      [input.name.trim(), email, input.passwordHash, input.role, input.timezone]
    );
  } catch (err) {
    if (
      typeof err === 'object' &&
      err !== null &&
      'code' in err &&
      err.code === '23505'
    ) {
      throw new HttpError(409, 'email_exists', 'An account with this email already exists');
    }
    throw err;
  }

  const user = userRes.rows[0];

  await client.query(
    `INSERT INTO user_settings (user_id, work_hours, nudge_interval, equipment, breath_holds, language)
     VALUES ($1, $2::jsonb, $3, $4::jsonb, $5, $6)`,
    [
      user.id,
      JSON.stringify(DEFAULT_SETTINGS.work_hours),
      DEFAULT_SETTINGS.nudge_interval,
      JSON.stringify(DEFAULT_SETTINGS.equipment),
      DEFAULT_SETTINGS.breath_holds,
      DEFAULT_SETTINGS.language,
    ]
  );

  for (const goal of DEFAULT_GOALS) {
    await client.query(
      `INSERT INTO goal_schedule (user_id, must, valid_from, target)
       VALUES ($1, $2, $3::date, $4)`,
      [user.id, goal.must, goal.valid_from, goal.target]
    );
  }

  return user;
}
