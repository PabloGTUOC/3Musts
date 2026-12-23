import crypto from 'node:crypto';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { seedCatalogueFromContent } from './helpers/catalogue.js';
import { createTestSchema, seedUser, startTestServer, type TestSchemaContext } from './helpers/db.js';

interface SyncResponse {
  cursor: number;
  changes: Array<{
    seq: number;
    type: string;
    id: string;
    local_date?: string;
    block?: string;
    exercise_id?: string;
    reps?: number;
    deleted_at?: string | null;
  }>;
  has_more: boolean;
  rejected: Array<{ id: string; reason: string }>;
  plans_updated_at: string | null;
  settings_updated_at: string | null;
}

describe('Sync engine semantics, cut-off, concurrency, and isolation', () => {
  let db: TestSchemaContext;
  let baseUrl: string;
  let closeServer: () => Promise<void>;
  let tokenA: string;
  let tokenB: string;

  async function login(email: string, password: string, deviceName: string): Promise<string> {
    const res = await fetch(`${baseUrl}/v1/auth/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ email, password, device_name: deviceName }),
    });
    const body = (await res.json()) as { access_token: string };
    return body.access_token;
  }

  beforeAll(async () => {
    db = await createTestSchema();
    await seedCatalogueFromContent(db.pool);
    const srv = await startTestServer(db.pool);
    baseUrl = srv.baseUrl;
    closeServer = srv.close;

    await seedUser(db.pool, {
      name: 'User A',
      email: 'usera@example.com',
      password: 'password-user-a-1234',
      timezone: 'Europe/Madrid',
    });
    await seedUser(db.pool, {
      name: 'User B',
      email: 'userb@example.com',
      password: 'password-user-b-1234',
      timezone: 'Europe/Madrid',
    });

    tokenA = await login('usera@example.com', 'password-user-a-1234', 'iPhone');
    tokenB = await login('userb@example.com', 'password-user-b-1234', 'iPhone');
  });

  afterAll(async () => {
    await closeServer();
    await db.cleanup();
  });

  it('handles duplicate events, delete-before-create tombstones, and out-of-order arrival', async () => {
    const dupId = crypto.randomUUID();
    const tombstoneId = crypto.randomUUID();
    const laterId = crypto.randomUUID();

    // Send duplicate in same batch + delete before create for tombstoneId.
    const firstSync = await fetch(`${baseUrl}/v1/sync`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${tokenA}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        cursor: 0,
        changes: [
          {
            type: 'rep_entry',
            id: dupId,
            local_date: '2027-01-10',
            timezone: 'Europe/Madrid',
            block: 'legs',
            exercise_id: 'repdb:bodyweight-squat',
            reps: 25,
            occurred_at: '2027-01-10T10:00:00+01:00',
            device: 'iphone',
          },
          {
            type: 'rep_entry',
            id: dupId,
            local_date: '2027-01-10',
            timezone: 'Europe/Madrid',
            block: 'legs',
            exercise_id: 'repdb:bodyweight-squat',
            reps: 25,
            occurred_at: '2027-01-10T10:00:00+01:00',
            device: 'iphone',
          },
          {
            type: 'delete',
            target_type: 'rep_entry',
            id: tombstoneId,
            occurred_at: '2027-01-10T11:00:00+01:00',
          },
        ],
      }),
    });
    expect(firstSync.status).toBe(200);
    const firstBody = (await firstSync.json()) as SyncResponse;
    expect(firstBody.rejected).toEqual([]);
    expect(firstBody.changes).toHaveLength(1);
    expect(firstBody.settings_updated_at).toBeTypeOf('string');

    // Now resend dupId, send the late-arriving create for tombstoneId, and an earlier timestamped event from watch.
    const secondSync = await fetch(`${baseUrl}/v1/sync`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${tokenA}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        cursor: firstBody.cursor,
        changes: [
          {
            type: 'rep_entry',
            id: dupId,
            local_date: '2027-01-10',
            timezone: 'Europe/Madrid',
            block: 'legs',
            exercise_id: 'repdb:bodyweight-squat',
            reps: 25,
            occurred_at: '2027-01-10T10:00:00+01:00',
            device: 'iphone',
          },
          {
            type: 'rep_entry',
            id: tombstoneId,
            local_date: '2027-01-10',
            timezone: 'Europe/Madrid',
            block: 'legs',
            exercise_id: 'repdb:bodyweight-squat',
            reps: 50,
            occurred_at: '2027-01-10T10:30:00+01:00',
            device: 'watch',
          },
          {
            type: 'rep_entry',
            id: laterId,
            local_date: '2027-01-10',
            timezone: 'Europe/Madrid',
            block: 'legs',
            exercise_id: 'repdb:glute-bridge',
            reps: 20,
            occurred_at: '2027-01-10T09:15:00+01:00',
            device: 'watch',
          },
        ],
      }),
    });
    expect(secondSync.status).toBe(200);
    const secondBody = (await secondSync.json()) as SyncResponse;
    expect(secondBody.rejected).toEqual([]);
    const tombstonedRow = secondBody.changes.find((c) => c.id === tombstoneId);
    expect(tombstonedRow?.deleted_at).not.toBeNull();

    // Totals should include dupId (25) + laterId (20) = 45, excluding tombstoned (50).
    const daysRes = await fetch(`${baseUrl}/v1/stats/days?from=2027-01-10&to=2027-01-10`, {
      headers: { Authorization: `Bearer ${tokenA}` },
    });
    const daysBody = (await daysRes.json()) as {
      days: Array<{ move: { legs: number } }>;
    };
    expect(daysBody.days[0].move.legs).toBe(45);
  });

  it('serializes concurrent /v1/sync calls with distinct contiguous seqs and returns both on cursor=0 pull', async () => {
    const id1 = crypto.randomUUID();
    const id2 = crypto.randomUUID();

    const syncCall = (id: string, device: string, reps: number) =>
      fetch(`${baseUrl}/v1/sync`, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${tokenB}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          cursor: 0,
          changes: [
            {
              type: 'rep_entry',
              id,
              local_date: '2027-01-11',
              timezone: 'Europe/Madrid',
              block: 'core',
              exercise_id: 'repdb:dead-bug',
              reps,
              occurred_at: '2027-01-11T12:00:00+01:00',
              device,
            },
          ],
        }),
      });

    const [res1, res2] = await Promise.all([
      syncCall(id1, 'iphone', 30),
      syncCall(id2, 'watch', 40),
    ]);
    expect(res1.status).toBe(200);
    expect(res2.status).toBe(200);

    const pullRes = await fetch(`${baseUrl}/v1/sync`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${tokenB}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ cursor: 0, changes: [] }),
    });
    const pullBody = (await pullRes.json()) as SyncResponse;
    expect(pullBody.changes).toHaveLength(2);
    expect(pullBody.changes.map((c) => c.seq)).toEqual([1, 2]);
    expect(new Set(pullBody.changes.map((c) => c.id))).toEqual(new Set([id1, id2]));
  });

  it('enforces same-day midnight cut-off for creates, late-synced on-time logs, and corrections', async () => {
    const onTimeLateSyncId = crypto.randomUUID();
    const afterMidnightCreateId = crypto.randomUUID();
    const toDeleteOnTimeId = crypto.randomUUID();
    const toDeleteAfterMidnightId = crypto.randomUUID();

    // 2026-12-20 in Europe/Madrid (UTC+1): 23:59:59+01:00 is valid, 2026-12-21T00:00:00+01:00 is locked.
    const res1 = await fetch(`${baseUrl}/v1/sync`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${tokenB}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        cursor: 0,
        changes: [
          {
            type: 'rep_entry',
            id: onTimeLateSyncId,
            local_date: '2026-12-20',
            timezone: 'Europe/Madrid',
            block: 'upper',
            exercise_id: 'repdb:wall-push-ups',
            reps: 25,
            occurred_at: '2026-12-20T23:59:59+01:00',
            device: 'iphone',
          },
          {
            type: 'rep_entry',
            id: afterMidnightCreateId,
            local_date: '2026-12-20',
            timezone: 'Europe/Madrid',
            block: 'upper',
            exercise_id: 'repdb:wall-push-ups',
            reps: 25,
            occurred_at: '2026-12-21T00:00:00+01:00',
            device: 'iphone',
          },
          {
            type: 'rep_entry',
            id: toDeleteOnTimeId,
            local_date: '2027-01-12',
            timezone: 'Europe/Madrid',
            block: 'upper',
            exercise_id: 'repdb:wall-push-ups',
            reps: 10,
            occurred_at: '2027-01-12T10:00:00+01:00',
            device: 'iphone',
          },
          {
            type: 'rep_entry',
            id: toDeleteAfterMidnightId,
            local_date: '2027-01-12',
            timezone: 'Europe/Madrid',
            block: 'upper',
            exercise_id: 'repdb:wall-push-ups',
            reps: 15,
            occurred_at: '2027-01-12T11:00:00+01:00',
            device: 'iphone',
          },
        ],
      }),
    });

    const body1 = (await res1.json()) as SyncResponse;
    expect(body1.rejected).toEqual([{ id: afterMidnightCreateId, reason: 'day_locked' }]);

    // Now test corrections: one on 2027-01-12T23:50+01:00 (accepted) and one on 2027-01-13T00:05+01:00 (day_locked).
    const res2 = await fetch(`${baseUrl}/v1/sync`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${tokenB}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        cursor: body1.cursor,
        changes: [
          {
            type: 'delete',
            target_type: 'rep_entry',
            id: toDeleteOnTimeId,
            occurred_at: '2027-01-12T23:50:00+01:00',
          },
          {
            type: 'delete',
            target_type: 'rep_entry',
            id: toDeleteAfterMidnightId,
            occurred_at: '2027-01-13T00:05:00+01:00',
          },
        ],
      }),
    });

    const body2 = (await res2.json()) as SyncResponse;
    expect(body2.rejected).toEqual([{ id: toDeleteAfterMidnightId, reason: 'day_locked' }]);
  });

  it('keeps reps counting toward a block after a swap and isolates users from each other', async () => {
    const preSwapId = crypto.randomUUID();
    const postSwapId = crypto.randomUUID();

    // Ensure plan exists for 2027-01-15 and log 40 reps on legs before swap.
    await fetch(`${baseUrl}/v1/plans?from=2027-01-15&to=2027-01-15&today=2027-01-15`, {
      headers: { Authorization: `Bearer ${tokenA}` },
    });

    await fetch(`${baseUrl}/v1/sync`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${tokenA}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        cursor: 0,
        changes: [
          {
            type: 'rep_entry',
            id: preSwapId,
            local_date: '2027-01-15',
            timezone: 'Europe/Madrid',
            block: 'legs',
            exercise_id: 'repdb:bodyweight-squat',
            reps: 40,
            occurred_at: '2027-01-15T10:00:00+01:00',
            device: 'iphone',
          },
        ],
      }),
    });

    // Swap legs to glute-bridge and log 60 reps.
    await fetch(`${baseUrl}/v1/plans/2027-01-15/swap?today=2027-01-15`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${tokenA}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ block: 'legs', exercise_id: 'repdb:glute-bridge' }),
    });

    await fetch(`${baseUrl}/v1/sync`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${tokenA}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        cursor: 0,
        changes: [
          {
            type: 'rep_entry',
            id: postSwapId,
            local_date: '2027-01-15',
            timezone: 'Europe/Madrid',
            block: 'legs',
            exercise_id: 'repdb:glute-bridge',
            reps: 60,
            occurred_at: '2027-01-15T15:00:00+01:00',
            device: 'iphone',
          },
        ],
      }),
    });

    const statsA = await fetch(`${baseUrl}/v1/stats/days?from=2027-01-15&to=2027-01-15`, {
      headers: { Authorization: `Bearer ${tokenA}` },
    });
    const statsABody = (await statsA.json()) as {
      days: Array<{ move: { legs: number } }>;
    };
    expect(statsABody.days[0].move.legs).toBe(100);

    // User B cannot see A's events, cannot delete A's id, and cannot reuse A's id.
    const attackB = await fetch(`${baseUrl}/v1/sync`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${tokenB}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        cursor: 0,
        changes: [
          {
            type: 'delete',
            target_type: 'rep_entry',
            id: preSwapId,
            occurred_at: '2027-01-15T16:00:00+01:00',
          },
          {
            type: 'rep_entry',
            id: postSwapId,
            local_date: '2027-01-15',
            timezone: 'Europe/Madrid',
            block: 'legs',
            exercise_id: 'repdb:glute-bridge',
            reps: 10,
            occurred_at: '2027-01-15T16:00:00+01:00',
            device: 'iphone',
          },
        ],
      }),
    });
    const attackBody = (await attackB.json()) as SyncResponse;
    expect(attackBody.rejected).toEqual([
      { id: preSwapId, reason: 'invalid' },
      { id: postSwapId, reason: 'invalid' },
    ]);
    expect(attackBody.changes.some((c) => c.id === preSwapId || c.id === postSwapId)).toBe(false);

    // User A's total is still 100.
    const recheckA = await fetch(`${baseUrl}/v1/stats/days?from=2027-01-15&to=2027-01-15`, {
      headers: { Authorization: `Bearer ${tokenA}` },
    });
    const recheckABody = (await recheckA.json()) as {
      days: Array<{ move: { legs: number } }>;
    };
    expect(recheckABody.days[0].move.legs).toBe(100);
  });

  it('rejects invalid sync items without failing valid ones in the same batch', async () => {
    const badRepsId = crypto.randomUUID();
    const badExerciseId = crypto.randomUUID();
    const badTzId = crypto.randomUUID();
    const validId = crypto.randomUUID();

    const res = await fetch(`${baseUrl}/v1/sync`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${tokenA}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        cursor: 0,
        changes: [
          {
            type: 'rep_entry',
            id: badRepsId,
            local_date: '2027-01-16',
            timezone: 'Europe/Madrid',
            block: 'legs',
            exercise_id: 'repdb:bodyweight-squat',
            reps: 1001,
            occurred_at: '2027-01-16T10:00:00+01:00',
            device: 'iphone',
          },
          {
            type: 'rep_entry',
            id: badExerciseId,
            local_date: '2027-01-16',
            timezone: 'Europe/Madrid',
            block: 'legs',
            exercise_id: 'repdb:non-existent',
            reps: 10,
            occurred_at: '2027-01-16T10:00:00+01:00',
            device: 'iphone',
          },
          {
            type: 'rep_entry',
            id: badTzId,
            local_date: '2027-01-16',
            timezone: 'Mars/Olympus',
            block: 'legs',
            exercise_id: 'repdb:bodyweight-squat',
            reps: 10,
            occurred_at: '2027-01-16T10:00:00+01:00',
            device: 'iphone',
          },
          {
            type: 'meditation_session',
            id: validId,
            local_date: '2027-01-16',
            timezone: 'Europe/Madrid',
            practice: 'loving_kindness',
            seconds: 300,
            started_at: '2027-01-16T08:00:00+01:00',
            ended_at: '2027-01-16T08:05:00+01:00',
            occurred_at: '2027-01-16T08:05:00+01:00',
            device: 'iphone',
          },
        ],
      }),
    });

    expect(res.status).toBe(200);
    const body = (await res.json()) as SyncResponse;
    expect(body.rejected).toEqual([
      { id: badRepsId, reason: 'invalid' },
      { id: badExerciseId, reason: 'invalid' },
      { id: badTzId, reason: 'invalid' },
    ]);
    expect(body.changes.some((c) => c.id === validId)).toBe(true);
  });
});
