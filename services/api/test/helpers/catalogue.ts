import fs from 'node:fs';
import path from 'node:path';
import type pg from 'pg';
import type { Block, CoreEmphasis, LoadRating, PoolsByBlock } from '../../src/domain/rotation.js';

interface RawPoolItem {
  id: string;
  source: 'repdb' | 'fedb';
  load: LoadRating;
  standing: boolean;
  unilateral?: boolean;
  emphasis?: CoreEmphasis;
  equipment: string[];
}

interface RawPoolsFile {
  legs: RawPoolItem[];
  core: RawPoolItem[];
  upper: RawPoolItem[];
}

const POOLS_PATH = path.resolve(import.meta.dirname, '../../../../content/pools.json');

export function loadPoolsFromContent(): PoolsByBlock {
  const raw = JSON.parse(fs.readFileSync(POOLS_PATH, 'utf8')) as RawPoolsFile;
  const toCandidates = (block: Block, items: RawPoolItem[]) =>
    items.map((item) => ({
      exercise_id: `${item.source}:${item.id}`,
      block,
      load: item.load,
      standing: item.standing,
      emphasis: item.emphasis ?? null,
      equipment: item.equipment ?? [],
    }));

  return {
    legs: toCandidates('legs', raw.legs),
    core: toCandidates('core', raw.core),
    upper: toCandidates('upper', raw.upper),
  };
}

export async function seedCatalogueFromContent(pool: pg.Pool): Promise<PoolsByBlock> {
  const raw = JSON.parse(fs.readFileSync(POOLS_PATH, 'utf8')) as RawPoolsFile;
  for (const block of ['legs', 'core', 'upper'] as const) {
    for (const item of raw[block]) {
      const exerciseId = `${item.source}:${item.id}`;
      await pool.query(
        `INSERT INTO exercises (id, source, names, instructions, images, is_unilateral)
         VALUES ($1, $2, $3::jsonb, $4::jsonb, '[]'::jsonb, $5)
         ON CONFLICT (id) DO NOTHING`,
        [
          exerciseId,
          item.source,
          JSON.stringify({ en: item.id }),
          JSON.stringify({ en: [`Perform ${item.id}.`] }),
          Boolean(item.unilateral),
        ]
      );
      await pool.query(
        `INSERT INTO pool_items (exercise_id, block, load, standing, emphasis, equipment)
         VALUES ($1, $2, $3, $4, $5, $6::jsonb)
         ON CONFLICT (exercise_id, block) DO NOTHING`,
        [
          exerciseId,
          block,
          item.load,
          item.standing,
          item.emphasis ?? null,
          JSON.stringify(item.equipment ?? []),
        ]
      );
    }
  }
  return loadPoolsFromContent();
}
