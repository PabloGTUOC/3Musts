import fs from 'node:fs/promises';
import path from 'node:path';
import { Router, type Request, type RequestHandler, type Response } from 'express';
import { HttpError } from '../errors.js';

const CONTENT_TYPES: Record<string, string> = {
  '.webp': 'image/webp',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.png': 'image/png',
  '.gif': 'image/gif',
  '.svg': 'image/svg+xml',
};

export function createMediaRouter(
  authenticate: RequestHandler,
  getMediaDir: () => string
): Router {
  const router = Router();
  router.use(authenticate);

  router.get(['/', ''], () => {
    throw new HttpError(404, 'not_found', 'Media not found');
  });

  router.get('/*path', async (req: Request, res: Response) => {
    const rawParam = (req.params as { path?: string | string[] }).path;
    const relPath = Array.isArray(rawParam) ? rawParam.join('/') : String(rawParam ?? '');

    if (!relPath || relPath.includes('\0') || relPath.includes('\\')) {
      throw new HttpError(400, 'invalid_path', 'Invalid media path');
    }

    const segments = relPath.split('/');
    if (segments.some((seg) => seg === '' || seg === '.' || seg === '..')) {
      throw new HttpError(400, 'invalid_path', 'Invalid media path');
    }

    const rootDir = path.resolve(getMediaDir());
    const resolvedPath = path.resolve(rootDir, relPath);
    if (resolvedPath !== rootDir && !resolvedPath.startsWith(rootDir + path.sep)) {
      throw new HttpError(400, 'invalid_path', 'Invalid media path');
    }
    if (resolvedPath === rootDir) {
      throw new HttpError(400, 'invalid_path', 'Invalid media path');
    }

    let data: Buffer;
    try {
      const stat = await fs.stat(resolvedPath);
      if (!stat.isFile()) {
        throw new HttpError(404, 'not_found', 'Media not found');
      }
      data = await fs.readFile(resolvedPath);
    } catch (err) {
      if (err instanceof HttpError) {
        throw err;
      }
      throw new HttpError(404, 'not_found', 'Media not found');
    }

    const ext = path.extname(resolvedPath).toLowerCase();
    const contentType = CONTENT_TYPES[ext] ?? 'application/octet-stream';

    res.setHeader('Content-Type', contentType);
    res.setHeader('Cache-Control', 'private, max-age=31536000, immutable');
    res.status(200).send(data);
  });

  return router;
}
