import { Router, type Request, type RequestHandler, type Response } from 'express';
import type pg from 'pg';
import { sha256Hex } from '../utils/crypto.js';

interface ExerciseImage {
  role: 'start' | 'peak' | 'other';
  path: string;
}

interface ExerciseMuscles {
  primary: string[];
  secondary: string[];
}

interface ExerciseCatalogueRow {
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
  block: 'legs' | 'core' | 'upper' | null;
  load: 'H' | 'M' | 'L' | null;
  standing: boolean | null;
  emphasis: 'core' | 'back' | null;
  equipment: string[] | null;
}

interface StretchSetRow {
  id: string;
  data: unknown;
}

interface MeditationRow {
  data: unknown;
}

function matchesIfNoneMatch(headerValue: string | undefined, etag: string): boolean {
  if (!headerValue) {
    return false;
  }
  const trimmed = headerValue.trim();
  if (trimmed === '*') {
    return true;
  }
  const unquoted = etag.slice(1, -1);
  return trimmed
    .split(',')
    .map((part) => part.trim())
    .some((candidate) => candidate === etag || candidate === unquoted);
}

export function createCatalogueRouter(pool: pg.Pool, authenticate: RequestHandler): Router {
  const router = Router();

  router.get('/', authenticate, async (req: Request, res: Response) => {
    const [exerciseRes, stretchRes, meditationRes] = await Promise.all([
      pool.query<ExerciseCatalogueRow>(
        `SELECT e.id, e.source, e.names, e.description, e.instructions, e.tips,
                e.muscles, e.difficulty, e.images, e.is_unilateral,
                p.block, p.load, p.standing, p.emphasis, p.equipment
         FROM exercises e
         LEFT JOIN pool_items p ON p.exercise_id = e.id
         ORDER BY e.id ASC`
      ),
      pool.query<StretchSetRow>(
        `SELECT id, data
         FROM stretch_sets
         ORDER BY id ASC`
      ),
      pool.query<MeditationRow>(
        `SELECT data
         FROM meditations
         WHERE id = 'default'`
      ),
    ]);

    const exercises = exerciseRes.rows.map((row) => {
      const base: Record<string, unknown> = {
        id: row.id,
        source: row.source,
        names: row.names,
        description: row.description ?? {},
        instructions: row.instructions,
        tips: row.tips ?? {},
        muscles: row.muscles ?? { primary: [], secondary: [] },
        difficulty: row.difficulty ?? null,
        images: row.images ?? [],
        is_unilateral: row.is_unilateral,
      };
      if (row.block !== null) {
        base.block = row.block;
        base.load = row.load;
        base.standing = row.standing;
        base.emphasis = row.emphasis;
        base.equipment = row.equipment ?? [];
      }
      return base;
    });

    const stretch_sets: Record<string, unknown> = {};
    for (const row of stretchRes.rows) {
      stretch_sets[row.id] = row.data;
    }

    const meditations = meditationRes.rows[0]?.data ?? {};
    const body = JSON.stringify({ exercises, stretch_sets, meditations });
    const etag = `"${sha256Hex(body)}"`;

    res.setHeader('ETag', etag);
    if (matchesIfNoneMatch(req.get('if-none-match'), etag)) {
      res.status(304).end();
      return;
    }

    res.status(200).type('application/json').send(body);
  });

  return router;
}
