import type pg from 'pg';
import type { Queryable } from '../db.js';
import { addDays, stretchSetForDate } from '../domain/dates.js';
import { targetsFor } from '../domain/goals.js';
import {
  generatePlanForDate,
  rankAlternativesForDay,
  type Block,
  type CoreEmphasis,
  type LoadRating,
  type PlanChoice,
  type PoolCandidate,
  type PoolsByBlock,
} from '../domain/rotation.js';
import { HttpError } from '../errors.js';

export interface SwappedFlags {
  legs: boolean;
  core: boolean;
  upper: boolean;
}

export interface DailyPlanRecord {
  local_date: string;
  stretch_set: 'A' | 'B';
  legs_exercise_id: string;
  core_exercise_id: string;
  upper_exercise_id: string;
  stretch_target_seconds: number;
  meditate_target_seconds: number;
  move_target_reps: number;
  swapped: SwappedFlags;
  updated_at: string;
}

interface DailyPlanRow {
  local_date: string;
  stretch_set: 'A' | 'B';
  legs_exercise_id: string;
  core_exercise_id: string;
  upper_exercise_id: string;
  stretch_target_seconds: number;
  meditate_target_seconds: number;
  move_target_reps: number;
  swapped: SwappedFlags;
  updated_at: Date;
}

interface PoolItemDbRow {
  exercise_id: string;
  block: Block;
  load: LoadRating;
  standing: boolean;
  emphasis: CoreEmphasis | null;
  equipment: string[];
}

function serializePlan(row: DailyPlanRow): DailyPlanRecord {
  return {
    local_date: row.local_date,
    stretch_set: row.stretch_set,
    legs_exercise_id: row.legs_exercise_id,
    core_exercise_id: row.core_exercise_id,
    upper_exercise_id: row.upper_exercise_id,
    stretch_target_seconds: row.stretch_target_seconds,
    meditate_target_seconds: row.meditate_target_seconds,
    move_target_reps: row.move_target_reps,
    swapped: row.swapped ?? { legs: false, core: false, upper: false },
    updated_at: new Date(row.updated_at).toISOString(),
  };
}

export async function loadPools(db: Queryable): Promise<PoolsByBlock> {
  const res = await db.query<PoolItemDbRow>(
    `SELECT exercise_id, block, load, standing, emphasis, equipment
     FROM pool_items
     ORDER BY block ASC, exercise_id ASC`
  );

  const pools: PoolsByBlock = { legs: [], core: [], upper: [] };
  for (const row of res.rows) {
    pools[row.block].push({
      exercise_id: row.exercise_id,
      block: row.block,
      load: row.load,
      standing: row.standing,
      emphasis: row.emphasis,
      equipment: Array.isArray(row.equipment) ? row.equipment : [],
    });
  }
  return pools;
}

export async function loadUserEquipment(db: Queryable, userId: string): Promise<string[]> {
  const res = await db.query<{ equipment: string[] }>(
    'SELECT equipment FROM user_settings WHERE user_id = $1',
    [userId]
  );
  const raw = res.rows[0]?.equipment;
  return Array.isArray(raw) ? raw : [];
}

async function loadAllPlans(db: Queryable, userId: string): Promise<DailyPlanRecord[]> {
  const res = await db.query<DailyPlanRow>(
    `SELECT to_char(local_date, 'YYYY-MM-DD') AS local_date,
            stretch_set, legs_exercise_id, core_exercise_id, upper_exercise_id,
            stretch_target_seconds, meditate_target_seconds, move_target_reps,
            swapped, updated_at
     FROM daily_plans
     WHERE user_id = $1
     ORDER BY local_date ASC`,
    [userId]
  );
  return res.rows.map(serializePlan);
}

