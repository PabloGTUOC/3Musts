import { createApp } from './app.js';
import { createPool } from './db.js';
import { runMigrations } from './migrate.js';

async function main(): Promise<void> {
  if (!process.env.JWT_SECRET) {
    throw new Error('JWT_SECRET environment variable is required');
  }

  const port = Number(process.env.PORT ?? 3000);
  const pool = createPool();

  const applied = await runMigrations(pool);
  if (applied.length > 0) {
    console.log(`Applied migrations: ${applied.join(', ')}`);
  }

  const app = createApp({ pool });
  const server = app.listen(port, () => {
    console.log(`3musts-api listening on port ${port}`);
  });

  const shutdown = async (): Promise<void> => {
    server.close();
    await pool.end();
    process.exit(0);
  };

  process.on('SIGTERM', () => void shutdown());
  process.on('SIGINT', () => void shutdown());
}

main().catch((err) => {
  console.error('Failed to start 3musts-api:', err);
  process.exit(1);
});
