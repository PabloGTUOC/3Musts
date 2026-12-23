#!/usr/bin/env node
import fs from 'node:fs/promises';
import { createWriteStream } from 'node:fs';
import path from 'node:path';
import { Readable } from 'node:stream';
import { pipeline } from 'node:stream/promises';
import pg from 'pg';
import * as tar from 'tar';

const { Pool } = pg;

const REPDB_COMMIT = '240f80216db18050f19d9cd8402ca126476d2b96';
const FEDB_COMMIT = 'a304abf2afcf2d2e89db658431f2a1ae52b5ebf1';

const REPDB_TARBALL_URL = `https://codeload.github.com/RepDB/exercise-dataset/tar.gz/${REPDB_COMMIT}`;
const FEDB_TARBALL_URL = `https://codeload.github.com/yuhonas/free-exercise-db/tar.gz/${FEDB_COMMIT}`;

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

interface CustomExercise {
  id: string;
  source: 'custom';
  names: Record<string, string>;
  instructions: Record<string, string[]>;
  is_unilateral?: boolean;
}

interface StretchesFile {
  transitionSeconds: number;
  totalSeconds: number;
  minimumActiveSeconds: number;
  customExercises: Record<string, CustomExercise>;
  sets: {
    A: StretchStep[];
    B: StretchStep[];
  };
}

interface RepDbExercise {
  id: string;
  name_en?: string;
  name_de?: string;
  name_es?: string;
  instructions_en?: string[];
  instructions_de?: string[];
  instructions_es?: string[];
  is_unilateral?: boolean;
  images?: {
    flat?: Record<string, string>;
  };
}

interface FedbExercise {
  id: string;
  name: string;
  instructions?: string[];
  images?: string[];
}

interface NormalizedExercise {
  id: string;
  source: 'repdb' | 'fedb' | 'custom';
  names: Record<string, string>;
  instructions: Record<string, string[]>;
  images: string[];
  is_unilateral: boolean;
  imageCopies: Array<{ src: string; destRel: string }>;
}

async function exists(filePath: string): Promise<boolean> {
  try {
    await fs.access(filePath);
    return true;
  } catch {
    return false;
  }
}

async function ensureDataset(
  name: string,
  url: string,
  destDir: string,
  markerRelPath: string
): Promise<void> {
  const markerPath = path.join(destDir, markerRelPath);
  if (await exists(markerPath)) {
    return;
  }

  await fs.mkdir(destDir, { recursive: true });
  const tgzPath = `${destDir}.tar.gz`;

  console.log(`Downloading ${name} from ${url}...`);
  const res = await fetch(url);
  if (!res.ok || !res.body) {
    throw new Error(`Failed to download ${name}: HTTP ${res.status}`);
  }

  await pipeline(Readable.fromWeb(res.body as never), createWriteStream(tgzPath));

  console.log(`Extracting ${name} into ${destDir}...`);
  await tar.x({
    file: tgzPath,
    cwd: destDir,
    strip: 1,
    filter: (entryPath) => !entryPath.includes('premium-samples/'),
  });

  await fs.rm(tgzPath, { force: true });

  if (!(await exists(markerPath))) {
    throw new Error(`Expected ${markerPath} after extracting ${name}`);
  }
}

function resolveContentDir(): string {
  return process.env.CONTENT_DIR ?? path.resolve(import.meta.dirname, '../../../content');
}

function buildLocalizedNames(
  en?: string,
  de?: string,
  es?: string
): Record<string, string> {
  const out: Record<string, string> = {};
  if (en) out.en = en;
  if (de) out.de = de;
  if (es) out.es = es;
  return out;
}

function buildLocalizedInstructions(
  en?: string[],
  de?: string[],
  es?: string[]
): Record<string, string[]> {
  const out: Record<string, string[]> = {};
  if (en && en.length > 0) out.en = en;
  if (de && de.length > 0) out.de = de;
  if (es && es.length > 0) out.es = es;
  return out;
}

