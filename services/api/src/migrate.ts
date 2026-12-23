import fs from 'node:fs/promises';
import path from 'node:path';
import type pg from 'pg';

const DEFAULT_MIGRATIONS_DIR = path.resolve(import.meta.dirname, '../migrations');

/**
 * Applies pending SQL migration files in lexical order inside individual transactions.
 */
export async function runMigrations(
  pool: pg.Pool,
  migrationsDir: string = DEFAULT_MIGRATIONS_DIR
): Promise<string[]> {
  await pool.query(`
    CREATE TABLE IF NOT EXISTS schema_migrations (
      name TEXT PRIMARY KEY,
      applied_at TIMESTAMPTZ NOT NULL DEFAULT now()
    )
  `);

  const entries = await fs.readdir(migrationsDir);
  const files = entries
    .filter((file) => /^\d+_.+\.sql$/.test(file))
    .sort((a, b) => a.localeCompare(b));

  const applied: string[] = [];
  const client = await pool.connect();

  try {
    const existingRes = await client.query<{ name: string }>('SELECT name FROM schema_migrations');
    const existing = new Set(existingRes.rows.map((row) => row.name));

    for (const file of files) {
      if (existing.has(file)) {
        continue;
      }
      const sql = await fs.readFile(path.join(migrationsDir, file), 'utf8');
      await client.query('BEGIN');
      try {
        await client.query(sql);
        await client.query('INSERT INTO schema_migrations (name) VALUES ($1)', [file]);
        await client.query('COMMIT');
        applied.push(file);
      } catch (err) {
        await client.query('ROLLBACK');
        throw err;
      }
    }
  } finally {
    client.release();
  }

  return applied;
}
