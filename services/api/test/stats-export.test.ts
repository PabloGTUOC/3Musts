import crypto from 'node:crypto';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { isWithinSameDayCutoff, localDateInTimezone } from '../src/domain/dates.js';
import { computeStreaks, evaluateDay, type DayCompletionFlags } from '../src/domain/days.js';
import { seedCatalogueFromContent } from './helpers/catalogue.js';
import { createTestSchema, seedUser, startTestServer, type TestSchemaContext } from './helpers/db.js';

describe('Stats, streaks, and export', () => {
  let db: TestSchemaContext;
  let baseUrl: string;
  let closeServer: () => Promise<void>;
  let token: string;
  let otherToken: string;

  beforeAll(async () => {
    db = await createTestSchema();
    await seedCatalogueFromContent(db.pool);
    const srv = await startTestServer(db.pool);
    baseUrl = srv.baseUrl;
    closeServer = srv.close;

    await seedUser(db.pool, {
      name: 'Stats User',
      email: 'stats@example.com',
      password: 'stats-password-1234',
      timezone: 'Europe/Madrid',
    });
    await seedUser(db.pool, {
      name: 'Other User',
      email: 'otherstats@example.com',
      password: 'other-password-1234',
      timezone: 'Europe/Madrid',
    });

    const loginRes = await fetch(`${baseUrl}/v1/auth/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email: 'stats@example.com',
        password: 'stats-password-1234',
        device_name: 'iPhone',
      }),
    });
    token = ((await loginRes.json()) as { access_token: string }).access_token;

    const otherRes = await fetch(`${baseUrl}/v1/auth/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email: 'otherstats@example.com',
        password: 'other-password-1234',
        device_name: 'iPhone',
      }),
    });
    otherToken = ((await otherRes.json()) as { access_token: string }).access_token;
  });

  afterAll(async () => {
    await closeServer();
    await db.cleanup();
  });

  it('computes streaks across midnight, DST transitions, travel timezones, and in-progress today', () => {
    // Midnight boundary: 23:59 and 00:01 local -> 2 dates.
    const d1 = localDateInTimezone(new Date('2027-03-27T23:59:00+01:00'), 'Europe/Madrid');
    const d2 = localDateInTimezone(new Date('2027-03-28T00:01:00+01:00'), 'Europe/Madrid');
    expect(d1).toBe('2027-03-27');
    expect(d2).toBe('2027-03-28');

    // Spring DST (2027-03-28, 23h day) and Autumn DST (2027-10-31, 25h day) in Europe/Madrid.
    expect(isWithinSameDayCutoff('2027-03-28', 'Europe/Madrid', new Date('2027-03-28T21:59:59Z'))).toBe(true);
    expect(isWithinSameDayCutoff('2027-03-28', 'Europe/Madrid', new Date('2027-03-28T22:00:00Z'))).toBe(false);
    expect(isWithinSameDayCutoff('2027-10-31', 'Europe/Madrid', new Date('2027-10-31T22:59:59Z'))).toBe(true);
    expect(isWithinSameDayCutoff('2027-10-31', 'Europe/Madrid', new Date('2027-10-31T23:00:00Z'))).toBe(false);

    const springMap = new Map<string, DayCompletionFlags>([
      ['2027-03-27', { stretch: true, meditate: true, move: true, complete: true }],
      ['2027-03-28', { stretch: true, meditate: true, move: true, complete: true }],
      ['2027-03-29', { stretch: true, meditate: true, move: true, complete: true }],
      // 2027-03-30 (today) is still in progress: stretch done, overall incomplete -> does NOT break streak.
      ['2027-03-30', { stretch: true, meditate: false, move: false, complete: false }],
    ]);
    const springStreaks = computeStreaks(springMap, '2027-03-30');
    expect(springStreaks.overall).toEqual({ current: 3, best: 3 });
    expect(springStreaks.stretch).toEqual({ current: 4, best: 4 });
    expect(springStreaks.meditate).toEqual({ current: 3, best: 3 });
    expect(springStreaks.move).toEqual({ current: 3, best: 3 });

    // Autumn DST streak.
    const autumnMap = new Map<string, DayCompletionFlags>([
      ['2027-10-30', { stretch: true, meditate: true, move: true, complete: true }],
      ['2027-10-31', { stretch: true, meditate: true, move: true, complete: true }],
      ['2027-11-01', { stretch: true, meditate: true, move: true, complete: true }],
    ]);
    expect(computeStreaks(autumnMap, '2027-11-01').overall).toEqual({ current: 3, best: 3 });
  });

  it('evaluates travel across timezones (Madrid -> New York -> Tokyo) and non-carryover reps via /v1/stats/*', async () => {
    const pushDay = async (
      localDate: string,
      timezone: string,
      occurredAt: string,
      opts?: { extraLegs?: number; skipMeditate?: boolean }
    ) => {
      const changes: unknown[] = [
        {
          type: 'rep_entry',
          id: crypto.randomUUID(),
          local_date: localDate,
          timezone,
          block: 'legs',
          exercise_id: 'repdb:bodyweight-squat',
          reps: 100 + (opts?.extraLegs ?? 0),
          occurred_at: occurredAt,
          device: 'iphone',
        },
        {
          type: 'rep_entry',
          id: crypto.randomUUID(),
          local_date: localDate,
          timezone,
          block: 'core',
          exercise_id: 'repdb:dead-bug',
          reps: 100,
          occurred_at: occurredAt,
          device: 'iphone',
        },
        {
          type: 'rep_entry',
          id: crypto.randomUUID(),
          local_date: localDate,
          timezone,
          block: 'upper',
          exercise_id: 'repdb:wall-push-ups',
          reps: 100,
          occurred_at: occurredAt,
          device: 'iphone',
        },
        {
          type: 'stretch_session',
          id: crypto.randomUUID(),
          local_date: localDate,
          timezone,
          set: 'A',
          active_seconds: 540,
          started_at: occurredAt,
          ended_at: occurredAt,
          occurred_at: occurredAt,
          device: 'iphone',
        },
      ];
      if (!opts?.skipMeditate) {
        changes.push({
          type: 'meditation_session',
          id: crypto.randomUUID(),
          local_date: localDate,
          timezone,
          practice: 'breath_observation',
          seconds: 300,
          started_at: occurredAt,
          ended_at: occurredAt,
          occurred_at: occurredAt,
          device: 'iphone',
        });
      }

      const res = await fetch(`${baseUrl}/v1/sync`, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${token}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({ cursor: 0, changes }),
      });
      expect(res.status).toBe(200);
      const body = (await res.json()) as { rejected: unknown[] };
      expect(body.rejected).toEqual([]);
    };

    // Day 1 in Madrid (with 50 extra legs reps that must NOT carry over to Day 2).
    await pushDay('2027-02-01', 'Europe/Madrid', '2027-02-01T14:00:00+01:00', { extraLegs: 50 });
    // Day 2 in New York (2 logs in 2 timezones on the same local_date -> counts as 1 day).
    await pushDay('2027-02-02', 'America/New_York', '2027-02-02T12:00:00-05:00');
    await fetch(`${baseUrl}/v1/sync`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${token}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        cursor: 0,
        changes: [
          {
            type: 'rep_entry',
            id: crypto.randomUUID(),
            local_date: '2027-02-02',
            timezone: 'Asia/Tokyo',
            block: 'legs',
            exercise_id: 'repdb:bodyweight-squat',
            reps: 10,
            occurred_at: '2027-02-02T23:30:00+09:00',
            device: 'iphone',
          },
        ],
      }),
    });
    // Day 3 in Tokyo.
    await pushDay('2027-02-03', 'Asia/Tokyo', '2027-02-03T18:00:00+09:00');
    // Day 4 (today) in progress: stretch + move done, meditate missing.
    await pushDay('2027-02-04', 'Asia/Tokyo', '2027-02-04T10:00:00+09:00', { skipMeditate: true });

    const summaryRes = await fetch(`${baseUrl}/v1/stats/summary?today=2027-02-04`, {
      headers: { Authorization: `Bearer ${token}` },
    });
    expect(summaryRes.status).toBe(200);
    const summary = (await summaryRes.json()) as {
      today: { complete: boolean; stretch: { done: boolean }; meditate: { done: boolean }; move: { done: boolean } };
      streaks: {
        overall: { current: number; best: number };
        stretch: { current: number; best: number };
        meditate: { current: number; best: number };
        move: { current: number; best: number };
      };
    };

    expect(summary.today.complete).toBe(false);
    expect(summary.today.stretch.done).toBe(true);
    expect(summary.today.meditate.done).toBe(false);
    expect(summary.today.move.done).toBe(true);
    expect(summary.streaks.overall).toEqual({ current: 3, best: 3 });
    expect(summary.streaks.stretch).toEqual({ current: 4, best: 4 });
    expect(summary.streaks.meditate).toEqual({ current: 3, best: 3 });
    expect(summary.streaks.move).toEqual({ current: 4, best: 4 });

    // Check /v1/stats/days shows 150 legs reps on Feb 1 and 110 on Feb 2 (no carryover).
    const daysRes = await fetch(`${baseUrl}/v1/stats/days?from=2027-02-01&to=2027-02-04`, {
      headers: { Authorization: `Bearer ${token}` },
    });
    expect(daysRes.status).toBe(200);
    const daysBody = (await daysRes.json()) as {
      days: Array<{ local_date: string; move: { legs: number }; complete: boolean }>;
    };
    expect(daysBody.days).toHaveLength(4);
    expect(daysBody.days[0].move.legs).toBe(150);
    expect(daysBody.days[1].move.legs).toBe(110);
    expect(daysBody.days[2].complete).toBe(true);
    expect(daysBody.days[3].complete).toBe(false);

    // Pure evaluateDay: two 300s stretch sessions do NOT satisfy a 540s single-session target.
    const splitStretch = evaluateDay({
      localDate: '2027-02-10',
      targets: { stretch_seconds: 540, meditate_seconds: 300, move_reps: 100 },
      repEntries: [],
      stretchSessions: [
        { local_date: '2027-02-10', active_seconds: 300 },
        { local_date: '2027-02-10', active_seconds: 300 },
      ],
      meditationSessions: [],
    });
    expect(splitStretch.stretch.done).toBe(false);
    expect(splitStretch.stretch.total_seconds).toBe(600);
    expect(splitStretch.stretch.best_seconds).toBe(300);
  });

  it('exports user-scoped JSON and CSV data', async () => {
    const jsonRes = await fetch(`${baseUrl}/v1/export?format=json`, {
      headers: { Authorization: `Bearer ${token}` },
    });
    expect(jsonRes.status).toBe(200);
    const jsonBody = (await jsonRes.json()) as {
      user: { email: string };
      rep_entries: unknown[];
      stretch_sessions: unknown[];
      meditation_sessions: unknown[];
    };
    expect(jsonBody.user.email).toBe('stats@example.com');
    expect(jsonBody.rep_entries.length).toBeGreaterThan(0);

    const csvRes = await fetch(`${baseUrl}/v1/export?format=csv&table=rep_entries`, {
      headers: { Authorization: `Bearer ${token}` },
    });
    expect(csvRes.status).toBe(200);
    expect(csvRes.headers.get('content-type')).toContain('text/csv');
    const csvText = await csvRes.text();
    expect(csvText.startsWith('id,local_date,timezone,block,exercise_id,reps,occurred_at,device,deleted_at,seq')).toBe(true);
    expect(csvText).toContain('2027-02-01');

    // Other user export has none of Stats User's entries.
    const otherJson = await fetch(`${baseUrl}/v1/export?format=json`, {
      headers: { Authorization: `Bearer ${otherToken}` },
    });
    const otherBody = (await otherJson.json()) as { rep_entries: unknown[] };
    expect(otherBody.rep_entries).toHaveLength(0);
  });
});
