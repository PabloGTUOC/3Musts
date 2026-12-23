#!/usr/bin/env node
import readline from 'node:readline/promises';
import { createPool, withTransaction } from '../db.js';
import { runMigrations } from '../migrate.js';
import { createUserWithDefaults } from '../services/users.js';
import { hashPassword } from '../utils/crypto.js';
import { isValidTimeZone, normalizeEmail } from '../utils/validation.js';

function promptHidden(promptText: string): Promise<string> {
  return new Promise((resolve, reject) => {
    const stdin = process.stdin;
    const stdout = process.stdout;
    stdout.write(promptText);

    const wasRaw = Boolean(stdin.isRaw);
    stdin.setEncoding('utf8');
    stdin.setRawMode(true);
    stdin.resume();

    let value = '';

    const cleanup = (): void => {
      stdin.removeListener('data', onData);
      stdin.setRawMode(wasRaw);
      stdin.pause();
    };

    const onData = (chunk: string): void => {
      for (const ch of chunk) {
        if (ch === '\r' || ch === '\n') {
          cleanup();
          stdout.write('\n');
          resolve(value);
          return;
        }
        if (ch === '\u0003') {
          cleanup();
          stdout.write('\n');
          reject(new Error('Aborted'));
          return;
        }
        if (ch === '\u007f' || ch === '\b') {
          value = value.slice(0, -1);
          continue;
        }
        value += ch;
      }
    };

    stdin.on('data', onData);
  });
}

async function main(): Promise<void> {
  if (!process.stdin.isTTY || !process.stdout.isTTY) {
    console.error('create-admin requires an interactive TTY');
    process.exit(1);
  }

  const rawEmail = process.env.ADMIN_EMAIL;
  if (!rawEmail || !rawEmail.trim()) {
    console.error('ADMIN_EMAIL environment variable is required');
    process.exit(1);
  }

  const email = normalizeEmail(rawEmail);
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
    console.error(`Invalid ADMIN_EMAIL: ${rawEmail}`);
    process.exit(1);
  }

  const pool = createPool();
  try {
    await runMigrations(pool);

    const existing = await pool.query('SELECT id FROM users WHERE email = $1', [email]);
    if (existing.rowCount && existing.rowCount > 0) {
      console.error(`An account already exists for ${email}`);
      process.exit(1);
    }

    const rl = readline.createInterface({
      input: process.stdin,
      output: process.stdout,
    });
    const name = (await rl.question('Admin name: ')).trim();
    rl.close();

    if (!name) {
      console.error('Name cannot be empty');
      process.exit(1);
    }

    const password = await promptHidden('Password (min 10 chars): ');
    if (password.length < 10) {
      console.error('Password must be at least 10 characters');
      process.exit(1);
    }

    const confirm = await promptHidden('Confirm password: ');
    if (password !== confirm) {
      console.error('Passwords do not match');
      process.exit(1);
    }

    const envTz = process.env.TZ ?? 'UTC';
    const timezone = isValidTimeZone(envTz) ? envTz : 'UTC';
    const passwordHash = await hashPassword(password);

    const user = await withTransaction(pool, (client) =>
      createUserWithDefaults(client, {
        name,
        email,
        passwordHash,
        role: 'admin',
        timezone,
      })
    );

    console.log(`Created admin user ${user.email} (${user.id})`);
  } finally {
    await pool.end();
  }
}

main().catch((err) => {
  console.error('create-admin failed:', err instanceof Error ? err.message : err);
  process.exit(1);
});
