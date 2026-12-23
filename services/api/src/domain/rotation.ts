import crypto from 'node:crypto';
import { addDays } from './dates.js';

export type Block = 'legs' | 'core' | 'upper';
export type LoadRating = 'H' | 'M' | 'L';
export type CoreEmphasis = 'core' | 'back';
export type DroppableRule = 5 | 4 | 1;

export interface PoolCandidate {
  exercise_id: string;
  block: Block;
  load: LoadRating;
  standing: boolean;
  emphasis: CoreEmphasis | null;
  equipment: string[];
}

export interface PlanChoice {
  local_date: string;
  legs_exercise_id: string;
  core_exercise_id: string;
  upper_exercise_id: string;
}

export interface PoolsByBlock {
  legs: PoolCandidate[];
  core: PoolCandidate[];
  upper: PoolCandidate[];
}

export interface GeneratedDayResult {
  choice: PlanChoice;
  droppedRules: DroppableRule[];
  coreEmphasis: CoreEmphasis;
}

export interface SimulationStats {
  days: number;
  droppedRule5: number;
  droppedRule4: number;
  droppedRule1: number;
  droppedRule1OnBack: number;
  rule2Violations: number;
  rule3Violations: number;
}

/**
 * Deterministic PRNG seeded by a string (SHA-256 -> Mulberry32).
 */
export function createSeededRng(seed: string): () => number {
  const digest = crypto.createHash('sha256').update(seed).digest();
  let state = digest.readUInt32LE(0);
  return () => {
    state = (state + 0x6d2b79f5) >>> 0;
    let t = Math.imul(state ^ (state >>> 15), 1 | state);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4_294_967_296;
  };
}

/**
 * Filters pool items to those whose required equipment is a subset of userEquipment.
 */
export function filterPoolsByEquipment(
  pools: PoolsByBlock,
  userEquipment: readonly string[]
): PoolsByBlock {
  const owned = new Set(userEquipment);
  const isEligible = (item: PoolCandidate): boolean =>
    item.equipment.every((req) => owned.has(req));

  return {
    legs: pools.legs.filter(isEligible),
    core: pools.core.filter(isEligible),
    upper: pools.upper.filter(isEligible),
  };
}

function buildItemLookup(pools: PoolsByBlock): Map<string, PoolCandidate> {
  const map = new Map<string, PoolCandidate>();
  for (const block of ['legs', 'core', 'upper'] as const) {
    for (const item of pools[block]) {
      map.set(`${block}:${item.exercise_id}`, item);
    }
  }
  return map;
}

function buildHistoryContext(
  targetDate: string,
  history: readonly PlanChoice[],
  itemLookup: Map<string, PoolCandidate>
) {
  const byDate = new Map<string, PlanChoice>();
  const lastUsed: Record<Block, Map<string, string>> = {
    legs: new Map(),
    core: new Map(),
    upper: new Map(),
  };

  for (const entry of history) {
    if (entry.local_date >= targetDate) {
      continue;
    }
    byDate.set(entry.local_date, entry);

    const pairs: Array<[Block, string]> = [
      ['legs', entry.legs_exercise_id],
      ['core', entry.core_exercise_id],
      ['upper', entry.upper_exercise_id],
    ];
    for (const [block, exerciseId] of pairs) {
      const prev = lastUsed[block].get(exerciseId);
      if (!prev || entry.local_date > prev) {
        lastUsed[block].set(exerciseId, entry.local_date);
      }
    }
  }

  const prev1 = byDate.get(addDays(targetDate, -1));
  const prev2 = byDate.get(addDays(targetDate, -2));
  const prev3 = byDate.get(addDays(targetDate, -3));

  const recent3: Record<Block, Set<string>> = {
    legs: new Set(),
    core: new Set(),
    upper: new Set(),
  };
  for (const prev of [prev1, prev2, prev3]) {
    if (!prev) continue;
    recent3.legs.add(prev.legs_exercise_id);
    recent3.core.add(prev.core_exercise_id);
    recent3.upper.add(prev.upper_exercise_id);
  }

  const prevHigh: Record<Block, boolean> = {
    legs: prev1 ? itemLookup.get(`legs:${prev1.legs_exercise_id}`)?.load === 'H' : false,
    core: prev1 ? itemLookup.get(`core:${prev1.core_exercise_id}`)?.load === 'H' : false,
    upper: prev1 ? itemLookup.get(`upper:${prev1.upper_exercise_id}`)?.load === 'H' : false,
  };

  let requiredCoreEmphasis: CoreEmphasis = 'core';
  if (prev1) {
    const prevEmphasis = itemLookup.get(`core:${prev1.core_exercise_id}`)?.emphasis;
    if (prevEmphasis === 'core') {
      requiredCoreEmphasis = 'back';
    } else if (prevEmphasis === 'back') {
      requiredCoreEmphasis = 'core';
    }
  }

  return { lastUsed, recent3, prevHigh, requiredCoreEmphasis };
}