async function loadStartedDates(
  db: Queryable,
  userId: string,
  fromDate: string
): Promise<Set<string>> {
  const res = await db.query<{ local_date: string }>(
    `SELECT DISTINCT to_char(local_date, 'YYYY-MM-DD') AS local_date
     FROM (
       SELECT local_date FROM rep_entries WHERE user_id = $1 AND deleted_at IS NULL AND local_date >= $2::date
       UNION ALL
       SELECT local_date FROM stretch_sessions WHERE user_id = $1 AND deleted_at IS NULL AND local_date >= $2::date
       UNION ALL
       SELECT local_date FROM meditation_sessions WHERE user_id = $1 AND deleted_at IS NULL AND local_date >= $2::date
     ) started`,
    [userId, fromDate]
  );
  return new Set(res.rows.map((r) => r.local_date));
}

async function insertGeneratedPlan(
  client: pg.PoolClient,
  params: {
    userId: string;
    localDate: string;
    pools: PoolsByBlock;
    userEquipment: readonly string[];
    history: readonly PlanChoice[];
  }
): Promise<DailyPlanRecord> {
  const generated = generatePlanForDate(params);
  const targets = await targetsFor(params.userId, params.localDate, client);
  const stretchSet = stretchSetForDate(params.localDate);
  const meditateSeconds = targets.meditate * 60;
  const swapped: SwappedFlags = { legs: false, core: false, upper: false };

  const res = await client.query<DailyPlanRow>(
    `INSERT INTO daily_plans (
       user_id, local_date, stretch_set,
       legs_exercise_id, core_exercise_id, upper_exercise_id,
       stretch_target_seconds, meditate_target_seconds, move_target_reps,
       swapped, targets
     )
     VALUES ($1, $2::date, $3, $4, $5, $6, $7, $8, $9, $10::jsonb, $11::jsonb)
     RETURNING to_char(local_date, 'YYYY-MM-DD') AS local_date,
               stretch_set, legs_exercise_id, core_exercise_id, upper_exercise_id,
               stretch_target_seconds, meditate_target_seconds, move_target_reps,
               swapped, updated_at`,
    [
      params.userId,
      params.localDate,
      stretchSet,
      generated.choice.legs_exercise_id,
      generated.choice.core_exercise_id,
      generated.choice.upper_exercise_id,
      targets.stretch,
      meditateSeconds,
      targets.move,
      JSON.stringify(swapped),
      JSON.stringify(targets),
    ]
  );

  return serializePlan(res.rows[0]);
}

/**
 * Ensures plans exist for the 14-day horizon [userToday, userToday+13] as well as any
 * requested missing dates (e.g. past dates generated lazily in chronological order).
 */
export async function ensurePlansForDates(
  client: pg.PoolClient,
  params: {
    userId: string;
    userToday: string;
    extraDates?: readonly string[];
  }
): Promise<{ plansByDate: Map<string, DailyPlanRecord>; pools: PoolsByBlock; equipment: string[] }> {
  await client.query('SELECT last_seq FROM users WHERE id = $1 FOR UPDATE', [params.userId]);

  const pools = await loadPools(client);
  const equipment = await loadUserEquipment(client, params.userId);
  const existing = await loadAllPlans(client, params.userId);

  const plansByDate = new Map<string, DailyPlanRecord>();
  for (const plan of existing) {
    plansByDate.set(plan.local_date, plan);
  }

  const datesNeeded = new Set<string>();
  for (let i = 0; i < 14; i += 1) {
    datesNeeded.add(addDays(params.userToday, i));
  }
  for (const extra of params.extraDates ?? []) {
    datesNeeded.add(extra);
  }

  const missingDates = Array.from(datesNeeded)
    .filter((d) => !plansByDate.has(d))
    .sort((a, b) => (a < b ? -1 : a > b ? 1 : 0));

  for (const localDate of missingDates) {
    const history = Array.from(plansByDate.values())
      .filter((p) => p.local_date < localDate)
      .sort((a, b) => (a.local_date < b.local_date ? -1 : 1));

    const created = await insertGeneratedPlan(client, {
      userId: params.userId,
      localDate,
      pools,
      userEquipment: equipment,
      history,
    });
    plansByDate.set(created.local_date, created);
  }

  return { plansByDate, pools, equipment };
}

