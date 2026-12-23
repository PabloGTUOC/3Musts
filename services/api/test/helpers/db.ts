import crypto from 'node:crypto';
import type { AddressInfo } from 'node:net';
import type { Server } from 'node:http';
import pg from 'pg';
import { createApp } from '../../src/app.js';
import { withTransaction } from '../../src/db.js';
import { runMigrations } from '../../src/migrate.js';
import { createUserWithDefaults, type UserRecord, type UserRole } from '../../src/services/users.js';
import { hashPassword } from '../../src/utils/crypto.js';

export const TEST_JWT_SECRET = 'test-only-jwt-secret-must-be-long-enough';

export interface TestSchemaContext {
  pool: pg.Pool;
  schema: string;
  cleanup: () => Promise<void>;
}

export async function createTestSchema(): Promise<TestSchemaContext> {
  const databaseUrl = process.env.DATABASE_URL;
  if (!databaseUrl) {
    throw new Error('DATABASE_URL must be set to run PostgreSQL integration tests');
  }

  const schema = `test_${crypto.randomUUID().replace(/-/g, '')}`;
  const adminPool = new pg.Pool({ connectionString: databaseUrl });

  // Serialize extension installation across concurrent test workers.
  const adminClient = await adminPool.connect();
  try {
    await adminClient.query('SELECT pg_advisory_lock(938472)');
    try {
      await adminClient.query('CREATE EXTENSION IF NOT EXISTS pgcrypto SCHEMA public');
      await adminClient.query(`CREATE SCHEMA "${schema}"`);
    } finally {
      await adminClient.query('SELECT pg_advisory_unlock(938472)');
    }
  } finally {
    adminClient.release();
  }

  const pool = new pg.Pool({
    connectionString: databaseUrl,
    options: `-c search_path=${schema},public`,
  });

  await runMigrations(pool);

  return {
    pool,
    schema,
    cleanup: async () => {
      await pool.end();
      await adminPool.query(`DROP SCHEMA IF EXISTS "${schema}" CASCADE`);
      await adminPool.end();
    },
  };
}

export async function startTestServer(
  pool: pg.Pool,
  options?: { mediaDir?: string }
): Promise<{ baseUrl: string; close: () => Promise<void> }> {
  const app = createApp({
    pool,
    jwtSecret: TEST_JWT_SECRET,
    mediaDir: options?.mediaDir,
  });

  const server: Server = await new Promise((resolve) => {
    const s = app.listen(0, '127.0.0.1', () => resolve(s));
  });

  const { port } = server.address() as AddressInfo;
  return {
    baseUrl: `http://127.0.0.1:${port}`,
    close: () =>
      new Promise<void>((resolve, reject) => {
        server.close((err) => (err ? reject(err) : resolve()));
      }),
  };
}

export async function seedUser(
  pool: pg.Pool,
  input: {
    name?: string;
    email: string;
    password: string;
    role?: UserRole;
    timezone?: string;
  }
): Promise<UserRecord> {
  const passwordHash = await hashPassword(input.password);
  return withTransaction(pool, (client) =>
    createUserWithDefaults(client, {
      name: input.name ?? 'Test User',
      email: input.email,
      passwordHash,
      role: input.role ?? 'member',
      timezone: input.timezone ?? 'Europe/Madrid',
    })
  );
}
