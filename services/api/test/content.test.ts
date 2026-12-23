import fs from 'node:fs';
import path from 'node:path';
import type { AddressInfo } from 'node:net';
import { describe, expect, it } from 'vitest';
import { createApp } from '../src/app.js';

interface PoolEntry {
  id: string;
  source: 'repdb' | 'fedb';
  load: 'H' | 'M' | 'L';
  standing: boolean;
  unilateral?: boolean;
  emphasis?: 'core' | 'back';
  equipment: string[];
}

interface PoolsFile {
  legs: PoolEntry[];
  core: PoolEntry[];
  upper: PoolEntry[];
}

interface StretchStep {
  id: string;
  source: 'repdb' | 'custom';
  focus: string[];
  seconds: number;
  perSide: boolean;
  cue?: string;
}

interface StretchesFile {
  transitionSeconds: number;
  totalSeconds: number;
  minimumActiveSeconds: number;
  customExercises: Record<string, unknown>;
  sets: {
    A: StretchStep[];
    B: StretchStep[];
  };
}

const CONTENT_DIR = path.resolve(import.meta.dirname, '../../../content');
const VALID_ID_RE = /^[A-Za-z0-9]+(?:[-_][A-Za-z0-9]+)*$/;

function readJson<T>(filename: string): T {
  const fullPath = path.join(CONTENT_DIR, filename);
  return JSON.parse(fs.readFileSync(fullPath, 'utf8')) as T;
}

describe('content/stretches.json', () => {
  const stretches = readJson<StretchesFile>('stretches.json');

  it.each(['A', 'B'] as const)('set %s totals exactly 600s with 12 x 5s transitions', (setName) => {
    const steps = stretches.sets[setName];
    expect(steps.length).toBeGreaterThan(1);

    const workSeconds = steps.reduce(
      (sum, step) => sum + step.seconds * (step.perSide ? 2 : 1),
      0
    );
    const transitionsBetweenSteps = steps.length - 1;
    const transitionsBetweenSides = steps.filter((step) => step.perSide).length;
    const totalTransitions = transitionsBetweenSteps + transitionsBetweenSides;

    expect(totalTransitions).toBe(12);
    expect(stretches.transitionSeconds).toBe(5);
    expect(workSeconds).toBe(540);
    expect(workSeconds + totalTransitions * stretches.transitionSeconds).toBe(600);
  });

  it('includes the rib cue on every shoulder or chest step and has well-formed IDs', () => {
    for (const steps of [stretches.sets.A, stretches.sets.B]) {
      for (const step of steps) {
        expect(step.id).toMatch(VALID_ID_RE);
        const needsCue = step.focus.some((area) => area === 'shoulders' || area === 'chest');
        if (needsCue) {
          expect(step.cue).toBe('ribs down, long exhale');
        }
        if (step.source === 'custom') {
          expect(stretches.customExercises).toHaveProperty(step.id);
        }
      }
    }
  });
});

describe('content/meditations.json', () => {
  interface MeditationsFile {
    warning: string;
    warnings: Record<string, string>;
    segments: {
      settle: { seconds: number; cues: Record<string, string[]> };
      close: { seconds: number; cues: Record<string, string[]> };
    };
    openers: Array<{
      id: string;
      seconds: number;
      cues: Record<string, Record<string, string>>;
    }>;
    practices: Array<{
      id: string;
      name: string;
      description: string;
      icon: string;
      script: Record<string, Record<string, unknown>>;
    }>;
  }

  const meditations = readJson<MeditationsFile>('meditations.json');

  it('defines all 5 practices with EN/ES/DE scripts and settle/close/opener cues', () => {
    expect(meditations.practices.map((p) => p.id)).toEqual([
      'breath_observation',
      'body_scan',
      'breath_counting',
      'loving_kindness',
      'focus_reset',
    ]);

    for (const lang of ['en', 'es', 'de']) {
      expect(meditations.warnings[lang]).toBeTruthy();
      expect(meditations.segments.settle.cues[lang].length).toBeGreaterThanOrEqual(2);
      expect(meditations.segments.close.cues[lang].length).toBeGreaterThanOrEqual(2);
      for (const opener of meditations.openers) {
        expect(opener.cues[lang].inhale).toBeTruthy();
      }
      for (const practice of meditations.practices) {
        expect(practice.script[lang]).toBeDefined();
      }
    }
  });
});

describe('content/pools.json', () => {
  const pools = readJson<PoolsFile>('pools.json');

  it('has unique, well-formed exercise IDs within and across blocks', () => {
    const seen = new Set<string>();
    for (const block of ['legs', 'core', 'upper'] as const) {
      const items = pools[block];
      expect(items.length).toBeGreaterThan(0);

      for (const item of items) {
        expect(item.id).toMatch(VALID_ID_RE);
        expect(seen.has(item.id)).toBe(false);
        seen.add(item.id);

        if (item.id === 'Arm_Circles') {
          expect(item.source).toBe('fedb');
        } else {
          expect(item.source).toBe('repdb');
        }
      }
    }
  });
});

describe('GET /healthz', () => {
  it('returns 200 when DB query succeeds and 503 when it fails', async () => {
    let shouldFail = false;
    const app = createApp({
      pool: {
        query: (async () => {
          if (shouldFail) {
            throw new Error('connection failed');
          }
          return { rows: [{ '?column?': 1 }] };
        }) as never,
      },
    });

    const server = app.listen(0);
    try {
      const { port } = server.address() as AddressInfo;
      const okRes = await fetch(`http://127.0.0.1:${port}/healthz`);
      expect(okRes.status).toBe(200);
      expect(await okRes.json()).toEqual({ status: 'ok', db: 'ok' });

      shouldFail = true;
      const errRes = await fetch(`http://127.0.0.1:${port}/healthz`);
      expect(errRes.status).toBe(503);
      expect(await errRes.json()).toEqual({ status: 'error', db: 'error' });

      const stubRes = await fetch(`http://127.0.0.1:${port}/v1/stats/overview`);
      expect(stubRes.status).toBe(501);
      expect(await stubRes.json()).toEqual({ error: 'not_implemented' });
    } finally {
      server.close();
    }
  });
});
