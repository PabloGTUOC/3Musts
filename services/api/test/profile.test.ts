import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { targetsFor } from '../src/domain/goals.js';
import { createTestSchema, seedUser, startTestServer, type TestSchemaContext } from './helpers/db.js';

describe('Settings and goal schedule', () => {
  let db: TestSchemaContext;
  let baseUrl: string;
  let closeServer: () => Promise<void>;
  let userId: string;
  let accessToken: string;

  beforeAll(async () => {
    db = await createTestSchema();
    const srv = await startTestServer(db.pool);
    baseUrl = srv.baseUrl;
    closeServer = srv.close;

    const user = await seedUser(db.pool, {
      name: 'Pablo',
      email: 'pablo@example.com',
      password: 'very-secure-password-123',
      role: 'member',
      timezone: 'Europe/Madrid',
    });
    userId = user.id;

    const loginRes = await fetch(`${baseUrl}/v1/auth/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email: 'pablo@example.com',
        password: 'very-secure-password-123',
        device_name: 'iPhone',
      }),
    });
    const loginBody = (await loginRes.json()) as { access_token: string };
    accessToken = loginBody.access_token;
  });

  afterAll(async () => {
    await closeServer();
    await db.cleanup();
  });

  it('resolves the 6 default meditation target dates via targetsFor', async () => {
    const cases: Array<[string, number]> = [
      ['2027-03-31', 5],
      ['2027-04-01', 7],
      ['2027-06-30', 7],
      ['2027-07-01', 10],
      ['2027-09-30', 10],
      ['2027-10-01', 15],
    ];

    for (const [date, expectedMinutes] of cases) {
      const targets = await targetsFor(userId, date, db.pool);
      expect(targets.meditate).toBe(expectedMinutes);
      expect(targets.stretch).toBe(540);
      expect(targets.move).toBe(100);
    }
  });

  it('gets and patches user settings with last-write-wins merge', async () => {
    const getRes = await fetch(`${baseUrl}/v1/me/settings`, {
      headers: { Authorization: `Bearer ${accessToken}` },
    });
    expect(getRes.status).toBe(200);
    const initial = (await getRes.json()) as {
      work_hours: { start: string; end: string; days: number[] };
      nudge_interval: number;
      equipment: string[];
      breath_holds: boolean;
      language: string;
      timezone: string;
      updated_at: string;
    };
    expect(initial.work_hours).toEqual({ start: '09:00', end: '18:00', days: [1, 2, 3, 4, 5] });
    expect(initial.nudge_interval).toBe(90);
    expect(initial.equipment).toEqual([]);
    expect(initial.breath_holds).toBe(true);
    expect(initial.language).toBe('en');
    expect(initial.timezone).toBe('Europe/Madrid');
    expect(initial.updated_at).toBeTypeOf('string');

    const patchRes = await fetch(`${baseUrl}/v1/me/settings`, {
      method: 'PATCH',
      headers: {
        Authorization: `Bearer ${accessToken}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        breath_holds: false,
        timezone: 'Europe/Berlin',
      }),
    });
    expect(patchRes.status).toBe(200);
    const patched = (await patchRes.json()) as typeof initial;
    expect(patched.breath_holds).toBe(false);
    expect(patched.timezone).toBe('Europe/Berlin');
    expect(patched.nudge_interval).toBe(90);
    expect(Date.parse(patched.updated_at)).toBeGreaterThanOrEqual(Date.parse(initial.updated_at));
  });

  it('replaces goal schedule on PUT /v1/me/goals and requires every must', async () => {
    const missingMustRes = await fetch(`${baseUrl}/v1/me/goals`, {
      method: 'PUT',
      headers: {
        Authorization: `Bearer ${accessToken}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        goals: [
          { must: 'stretch', valid_from: '2000-01-01', target: 540 },
          { must: 'move', valid_from: '2000-01-01', target: 100 },
        ],
      }),
    });
    expect(missingMustRes.status).toBe(400);

    const putRes = await fetch(`${baseUrl}/v1/me/goals`, {
      method: 'PUT',
      headers: {
        Authorization: `Bearer ${accessToken}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        goals: [
          { must: 'stretch', valid_from: '2000-01-01', target: 540 },
          { must: 'move', valid_from: '2000-01-01', target: 120 },
          { must: 'meditate', valid_from: '2000-01-01', target: 8 },
        ],
      }),
    });
    expect(putRes.status).toBe(200);

    const getRes = await fetch(`${baseUrl}/v1/me/goals`, {
      headers: { Authorization: `Bearer ${accessToken}` },
    });
    expect(getRes.status).toBe(200);
    const body = (await getRes.json()) as {
      goals: Array<{ must: string; valid_from: string; target: number }>;
    };
    expect(body.goals).toEqual([
      { must: 'meditate', valid_from: '2000-01-01', target: 8 },
      { must: 'move', valid_from: '2000-01-01', target: 120 },
      { must: 'stretch', valid_from: '2000-01-01', target: 540 },
    ]);
  });
});