function rankCandidates(
  candidates: readonly PoolCandidate[],
  lastUsedMap: Map<string, string>,
  rng: () => number
): PoolCandidate[] {
  const decorated = candidates.map((item) => ({
    item,
    lastUsed: lastUsedMap.get(item.exercise_id) ?? '',
    tie: rng(),
  }));

  decorated.sort((a, b) => {
    if (a.lastUsed !== b.lastUsed) {
      return a.lastUsed < b.lastUsed ? -1 : 1;
    }
    if (a.tie !== b.tie) {
      return a.tie - b.tie;
    }
    return a.item.exercise_id.localeCompare(b.item.exercise_id);
  });

  return decorated.map((d) => d.item);
}

interface ActiveRules {
  rule1: boolean;
  rule4: boolean;
  rule5: boolean;
}

function passesRules(
  legs: PoolCandidate,
  core: PoolCandidate,
  upper: PoolCandidate,
  ctx: ReturnType<typeof buildHistoryContext>,
  active: ActiveRules
): boolean {
  // Rule 2 (never dropped): a block is never H two days in a row.
  if ((ctx.prevHigh.legs && legs.load === 'H') ||
      (ctx.prevHigh.core && core.load === 'H') ||
      (ctx.prevHigh.upper && upper.load === 'H')) {
    return false;
  }

  // Rule 3 (never dropped): core/back emphasis alternates daily.
  if (core.emphasis !== ctx.requiredCoreEmphasis) {
    return false;
  }

  // Rule 1: not used in that block during the previous 3 days.
  if (active.rule1) {
    if (
      ctx.recent3.legs.has(legs.exercise_id) ||
      ctx.recent3.core.has(core.exercise_id) ||
      ctx.recent3.upper.has(upper.exercise_id)
    ) {
      return false;
    }
  }

  // Rule 4: at most 2 H exercises on the same day.
  if (active.rule4) {
    const highCount =
      (legs.load === 'H' ? 1 : 0) +
      (core.load === 'H' ? 1 : 0) +
      (upper.load === 'H' ? 1 : 0);
    if (highCount > 2) {
      return false;
    }
  }

  // Rule 5: at least 1 standing exercise per day.
  if (active.rule5) {
    if (!legs.standing && !core.standing && !upper.standing) {
      return false;
    }
  }

  return true;
}

const RULE_DROP_STAGES: ReadonlyArray<{ active: ActiveRules; dropped: DroppableRule[] }> = [
  { active: { rule1: true, rule4: true, rule5: true }, dropped: [] },
  { active: { rule1: true, rule4: true, rule5: false }, dropped: [5] },
  { active: { rule1: true, rule4: false, rule5: false }, dropped: [5, 4] },
  { active: { rule1: false, rule4: false, rule5: false }, dropped: [5, 4, 1] },
];

/**
 * Picks one day's legs/core/upper exercises using LRU + seeded tie-breaks and rules 1-5.
 * Drops rules in order 5, 4, 1 cumulatively if needed; never drops rules 2 or 3.
 */
