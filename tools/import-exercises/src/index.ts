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

type ImageRole = 'start' | 'peak' | 'other';

interface ExerciseImage {
  role: ImageRole;
  path: string;
}

interface ExerciseMuscles {
  primary: string[];
  secondary: string[];
}

interface PoolEntry {
  id: string;
  source: 'repdb' | 'fedb';
  load: 'H' | 'M' | 'L';
  standing: boolean;
  unilateral?: boolean;
  emphasis?: 'core' | 'back';
  equipment: string[];
}

interface ExerciseOverride {
  names?: Record<string, string>;
  description?: Record<string, string>;
  instructions?: Record<string, string[]>;
  tips?: Record<string, string[]>;
}

interface PoolsFile {
  legs: PoolEntry[];
  core: PoolEntry[];
  upper: PoolEntry[];
  overrides?: Record<string, ExerciseOverride>;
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
  difficulty?: string;
  names: Record<string, string>;
  description?: Record<string, string>;
  instructions: Record<string, string[]>;
  tips?: Record<string, string[]>;
  muscles?: ExerciseMuscles;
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
  description_en?: string;
  description_de?: string;
  description_es?: string;
  instructions_en?: string[];
  instructions_de?: string[];
  instructions_es?: string[];
  tips_en?: string[];
  tips_de?: string[];
  tips_es?: string[];
  primary_muscles?: string[];
  secondary_muscles?: string[];
  difficulty?: string;
  is_unilateral?: boolean;
  images?: {
    flat?: Record<string, string>;
  };
}

interface FedbExercise {
  id: string;
  name: string;
  level?: string;
  primaryMuscles?: string[];
  secondaryMuscles?: string[];
  instructions?: string[];
  images?: string[];
}

interface NormalizedExercise {
  id: string;
  source: 'repdb' | 'fedb' | 'custom';
  names: Record<string, string>;
  description: Record<string, string>;
  instructions: Record<string, string[]>;
  tips: Record<string, string[]>;
  muscles: ExerciseMuscles;
  difficulty: string | null;
  images: ExerciseImage[];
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

function buildLocalizedText(
  en?: string,
  de?: string,
  es?: string
): Record<string, string> {
  const out: Record<string, string> = {};
  if (en && en.trim()) out.en = en.trim();
  if (de && de.trim()) out.de = de.trim();
  if (es && es.trim()) out.es = es.trim();
  return out;
}

function buildLocalizedList(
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

function roleForRepDbVariant(variant: string): ImageRole {
  if (variant === 'start') return 'start';
  if (variant === 'peak') return 'peak';
  return 'other';
}

function orderedRepDbVariants(flat: Record<string, string>): Array<[string, string]> {
  const entries = Object.entries(flat);
  const rank = (key: string): number => {
    if (key === 'start') return 0;
    if (key === 'peak') return 1;
    return 2;
  };
  return entries.sort(([a], [b]) => {
    const diff = rank(a) - rank(b);
    return diff !== 0 ? diff : a.localeCompare(b);
  });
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
      const images: ExerciseImage[] = [];

      for (const [variant, relPath] of orderedRepDbVariants(flatImages)) {
        const srcPath = path.join(repdbDir, relPath);
        if (!(await exists(srcPath))) {
          throw new Error(`Missing image file for ${prefixedId}: ${srcPath}`);
        }
        const ext = path.extname(relPath) || '.webp';
        const destRel = path.posix.join('repdb', ref.rawId, `${variant}${ext}`);
        imageCopies.push({ src: srcPath, destRel });
        images.push({ role: roleForRepDbVariant(variant), path: destRel });
      }

      exercisesToUpsert.push({
        id: prefixedId,
        source: 'repdb',
        names: buildLocalizedText(found.name_en, found.name_de, found.name_es),
        description: buildLocalizedText(
          found.description_en,
          found.description_de,
          found.description_es
        ),
        instructions: buildLocalizedList(
          found.instructions_en,
          found.instructions_de,
          found.instructions_es
        ),
        tips: buildLocalizedList(found.tips_en, found.tips_de, found.tips_es),
        muscles: {
          primary: found.primary_muscles ?? [],
          secondary: found.secondary_muscles ?? [],
        },
        difficulty: found.difficulty ?? null,
        images,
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
      const images: ExerciseImage[] = [];
      for (const [index, relPath] of (found.images ?? []).entries()) {
        const srcPath = path.join(fedbDir, 'exercises', relPath);
        if (!(await exists(srcPath))) {
          throw new Error(`Missing image file for ${prefixedId}: ${srcPath}`);
        }
        const filename = path.basename(relPath);
        const destRel = path.posix.join('fedb', ref.rawId, filename);
        const role: ImageRole = index === 0 ? 'start' : index === 1 ? 'peak' : 'other';
        imageCopies.push({ src: srcPath, destRel });
        images.push({ role, path: destRel });
      }

      exercisesToUpsert.push({
        id: prefixedId,
        source: 'fedb',
        names: buildLocalizedText(found.name),
        description: {},
        instructions: buildLocalizedList(found.instructions),
        tips: {},
        muscles: {
          primary: found.primaryMuscles ?? [],
          secondary: found.secondaryMuscles ?? [],
        },
        difficulty: found.level ?? null,
        images,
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
      description: custom.description ?? {},
      instructions: custom.instructions,
      tips: custom.tips ?? {},
      muscles: custom.muscles ?? { primary: [], secondary: [] },
      difficulty: custom.difficulty ?? null,
      images: [],
      is_unilateral: Boolean(custom.is_unilateral),
      imageCopies: [],
    });
  }

  const overrides = pools.overrides ?? {};
  for (const ex of exercisesToUpsert) {
    const override = overrides[ex.id];
    if (!override) continue;
    if (override.names) {
      ex.names = { ...ex.names, ...override.names };
    }
    if (override.description) {
      ex.description = { ...ex.description, ...override.description };
    }
    if (override.instructions) {
      ex.instructions = { ...ex.instructions, ...override.instructions };
    }
    if (override.tips) {
      ex.tips = { ...ex.tips, ...override.tips };
    }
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
        `INSERT INTO exercises (
           id, source, names, description, instructions, tips, muscles, difficulty, images, is_unilateral
         )
         VALUES ($1, $2, $3::jsonb, $4::jsonb, $5::jsonb, $6::jsonb, $7::jsonb, $8, $9::jsonb, $10)
         ON CONFLICT (id) DO UPDATE SET
           source = EXCLUDED.source,
           names = EXCLUDED.names,
           description = EXCLUDED.description,
           instructions = EXCLUDED.instructions,
           tips = EXCLUDED.tips,
           muscles = EXCLUDED.muscles,
           difficulty = EXCLUDED.difficulty,
           images = EXCLUDED.images,
           is_unilateral = EXCLUDED.is_unilateral`,
        [
          ex.id,
          ex.source,
          JSON.stringify(ex.names),
          JSON.stringify(ex.description),
          JSON.stringify(ex.instructions),
          JSON.stringify(ex.tips),
          JSON.stringify(ex.muscles),
          ex.difficulty,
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
