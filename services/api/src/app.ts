import path from 'node:path';
import express, { type NextFunction, type Request, type Response } from 'express';
import * as OpenApiValidator from 'express-openapi-validator';
import type pg from 'pg';
import { HttpError } from './errors.js';
import { createAuthenticateMiddleware } from './middleware/auth.js';
import { createAuthRouter } from './routes/auth.js';
import { createCatalogueRouter } from './routes/catalogue.js';
import { createExportRouter } from './routes/export.js';
import { createInvitesRouter } from './routes/invites.js';
import { createMediaRouter } from './routes/media.js';
import { createPlansRouter } from './routes/plans.js';
import { createProfileRouter } from './routes/profile.js';
import { createPublicWebRouter } from './routes/publicWeb.js';
import { createStatsRouter } from './routes/stats.js';
import { createSyncRouter } from './routes/sync.js';

export interface AppOptions {
  pool: pg.Pool;
  openApiPath?: string;
  jwtSecret?: string;
  mediaDir?: string;
}

function errorCodeForStatus(status: number): string {
  switch (status) {
    case 400:
      return 'validation_error';
    case 401:
      return 'unauthorized';
    case 403:
      return 'forbidden';
    case 404:
      return 'not_found';
    case 405:
      return 'method_not_allowed';
    case 415:
      return 'unsupported_media_type';
    default:
      return status >= 500 ? 'internal_error' : 'validation_error';
  }
}

/**
 * Builds the Express application with OpenAPI request validation and M1a routes.
 */
export function createApp({
  pool,
  openApiPath,
  jwtSecret,
  mediaDir,
}: AppOptions): express.Express {
  const app = express();
  const apiSpec = openApiPath ?? path.resolve(import.meta.dirname, '../../../openapi.yaml');

  const getJwtSecret = (): string => {
    const secret = jwtSecret ?? process.env.JWT_SECRET;
    if (!secret) {
      throw new Error('JWT_SECRET environment variable is required');
    }
    return secret;
  };

  const getMediaDir = (): string => mediaDir ?? process.env.MEDIA_DIR ?? '/data/media';

  app.set('trust proxy', 'loopback, linklocal, uniquelocal');
  app.set('etag', false);
  app.use(express.json());

  app.get('/healthz', async (_req: Request, res: Response) => {
    try {
      await pool.query('SELECT 1');
      res.status(200).json({ status: 'ok', db: 'ok' });
    } catch {
      res.status(503).json({ status: 'error', db: 'error' });
    }
  });

  app.use(createPublicWebRouter());

  app.use(
    OpenApiValidator.middleware({
      apiSpec,
      validateRequests: true,
      validateResponses: false,
      validateSecurity: false,
      ignorePaths: /^\/(?:healthz$|v1\/media(?:\/|$))/,
    })
  );

  const authenticate = createAuthenticateMiddleware(pool, getJwtSecret);

  app.use('/v1/auth', createAuthRouter(pool, authenticate, getJwtSecret));
  app.use('/v1/invites', createInvitesRouter(pool, authenticate, getJwtSecret));
  app.use('/v1/me', createProfileRouter(pool, authenticate));
  app.use('/v1/catalogue', createCatalogueRouter(pool, authenticate));
  app.use('/v1/media', createMediaRouter(authenticate, getMediaDir));
  app.use('/v1/plans', createPlansRouter(pool, authenticate));
  app.use('/v1/sync', createSyncRouter(pool, authenticate));
  app.use('/v1/stats', createStatsRouter(pool, authenticate));
  app.use('/v1/export', createExportRouter(pool, authenticate));

  // Stub remaining M5 dashboard endpoints defined in openapi.yaml.
  app.use('/v1', (_req: Request, res: Response) => {
    res.status(501).json({ error: 'not_implemented' });
  });

  app.use((_req: Request, res: Response) => {
    res.status(404).json({ error: 'not_found', message: 'Not found' });
  });

  app.use((err: unknown, _req: Request, res: Response, _next: NextFunction) => {
    if (err instanceof HttpError) {
      res.status(err.status).json({ error: err.code, message: err.message });
      return;
    }

    const status =
      typeof err === 'object' && err !== null && 'status' in err && typeof err.status === 'number'
        ? err.status
        : 500;
    const message =
      status >= 500
        ? 'Internal server error'
        : typeof err === 'object' && err !== null && 'message' in err && typeof err.message === 'string'
          ? err.message
          : 'Request error';

    if (status >= 500) {
      console.error('Unhandled API error:', err);
    }

    res.status(status).json({ error: errorCodeForStatus(status), message });
  });

  return app;
}