async function main(): Promise<void> {
  const databaseUrl = process.env.DATABASE_URL;
  if (!databaseUrl) {
    throw new Error('DATABASE_URL environment variable is required');
  }

  const cacheDir = process.env.CACHE_DIR ?? '/tmp/3musts-cache';
  const mediaDir = process.env.MEDIA_DIR ?? '/data/media';
  const contentDir = resolveContentDir();

  const repdbDir = path.join(cacheDir, 'repdb');
  const fedbDir = path.join(cacheDir, 'fedb');

  await ensureDataset('RepDB', REPDB_TARBALL_URL, repdbDir, 'exercises.json');
  await ensureDataset('free-exercise-db', FEDB_TARBALL_URL, fedbDir, 'dist/exercises.json');

  const pools = JSON.parse(
    await fs.readFile(path.join(contentDir, 'pools.json'), 'utf8')
  ) as PoolsFile;
  const stretches = JSON.parse(
    await fs.readFile(path.join(contentDir, 'stretches.json'), 'utf8')
  ) as StretchesFile;
  const meditations = JSON.parse(
    await fs.readFile(path.join(contentDir, 'meditations.json'), 'utf8')
  ) as Record<string, unknown>;

  const repdbRaw = JSON.parse(
    await fs.readFile(path.join(repdbDir, 'exercises.json'), 'utf8')
  ) as { exercises: RepDbExercise[] };
  const fedbRaw = JSON.parse(
    await fs.readFile(path.join(fedbDir, 'dist/exercises.json'), 'utf8')
  ) as FedbExercise[];

  const repdbMap = new Map(repdbRaw.exercises.map((e) => [e.id, e]));
  const fedbMap = new Map(fedbRaw.map((e) => [e.id, e]));

  const referenced = new Map<string, { source: 'repdb' | 'fedb'; rawId: string }>();

  for (const block of ['legs', 'core', 'upper'] as const) {
    for (const item of pools[block]) {
      referenced.set(`${item.source}:${item.id}`, {
        source: item.source,
        rawId: item.id,
      });
    }
  }

  for (const setName of ['A', 'B'] as const) {
    for (const step of stretches.sets[setName]) {
      if (step.source === 'custom') continue;
      referenced.set(`${step.source}:${step.id}`, {
        source: step.source,
        rawId: step.id,
      });
    }
  }

  const missingIds: string[] = [];
  const exercisesToUpsert: NormalizedExercise[] = [];

  for (const [prefixedId, ref] of referenced.entries()) {
    if (ref.source === 'repdb') {
      const found = repdbMap.get(ref.rawId);
      if (!found) {
        missingIds.push(prefixedId);
        continue;
      }

      const flatImages = found.images?.flat ?? {};
      const imageCopies: Array<{ src: string; destRel: string }> = [];
      for (const [variant, relPath] of Object.entries(flatImages)) {
        const srcPath = path.join(repdbDir, relPath);
        if (!(await exists(srcPath))) {
          throw new Error(`Missing image file for ${prefixedId}: ${srcPath}`);
        }
        const ext = path.extname(relPath) || '.webp';
        const destRel = path.posix.join('repdb', ref.rawId, `${variant}${ext}`);
        imageCopies.push({ src: srcPath, destRel });
      }

      exercisesToUpsert.push({
        id: prefixedId,
        source: 'repdb',
        names: buildLocalizedNames(found.name_en, found.name_de, found.name_es),
        instructions: buildLocalizedInstructions(
          found.instructions_en,
          found.instructions_de,
          found.instructions_es
        ),
        images: imageCopies.map((c) => c.destRel),
        is_unilateral: Boolean(found.is_unilateral),
        imageCopies,
      });
    } else {
      const found = fedbMap.get(ref.rawId);
      if (!found) {
        missingIds.push(prefixedId);
        continue;
      }

      const imageCopies: Array<{ src: string; destRel: string }> = [];
      for (const relPath of found.images ?? []) {
        const srcPath = path.join(fedbDir, 'exercises', relPath);
        if (!(await exists(srcPath))) {
          throw new Error(`Missing image file for ${prefixedId}: ${srcPath}`);
        }
        const filename = path.basename(relPath);
        const destRel = path.posix.join('fedb', ref.rawId, filename);
        imageCopies.push({ src: srcPath, destRel });
      }

      exercisesToUpsert.push({
        id: prefixedId,
        source: 'fedb',
        names: buildLocalizedNames(found.name),
        instructions: buildLocalizedInstructions(found.instructions),
        images: imageCopies.map((c) => c.destRel),
        is_unilateral: false,
        imageCopies,
      });
    }
  }

  if (missingIds.length > 0) {
    console.error('Missing exercise IDs from pinned sources:');
    for (const id of missingIds.sort()) {
      console.error(`  - ${id}`);
    }
    process.exit(1);
  }

  for (const custom of Object.values(stretches.customExercises)) {
    exercisesToUpsert.push({
      id: `custom:${custom.id}`,
      source: 'custom',
      names: custom.names,
      instructions: custom.instructions,
      images: [],
      is_unilateral: Boolean(custom.is_unilateral),
      imageCopies: [],
    });
  }

  await fs.mkdir(mediaDir, { recursive: true });
  let copiedCount = 0;
  for (const exercise of exercisesToUpsert) {
    for (const copy of exercise.imageCopies) {
      const destPath = path.join(mediaDir, copy.destRel);
      await fs.mkdir(path.dirname(destPath), { recursive: true });
      await fs.copyFile(copy.src, destPath);
      copiedCount += 1;
    }
  }

  const pool = new Pool({ connectionString: databaseUrl });
  const client = await pool.connect();

  try {
    await client.query('BEGIN');

    for (const ex of exercisesToUpsert) {
      await client.query(
        `INSERT INTO exercises (id, source, names, instructions, images, is_unilateral)
         VALUES ($1, $2, $3::jsonb, $4::jsonb, $5::jsonb, $6)
         ON CONFLICT (id) DO UPDATE SET
           source = EXCLUDED.source,
           names = EXCLUDED.names,
           instructions = EXCLUDED.instructions,
           images = EXCLUDED.images,
           is_unilateral = EXCLUDED.is_unilateral`,
        [
          ex.id,
          ex.source,
          JSON.stringify(ex.names),
          JSON.stringify(ex.instructions),
          JSON.stringify(ex.images),
          ex.is_unilateral,
        ]
      );
    }

    const activePoolKeys: Array<[string, string]> = [];
    for (const block of ['legs', 'core', 'upper'] as const) {
      for (const item of pools[block]) {
        const exerciseId = `${item.source}:${item.id}`;
        activePoolKeys.push([exerciseId, block]);
        await client.query(
          `INSERT INTO pool_items (exercise_id, block, load, standing, emphasis, equipment)
           VALUES ($1, $2, $3, $4, $5, $6::jsonb)
           ON CONFLICT (exercise_id, block) DO UPDATE SET
             load = EXCLUDED.load,
             standing = EXCLUDED.standing,
             emphasis = EXCLUDED.emphasis,
             equipment = EXCLUDED.equipment`,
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

    // Remove pool items that are no longer present in content/pools.json.
    const keySet = new Set(activePoolKeys.map(([eid, b]) => `${eid}::${b}`));
    const existingPoolRes = await client.query<{ exercise_id: string; block: string }>(
      'SELECT exercise_id, block FROM pool_items'
    );
    for (const row of existingPoolRes.rows) {
      if (!keySet.has(`${row.exercise_id}::${row.block}`)) {
        await client.query(
          'DELETE FROM pool_items WHERE exercise_id = $1 AND block = $2',
          [row.exercise_id, row.block]
        );
      }
    }

    for (const setName of ['A', 'B'] as const) {
      const setPayload = {
        transitionSeconds: stretches.transitionSeconds,
        totalSeconds: stretches.totalSeconds,
        minimumActiveSeconds: stretches.minimumActiveSeconds,
        steps: stretches.sets[setName].map((step) => ({
          ...step,
          exercise_id: `${step.source}:${step.id}`,
        })),
      };
      await client.query(
        `INSERT INTO stretch_sets (id, data, updated_at)
         VALUES ($1, $2::jsonb, now())
         ON CONFLICT (id) DO UPDATE SET
           data = EXCLUDED.data,
           updated_at = now()`,
        [setName, JSON.stringify(setPayload)]
      );
    }

    await client.query(
      `INSERT INTO meditations (id, data, updated_at)
       VALUES ('default', $1::jsonb, now())
       ON CONFLICT (id) DO UPDATE SET
         data = EXCLUDED.data,
         updated_at = now()`,
      [JSON.stringify(meditations)]
    );

    await client.query('COMMIT');
  } catch (err) {
    await client.query('ROLLBACK');
    throw err;
  } finally {
    client.release();
    await pool.end();
  }

  console.log(
    `Imported ${exercisesToUpsert.length} exercises (${copiedCount} images copied to ${mediaDir}), ` +
      `${pools.legs.length + pools.core.length + pools.upper.length} pool items, 2 stretch sets, and meditations.`
  );
}

main().catch((err) => {
  console.error('import-exercises failed:', err);
  process.exit(1);
});