export function generatePlanForDate(params: {
  userId: string;
  localDate: string;
  pools: PoolsByBlock;
  userEquipment: readonly string[];
  history: readonly PlanChoice[];
}): GeneratedDayResult {
  const eligible = filterPoolsByEquipment(params.pools, params.userEquipment);
  if (eligible.legs.length === 0 || eligible.core.length === 0 || eligible.upper.length === 0) {
    throw new Error(`No eligible exercises for user ${params.userId} on ${params.localDate}`);
  }

  const itemLookup = buildItemLookup(params.pools);
  const ctx = buildHistoryContext(params.localDate, params.history, itemLookup);
  const rng = createSeededRng(`${params.userId}:${params.localDate}`);

  const rankedLegs = rankCandidates(eligible.legs, ctx.lastUsed.legs, rng);
  const rankedCore = rankCandidates(eligible.core, ctx.lastUsed.core, rng);
  const rankedUpper = rankCandidates(eligible.upper, ctx.lastUsed.upper, rng);

  // Order cartesian product by sum of ranks (then max rank, then i, j, k)
  // so LRU ranking is balanced across all three blocks.
  const combos: Array<{ i: number; j: number; k: number; score: number; maxRank: number }> = [];
  for (let i = 0; i < rankedLegs.length; i += 1) {
    for (let j = 0; j < rankedCore.length; j += 1) {
      for (let k = 0; k < rankedUpper.length; k += 1) {
        combos.push({
          i,
          j,
          k,
          score: i + j + k,
          maxRank: Math.max(i, j, k),
        });
      }
    }
  }
  combos.sort(
    (a, b) =>
      a.score - b.score ||
      a.maxRank - b.maxRank ||
      a.i - b.i ||
      a.j - b.j ||
      a.k - b.k
  );

  for (const stage of RULE_DROP_STAGES) {
    for (const combo of combos) {
      const legs = rankedLegs[combo.i];
      const core = rankedCore[combo.j];
      const upper = rankedUpper[combo.k];
      if (passesRules(legs, core, upper, ctx, stage.active)) {
        return {
          choice: {
            local_date: params.localDate,
            legs_exercise_id: legs.exercise_id,
            core_exercise_id: core.exercise_id,
            upper_exercise_id: upper.exercise_id,
          },
          droppedRules: stage.dropped,
          coreEmphasis: ctx.requiredCoreEmphasis,
        };
      }
    }
  }

  throw new Error(
    `Impossible rotation constraint for user ${params.userId} on ${params.localDate}`
  );
}

/**
 * Returns up to 3 alternative exercise IDs for a block on a given day,
 * ranked by rule compliance first (all rules, then rules 2+3), then LRU.
 */