export async function getPlanAlternatives(
  client: pg.PoolClient,
  params: {
    userId: string;
    date: string;
    userToday: string;
    block: Block;
    standingOnly: boolean;
  }
): Promise<string[]> {
  const { plansByDate, pools, equipment } = await ensurePlansForDates(client, {
    userId: params.userId,
    userToday: params.userToday,
    extraDates: [params.date],
  });

  const currentPlan = plansByDate.get(params.date)!;
  const history = Array.from(plansByDate.values())
    .filter((p) => p.local_date < params.date)
    .sort((a, b) => (a.local_date < b.local_date ? -1 : 1));

  return rankAlternativesForDay({
    userId: params.userId,
    localDate: params.date,
    block: params.block,
    currentPlan,
    standingOnly: params.standingOnly,
    pools,
    userEquipment: equipment,
    history,
  });
}

export async function swapPlanExercise(
  client: pg.PoolClient,
  params: {
    userId: string;
    date: string;
    userToday: string;
    block: Block;
    exerciseId?: string;
    standingOnly: boolean;
  }
): Promise<{
  plan: DailyPlanRecord;
  alternatives: string[];
  updated_plans: DailyPlanRecord[];
}> {
  if (params.date < params.userToday) {
    throw new HttpError(400, 'day_locked', 'Cannot swap exercises on a past date');
  }

  const { plansByDate, pools, equipment } = await ensurePlansForDates(client, {
    userId: params.userId,
    userToday: params.userToday,
    extraDates: [params.date],
  });

  const currentPlan = plansByDate.get(params.date)!;
  const historyBeforeDate = Array.from(plansByDate.values())
    .filter((p) => p.local_date < params.date)
    .sort((a, b) => (a.local_date < b.local_date ? -1 : 1));

  let chosenId = params.exerciseId;
  if (chosenId !== undefined) {
    const validInBlock = pools[params.block].some((item: PoolCandidate) => item.exercise_id === chosenId);
    if (!validInBlock) {
      throw new HttpError(
        400,
        'validation_error',
        `Exercise ${chosenId} is not in the ${params.block} pool`
      );
    }
  } else {
    const ranked = rankAlternativesForDay({
      userId: params.userId,
      localDate: params.date,
      block: params.block,
      currentPlan,
      standingOnly: params.standingOnly,
      pools,
      userEquipment: equipment,
      history: historyBeforeDate,
    });
    if (ranked.length === 0) {
      throw new HttpError(400, 'validation_error', 'No alternative exercises available');
    }
    chosenId = ranked[0];
  }

  const column =
    params.block === 'legs'
      ? 'legs_exercise_id'
      : params.block === 'core'
        ? 'core_exercise_id'
        : 'upper_exercise_id';

  const swappedRes = await client.query<DailyPlanRow>(
    `UPDATE daily_plans
     SET ${column} = $3,
         swapped = jsonb_set(swapped, $4::text[], 'true'::jsonb),
         updated_at = now()
     WHERE user_id = $1 AND local_date = $2::date
     RETURNING to_char(local_date, 'YYYY-MM-DD') AS local_date,
               stretch_set, legs_exercise_id, core_exercise_id, upper_exercise_id,
               stretch_target_seconds, meditate_target_seconds, move_target_reps,
               swapped, updated_at`,
    [params.userId, params.date, chosenId, `{${params.block}}`]
  );
  const updatedPlan = serializePlan(swappedRes.rows[0]);
  plansByDate.set(updatedPlan.local_date, updatedPlan);

  // Regenerate every following unstarted day in the 14-day horizon in chronological order.
  const horizonEnd = addDays(params.userToday, 13);
  const startedDates = await loadStartedDates(client, params.userId, addDays(params.date, 1));

  const followingDates = Array.from(plansByDate.keys())
    .filter((d) => d > params.date && d <= horizonEnd)
    .sort((a, b) => (a < b ? -1 : a > b ? 1 : 0));

  const updatedPlans: DailyPlanRecord[] = [];
  for (const d of followingDates) {
    if (startedDates.has(d)) {
      continue;
    }
    const historyUpToD = Array.from(plansByDate.values())
      .filter((p) => p.local_date < d)
      .sort((a, b) => (a.local_date < b.local_date ? -1 : 1));

    const regenerated = generatePlanForDate({
      userId: params.userId,
      localDate: d,
      pools,
      userEquipment: equipment,
      history: historyUpToD,
    });

    const resetSwapped: SwappedFlags = { legs: false, core: false, upper: false };
    const regenRes = await client.query<DailyPlanRow>(
      `UPDATE daily_plans
       SET legs_exercise_id = $3,
           core_exercise_id = $4,
           upper_exercise_id = $5,
           swapped = $6::jsonb,
           updated_at = now()
       WHERE user_id = $1 AND local_date = $2::date
       RETURNING to_char(local_date, 'YYYY-MM-DD') AS local_date,
                 stretch_set, legs_exercise_id, core_exercise_id, upper_exercise_id,
                 stretch_target_seconds, meditate_target_seconds, move_target_reps,
                 swapped, updated_at`,
      [
        params.userId,
        d,
        regenerated.choice.legs_exercise_id,
        regenerated.choice.core_exercise_id,
        regenerated.choice.upper_exercise_id,
        JSON.stringify(resetSwapped),
      ]
    );
    const saved = serializePlan(regenRes.rows[0]);
    plansByDate.set(saved.local_date, saved);
    updatedPlans.push(saved);
  }

  const alternatives = rankAlternativesForDay({
    userId: params.userId,
    localDate: params.date,
    block: params.block,
    currentPlan: updatedPlan,
    standingOnly: params.standingOnly,
    pools,
    userEquipment: equipment,
    history: historyBeforeDate,
  });

  return {
    plan: updatedPlan,
    alternatives,
    updated_plans: updatedPlans,
  };
}

