import crypto from 'node:crypto';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import type { PoolsByBlock } from '../src/domain/rotation.js';
import { seedCatalogueFromContent } from './helpers/catalogue.js';
import { createTestSchema, seedUser, startTestServer, type TestSchemaContext } from './helpers/db.js';

interface DailyPlan {
  local_date: string;
  stretch_set: 'A' | 'B';
  legs_exercise_id: string;
  core_exercise_id: string;
  upper_exercise_id: string;
  stretch_target_seconds: number;
  meditate_target_seconds: number;
  move_target_reps: number;
  swapped: { legs: boolean; core: boolean; upper: boolean };
  updated_at: string;
}

describe('Plans, alternatives, swap, and goal target propagation', () => {
  let db: TestSchemaContext;
  let baseUrl: string;
  let closeServer: () => Promise<void>;
  let token: string;
  let pools: PoolsByBlock;

  beforeAll(async () => {
    db = await createTestSchema();
    pools = await seedCatalogueFromContent(db.pool);
    const srv = await startTestServer(db.pool);
    baseUrl = srv.baseUrl;
    closeServer = srv.close;

    await seedUser(db.pool, {
      name: 'Planner',
      email: 'planner@example.com',
      password: 'planner-password-123',
      timezone: 'Europe/Madrid',
    });

    const loginRes = await fetch(`${baseUrl}/v1/auth/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email: 'planner@example.com',
        password: 'planner-password-123',
        device_name: 'iPhone',
      }),
    });
    const body = (await loginRes.json()) as { access_token: string };
    token = body.access_token;
  });

  afterAll(async () => {
    await closeServer();
    await db.cleanup();
  });

  it('generates 14-day horizon + lazy past dates and enforces max 31-day range', async () => {
    const tooLong = await fetch(
      `${baseUrl}/v1/plans?from=2027-01-01&to=2027-02-05&today=2027-01-01`,
      { headers: { Authorization: `Bearer ${token}` } }
    );
    expect(tooLong.status).toBe(400);

    const res = await fetch(
      `${baseUrl}/v1/plans?from=2026-12-30&to=2027-01-14&today=2027-01-01`,
      { headers: { Authorization: `Bearer ${token}` } }
    );
    expect(res.status).toBe(200);
    const body = (await res.json()) as { plans: DailyPlan[] };
    expect(body.plans).toHaveLength(16);
    expect(body.plans[0].local_date).toBe('2026-12-30');
    expect(body.plans[2].local_date).toBe('2027-01-01');
    expect(body.plans[2].stretch_set).toBe('A');
    expect(body.plans[3].stretch_set).toBe('B');
    expect(body.plans[2].stretch_target_seconds).toBe(540);
    expect(body.plans[2].meditate_target_seconds).toBe(300);
    expect(body.plans[2].move_target_reps).toBe(100);
  });

  it('returns up to 3 standing-only alternatives and swaps today while regenerating unstarted future days', async () => {
    const altRes = await fetch(
      `${baseUrl}/v1/plans/2027-01-01/alternatives?block=upper&standing_only=true&today=2027-01-01`,
      { headers: { Authorization: `Bearer ${token}` } }
    );
    expect(altRes.status).toBe(200);
    const altBody = (await altRes.json()) as { alternatives: string[] };
    expect(altBody.alternatives.length).toBeGreaterThan(0);
    expect(altBody.alternatives.length).toBeLessThanOrEqual(3);
    for (const id of altBody.alternatives) {
      const item = pools.upper.find((u) => u.exercise_id === id);
      expect(item?.standing).toBe(true);
    }

    // Swapping a past date must fail.
    const pastSwap = await fetch(`${baseUrl}/v1/plans/2026-12-30/swap?today=2027-01-01`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${token}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ block: 'upper', exercise_id: 'repdb:push-up' }),
    });
    expect(pastSwap.status).toBe(400);

    // Mark 2027-01-03 as started so swap regeneration preserves it, while 2027-01-02 is unstarted.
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
            local_date: '2027-01-03',
            timezone: 'Europe/Madrid',
            block: 'legs',
            exercise_id: 'repdb:bodyweight-squat',
            reps: 10,
            occurred_at: '2027-01-03T10:00:00+01:00',
            device: 'iphone',
          },
        ],
      }),
    });

    const beforeRes = await fetch(
      `${baseUrl}/v1/plans?from=2027-01-03&to=2027-01-03&today=2027-01-01`,
      { headers: { Authorization: `Bearer ${token}` } }
    );
    const beforeJan3 = ((await beforeRes.json()) as { plans: DailyPlan[] }).plans[0];

    // Swap 2027-01-01 upper to high-load repdb:push-up.
    const swapRes = await fetch(`${baseUrl}/v1/plans/2027-01-01/swap?today=2027-01-01`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${token}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ block: 'upper', exercise_id: 'repdb:push-up' }),
    });
    expect(swapRes.status).toBe(200);
    const swapBody = (await swapRes.json()) as {
      plan: DailyPlan;
      alternatives: string[];
      updated_plans: DailyPlan[];
    };

    expect(swapBody.plan.upper_exercise_id).toBe('repdb:push-up');
    expect(swapBody.plan.swapped.upper).toBe(true);
    expect(swapBody.alternatives).not.toContain('repdb:push-up');

    const jan2 = swapBody.updated_plans.find((p) => p.local_date === '2027-01-02');
    expect(jan2).toBeDefined();
    const jan2Upper = pools.upper.find((u) => u.exercise_id === jan2!.upper_exercise_id);
    expect(jan2Upper?.load).not.toBe('H');

    // Started day 2027-01-03 must NOT be in updated_plans and must retain its exercise.
    expect(swapBody.updated_plans.some((p) => p.local_date === '2027-01-03')).toBe(false);
    const afterRes = await fetch(
      `${baseUrl}/v1/plans?from=2027-01-03&to=2027-01-03&today=2027-01-01`,
      { headers: { Authorization: `Bearer ${token}` } }
    );
    const afterJan3 = ((await afterRes.json()) as { plans: DailyPlan[] }).plans[0];
    expect(afterJan3.legs_exercise_id).toBe(beforeJan3.legs_exercise_id);
    expect(afterJan3.core_exercise_id).toBe(beforeJan3.core_exercise_id);
    expect(afterJan3.upper_exercise_id).toBe(beforeJan3.upper_exercise_id);
  });

  it('PUT /v1/me/goals updates future unstarted plans without rewriting past or started plans', async () => {
    const putRes = await fetch(`${baseUrl}/v1/me/goals`, {
      method: 'PUT',
      headers: {
        Authorization: `Bearer ${token}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        goals: [
          { must: 'stretch', valid_from: '2000-01-01', target: 570 },
          { must: 'meditate', valid_from: '2000-01-01', target: 12 },
          { must: 'move', valid_from: '2000-01-01', target: 125 },
        ],
      }),
    });
    expect(putRes.status).toBe(200);

    const checkRes = await fetch(
      `${baseUrl}/v1/plans?from=2026-12-30&to=2027-01-04&today=2027-01-01`,
      { headers: { Authorization: `Bearer ${token}` } }
    );
    const { plans } = (await checkRes.json()) as { plans: DailyPlan[] };
    const byDate = new Map(plans.map((p) => [p.local_date, p]));

    // Started day (2027-01-03) keeps old targets.
    expect(byDate.get('2027-01-03')?.move_target_reps).toBe(100);
    expect(byDate.get('2027-01-03')?.meditate_target_seconds).toBe(300);

    // Future unstarted day (2027-01-04) gets updated targets.
    expect(byDate.get('2027-01-04')?.move_target_reps).toBe(125);
    expect(byDate.get('2027-01-04')?.meditate_target_seconds).toBe(720);
    expect(byDate.get('2027-01-04')?.stretch_target_seconds).toBe(570);
  });
});