export function rankAlternativesForDay(params: {
  userId: string;
  localDate: string;
  block: Block;
  currentPlan: PlanChoice;
  standingOnly: boolean;
  pools: PoolsByBlock;
  userEquipment: readonly string[];
  history: readonly PlanChoice[];
}): string[] {
  const eligible = filterPoolsByEquipment(params.pools, params.userEquipment);
  const itemLookup = buildItemLookup(params.pools);
  const ctx = buildHistoryContext(params.localDate, params.history, itemLookup);
  const rng = createSeededRng(`${params.userId}:${params.localDate}:alt:${params.block}`);

  const currentId =
    params.block === 'legs'
      ? params.currentPlan.legs_exercise_id
      : params.block === 'core'
        ? params.currentPlan.core_exercise_id
        : params.currentPlan.upper_exercise_id;

  const currentLegs = itemLookup.get(`legs:${params.currentPlan.legs_exercise_id}`);
  const currentCore = itemLookup.get(`core:${params.currentPlan.core_exercise_id}`);
  const currentUpper = itemLookup.get(`upper:${params.currentPlan.upper_exercise_id}`);

  const candidates = eligible[params.block].filter((item) => {
    if (item.exercise_id === currentId) return false;
    if (params.standingOnly && !item.standing) return false;
    return true;
  });

  const decorated = candidates.map((item) => {
    const legs = params.block === 'legs' ? item : currentLegs;
    const core = params.block === 'core' ? item : currentCore;
    const upper = params.block === 'upper' ? item : currentUpper;

    const passesAll =
      legs && core && upper
        ? passesRules(legs, core, upper, ctx, { rule1: true, rule4: true, rule5: true })
        : false;
    const passesCore =
      legs && core && upper
        ? passesRules(legs, core, upper, ctx, { rule1: false, rule4: false, rule5: false })
        : false;

    return {
      id: item.exercise_id,
      passesAll: passesAll ? 0 : 1,
      passesCore: passesCore ? 0 : 1,
      lastUsed: ctx.lastUsed[params.block].get(item.exercise_id) ?? '',
      tie: rng(),
    };
  });

  decorated.sort((a, b) => {
    if (a.passesAll !== b.passesAll) return a.passesAll - b.passesAll;
    if (a.passesCore !== b.passesCore) return a.passesCore - b.passesCore;
    if (a.lastUsed !== b.lastUsed) return a.lastUsed < b.lastUsed ? -1 : 1;
    if (a.tie !== b.tie) return a.tie - b.tie;
    return a.id.localeCompare(b.id);
  });

  return decorated.slice(0, 3).map((d) => d.id);
}

/**
 * Runs a multi-day in-memory simulation and reports rule drop and violation counts.
 */
export function runSimulation(params: {
  seedUserId: string;
  startDate: string;
  days: number;
  pools: PoolsByBlock;
  userEquipment?: readonly string[];
}): { plans: PlanChoice[]; stats: SimulationStats } {
  const equipment = params.userEquipment ?? [];
  const plans: PlanChoice[] = [];
  const itemLookup = buildItemLookup(params.pools);

  const stats: SimulationStats = {
    days: params.days,
    droppedRule5: 0,
    droppedRule4: 0,
    droppedRule1: 0,
    droppedRule1OnBack: 0,
    rule2Violations: 0,
    rule3Violations: 0,
  };

  for (let i = 0; i < params.days; i += 1) {
    const localDate = addDays(params.startDate, i);
    const result = generatePlanForDate({
      userId: params.seedUserId,
      localDate,
      pools: params.pools,
      userEquipment: equipment,
      history: plans,
    });

    if (result.droppedRules.includes(5)) stats.droppedRule5 += 1;
    if (result.droppedRules.includes(4)) stats.droppedRule4 += 1;
    if (result.droppedRules.includes(1)) {
      stats.droppedRule1 += 1;
      if (result.coreEmphasis === 'back') {
        stats.droppedRule1OnBack += 1;
      }
    }

    if (plans.length > 0) {
      const prev = plans[plans.length - 1];
      const cur = result.choice;
      if (
        (itemLookup.get(`legs:${prev.legs_exercise_id}`)?.load === 'H' &&
          itemLookup.get(`legs:${cur.legs_exercise_id}`)?.load === 'H') ||
        (itemLookup.get(`core:${prev.core_exercise_id}`)?.load === 'H' &&
          itemLookup.get(`core:${cur.core_exercise_id}`)?.load === 'H') ||
        (itemLookup.get(`upper:${prev.upper_exercise_id}`)?.load === 'H' &&
          itemLookup.get(`upper:${cur.upper_exercise_id}`)?.load === 'H')
      ) {
        stats.rule2Violations += 1;
      }

      const prevEmp = itemLookup.get(`core:${prev.core_exercise_id}`)?.emphasis;
      const curEmp = itemLookup.get(`core:${cur.core_exercise_id}`)?.emphasis;
      if (prevEmp === curEmp) {
        stats.rule3Violations += 1;
      }
    }

    plans.push(result.choice);
  }

  return { plans, stats };
}