/**
 * Updates target snapshots on unstarted daily_plans from userToday onward.
 * Past and started days are never rewritten.
 */
export async function refreshFutureUnstartedPlanTargets(
  client: pg.PoolClient,
  userId: string,
  userToday: string
): Promise<void> {
  await client.query('SELECT last_seq FROM users WHERE id = $1 FOR UPDATE', [userId]);

  const unstartedRes = await client.query<{ local_date: string }>(
    `SELECT to_char(dp.local_date, 'YYYY-MM-DD') AS local_date
     FROM daily_plans dp
     WHERE dp.user_id = $1
       AND dp.local_date >= $2::date
       AND NOT EXISTS (
         SELECT 1 FROM rep_entries r
         WHERE r.user_id = dp.user_id AND r.local_date = dp.local_date AND r.deleted_at IS NULL
       )
       AND NOT EXISTS (
         SELECT 1 FROM stretch_sessions s
         WHERE s.user_id = dp.user_id AND s.local_date = dp.local_date AND s.deleted_at IS NULL
       )
       AND NOT EXISTS (
         SELECT 1 FROM meditation_sessions m
         WHERE m.user_id = dp.user_id AND m.local_date = dp.local_date AND m.deleted_at IS NULL
       )
     ORDER BY dp.local_date ASC`,
    [userId, userToday]
  );

  for (const row of unstartedRes.rows) {
    const targets = await targetsFor(userId, row.local_date, client);
    await client.query(
      `UPDATE daily_plans
       SET stretch_target_seconds = $3,
           meditate_target_seconds = $4,
           move_target_reps = $5,
           targets = $6::jsonb,
           updated_at = now()
       WHERE user_id = $1 AND local_date = $2::date`,
      [
        userId,
        row.local_date,
        targets.stretch,
        targets.meditate * 60,
        targets.move,
        JSON.stringify(targets),
      ]
    );
  }
}
