#!/usr/bin/env node
import { createPool, withTransaction } from '../db.js';
import { runMigrations } from '../migrate.js';
import { createUserWithDefaults } from '../services/users.js';
import { hashPassword } from '../utils/crypto.js';

const DEV_EMAIL = 'dev@3musts.local';
const DEV_PASSWORD = 'devpassword123';
const DEV_NAME = 'Dev User';
const DEV_TIMEZONE = 'Europe/Madrid';

async function main(): Promise<void> {
  if (process.env.NODE_ENV === 'production') {
    console.error('Refusing to run seed-dev when NODE_ENV=production');
    process.exit(1);
  }
  if (process.env.ALLOW_DEV_SEED !== '1') {
    console.error('Refusing to run seed-dev without ALLOW_DEV_SEED=1');
    process.exit(1);
  }

  const pool = createPool();
  try {
    await runMigrations(pool);

    const existing = await pool.query<{ id: string; email: string }>(
      'SELECT id, email FROM users WHERE email = $1',
      [DEV_EMAIL]
    );
    if (existing.rows[0]) {
      console.log(`Dev user already exists: ${existing.rows[0].email} (${existing.rows[0].id})`);
      return;
    }

    const passwordHash = await hashPassword(DEV_PASSWORD);
    const user = await withTransaction(pool, (client) =>
      createUserWithDefaults(client, {
        name: DEV_NAME,
        email: DEV_EMAIL,
        passwordHash,
        role: 'admin',
        timezone: DEV_TIMEZONE,
      })
    );

    console.log(`Created dev user ${user.email} (${user.id})`);
  } finally {
    await pool.end();
  }
}

main().catch((err) => {
  console.error('seed-dev failed:', err instanceof Error ? err.message : err);
  process.exit(1);
});
