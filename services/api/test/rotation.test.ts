import { describe, expect, it } from 'vitest';
import { stretchSetForDate } from '../src/domain/dates.js';
import { generatePlanForDate, runSimulation } from '../src/domain/rotation.js';
import { loadPoolsFromContent } from './helpers/catalogue.js';

describe('Rotation domain logic and 365-day simulation', () => {
  const pools = loadPoolsFromContent();

  it('alternates stretch sets A and B by parity of days since 2027-01-01', () => {
    expect(stretchSetForDate('2027-01-01')).toBe('A');
    expect(stretchSetForDate('2027-01-02')).toBe('B');
    expect(stretchSetForDate('2027-01-03')).toBe('A');
    expect(stretchSetForDate('2026-12-31')).toBe('B');
  });

  it('runs a 365-day simulation across 5 seeds without ever breaking rules 2 or 3 or dropping rule 1 for back', () => {
    const seeds = [
      'seed-user-alpha',
      'seed-user-bravo',
      'seed-user-charlie',
      'seed-user-delta',
      'seed-user-echo',
    ];

    const report: Array<Record<string, unknown>> = [];

    for (const seed of seeds) {
      const { plans, stats } = runSimulation({
        seedUserId: seed,
        startDate: '2027-01-01',
        days: 365,
        pools,
      });

      expect(plans).toHaveLength(365);
      expect(stats.rule2Violations).toBe(0);
      expect(stats.rule3Violations).toBe(0);
      expect(stats.droppedRule1OnBack).toBe(0);

      // Day 1 starts with 'core' emphasis.
      const day1Core = pools.core.find((c) => c.exercise_id === plans[0].core_exercise_id);
      expect(day1Core?.emphasis).toBe('core');

      report.push({ seed, ...stats });
    }

    console.info('365-day simulation drop statistics:', JSON.stringify(report));
  });

  it('filters exercises by user equipment and obeys swap-to-H next-day constraint', () => {
    const poolsWithBand = {
      ...pools,
      upper: [
        ...pools.upper,
        {
          exercise_id: 'custom:band-row',
          block: 'upper' as const,
          load: 'M' as const,
          standing: true,
          emphasis: null,
          equipment: ['resistance_band'],
        },
      ],
    };

    const simNoGear = runSimulation({
      seedUserId: 'no-gear-user',
      startDate: '2027-01-01',
      days: 30,
      pools: poolsWithBand,
      userEquipment: [],
    });
    expect(simNoGear.plans.some((p) => p.upper_exercise_id === 'custom:band-row')).toBe(false);

    // Force day 1 upper to an H exercise, then generate day 2: day 2 upper must be non-H.
    const day2 = generatePlanForDate({
      userId: 'swap-h-user',
      localDate: '2027-01-02',
      pools,
      userEquipment: [],
      history: [
        {
          local_date: '2027-01-01',
          legs_exercise_id: 'repdb:bodyweight-squat',
          core_exercise_id: 'repdb:dead-bug',
          upper_exercise_id: 'repdb:push-up', // load: H
        },
      ],
    });
    const day2Upper = pools.upper.find((u) => u.exercise_id === day2.choice.upper_exercise_id);
    expect(day2Upper?.load).not.toBe('H');
  });
});
