import fs from 'node:fs/promises';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { sha256Hex } from '../src/utils/crypto.js';
import { createTestSchema, seedUser, startTestServer, type TestSchemaContext } from './helpers/db.js';

function rawGet(
  baseUrl: string,
  rawPath: string,
  headers: Record<string, string> = {}
): Promise<{ status: number }> {
  const url = new URL(baseUrl);
  return new Promise((resolve, reject) => {
    const req = http.request(
      {
        hostname: url.hostname,
        port: Number(url.port),
        path: rawPath,
        method: 'GET',
        headers,
      },
      (res) => {
        res.resume();
        res.on('end', () => resolve({ status: res.statusCode ?? 0 }));
      }
    );
    req.on('error', reject);
    req.end();
  });
}

describe('Catalogue and media endpoints', () => {
  let db: TestSchemaContext;
  let baseUrl: string;
  let closeServer: () => Promise<void>;
  let tempRoot: string;
  let mediaDir: string;
  let accessToken: string;

  beforeAll(async () => {
    db = await createTestSchema();
    tempRoot = await fs.mkdtemp(path.join(os.tmpdir(), '3musts-media-test-'));
    mediaDir = path.join(tempRoot, 'media');
    await fs.mkdir(path.join(mediaDir, 'repdb/push-up'), { recursive: true });
    await fs.writeFile(path.join(mediaDir, 'repdb/push-up/main.webp'), Buffer.from('fake-webp'));
    await fs.writeFile(path.join(tempRoot, 'secret.txt'), 'top-secret');

    await db.pool.query(
      `INSERT INTO exercises (id, source, names, description, instructions, tips, muscles, difficulty, images, is_unilateral)
       VALUES
         (
           'repdb:push-up',
           'repdb',
           '{"en":"Push-Up"}'::jsonb,
           '{"en":"Classic upper-body push."}'::jsonb,
           '{"en":["Lower chest."]}'::jsonb,
           '{"en":["Keep core braced."]}'::jsonb,
           '{"primary":["pectoralis_major"],"secondary":["triceps_brachii"]}'::jsonb,
           'beginner',
           '[{"role":"start","path":"repdb/push-up/start.webp"},{"role":"peak","path":"repdb/push-up/peak.webp"}]'::jsonb,
           false
         ),
         (
           'custom:exhale-reset',
           'custom',
           '{"en":"Exhale Reset"}'::jsonb,
           '{"en":"Gentle breathing reset."}'::jsonb,
           '{"en":["Breathe out."]}'::jsonb,
           '{"en":["Relax your jaw."]}'::jsonb,
           '{"primary":["transverse_abdominis"],"secondary":[]}'::jsonb,
           'beginner',
           '[]'::jsonb,
           false
         )`
    );
    await db.pool.query(
      `INSERT INTO pool_items (exercise_id, block, load, standing, emphasis, equipment)
       VALUES ('repdb:push-up', 'upper', 'H', false, NULL, '[]'::jsonb)`
    );
    await db.pool.query(
      `INSERT INTO stretch_sets (id, data)
       VALUES ('A', '{"steps":[{"exercise_id":"custom:exhale-reset"}]}'::jsonb)`
    );
    await db.pool.query(
      `INSERT INTO meditations (id, data)
       VALUES ('default', '{"warning":"Return to normal breathing if you feel dizzy."}'::jsonb)`
    );

    const srv = await startTestServer(db.pool, { mediaDir });
    baseUrl = srv.baseUrl;
    closeServer = srv.close;

    await seedUser(db.pool, {
      name: 'Media Tester',
      email: 'media@example.com',
      password: 'media-password-1234',
    });
    const loginRes = await fetch(`${baseUrl}/v1/auth/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email: 'media@example.com',
        password: 'media-password-1234',
        device_name: 'iPhone',
      }),
    });
    const loginBody = (await loginRes.json()) as { access_token: string };
    accessToken = loginBody.access_token;
  });

  afterAll(async () => {
    await closeServer();
    await fs.rm(tempRoot, { recursive: true, force: true });
    await db.cleanup();
  });

  it('requires auth for catalogue and supports strong sha256 ETag 304', async () => {
    const unauthRes = await fetch(`${baseUrl}/v1/catalogue`);
    expect(unauthRes.status).toBe(401);

    const firstRes = await fetch(`${baseUrl}/v1/catalogue`, {
      headers: { Authorization: `Bearer ${accessToken}` },
    });
    expect(firstRes.status).toBe(200);

    const rawBody = await firstRes.text();
    const etag = firstRes.headers.get('etag');
    expect(etag).toBe(`"${sha256Hex(rawBody)}"`);

    const parsed = JSON.parse(rawBody) as {
      exercises: Array<Record<string, unknown>>;
      stretch_sets: Record<string, unknown>;
      meditations: Record<string, unknown>;
    };
    const pushUp = parsed.exercises.find((e) => e.id === 'repdb:push-up');
    expect(pushUp).toMatchObject({
      id: 'repdb:push-up',
      block: 'upper',
      load: 'H',
      standing: false,
      difficulty: 'beginner',
      description: { en: 'Classic upper-body push.' },
      tips: { en: ['Keep core braced.'] },
      muscles: { primary: ['pectoralis_major'], secondary: ['triceps_brachii'] },
      images: [
        { role: 'start', path: 'repdb/push-up/start.webp' },
        { role: 'peak', path: 'repdb/push-up/peak.webp' },
      ],
      equipment: [],
    });
    expect(parsed.stretch_sets).toHaveProperty('A');
    expect(parsed.meditations).toHaveProperty('warning');

    const notModifiedRes = await fetch(`${baseUrl}/v1/catalogue`, {
      headers: {
        Authorization: `Bearer ${accessToken}`,
        'If-None-Match': etag!,
      },
    });
    expect(notModifiedRes.status).toBe(304);
    expect(notModifiedRes.headers.get('etag')).toBe(etag);
  });

  it('requires auth for media, serves valid images, and blocks path traversal', async () => {
    const unauthRes = await fetch(`${baseUrl}/v1/media/repdb/push-up/main.webp`);
    expect(unauthRes.status).toBe(401);

    const okRes = await fetch(`${baseUrl}/v1/media/repdb/push-up/main.webp`, {
      headers: { Authorization: `Bearer ${accessToken}` },
    });
    expect(okRes.status).toBe(200);
    expect(okRes.headers.get('cache-control')).toBe('private, max-age=31536000, immutable');
    expect(okRes.headers.get('content-type')).toBe('image/webp');
    expect(await okRes.text()).toBe('fake-webp');

    const missingRes = await fetch(`${baseUrl}/v1/media/repdb/push-up/missing.webp`, {
      headers: { Authorization: `Bearer ${accessToken}` },
    });
    expect(missingRes.status).toBe(404);

    // Encoded slash traversal and raw dot-dot segment traversal must both be blocked.
    const encodedTraversal = await fetch(`${baseUrl}/v1/media/..%2Fsecret.txt`, {
      headers: { Authorization: `Bearer ${accessToken}` },
    });
    expect(encodedTraversal.status).toBe(400);

    const rawTraversal = await rawGet(baseUrl, '/v1/media/%2e%2e/secret.txt', {
      Authorization: `Bearer ${accessToken}`,
    });
    expect(rawTraversal.status).toBe(400);

    const rawNestedTraversal = await rawGet(baseUrl, '/v1/media/repdb/..%2f..%2fsecret.txt', {
      Authorization: `Bearer ${accessToken}`,
    });
    expect(rawNestedTraversal.status).toBe(400);
  });
});
