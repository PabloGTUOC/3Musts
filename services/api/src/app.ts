import path from 'node:path';
import express, { type NextFunction, type Request, type Response } from 'express';
import * as OpenApiValidator from 'express-openapi-validator';
import type pg from 'pg';

export interface AppOptions {
  pool: Pick<pg.Pool, 'query'>;
  openApiPath?: string;
}

/**
 * Builds the Express application with OpenAPI request validation and /healthz.
 */
export function createApp({ pool, openApiPath }: AppOptions): express.Express {
  const app = express();
  const apiSpec = openApiPath ?? path.resolve(import.meta.dirname, '../../../openapi.yaml');

  app.use(express.json());

  app.get('/healthz', async (_req: Request, res: Response) => {
    try {
      await pool.query('SELECT 1');
      res.status(200).json({ status: 'ok', db: 'ok' });
    } catch {
      res.status(503).json({ status: 'error', db: 'error' });
    }
  });

  app.use(
    OpenApiValidator.middleware({
      apiSpec,
      validateRequests: true,
      validateResponses: false,
      validateSecurity: false,
      ignorePaths: /^\/healthz$/,
    })
  );

  // Stub all remaining endpoints defined in openapi.yaml until later milestones.
  app.use((_req: Request, res: Response) => {
    res.status(501).json({ error: 'not_implemented' });
  });

  app.use((err: unknown, _req: Request, res: Response, _next: NextFunction) => {
    const status =
      typeof err === 'object' && err !== null && 'status' in err && typeof err.status === 'number'
        ? err.status
        : 500;
    const message =
      typeof err === 'object' && err !== null && 'message' in err && typeof err.message === 'string'
        ? err.message
        : 'Internal server error';
    res.status(status).json({ error: status === 500 ? 'internal_error' : 'validation_error', message });
  });

  return app;
}
