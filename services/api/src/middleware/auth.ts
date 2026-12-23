import type { NextFunction, Request, RequestHandler, Response } from 'express';
import type { Queryable } from '../db.js';
import { verifyAccessToken } from '../services/tokens.js';
import type { UserRole } from '../services/users.js';

export interface AuthenticatedUser {
  id: string;
  sid: string;
  role: UserRole;
  name: string;
  email: string;
  timezone: string;
}

declare global {
  namespace Express {
    interface Request {
      user?: AuthenticatedUser;
    }
  }
}

interface SessionLookupRow {
  revoked_at: Date | null;
  expires_at: Date;
  id: string;
  name: string;
  email: string;
  role: UserRole;
  timezone: string;
}

/**
 * Verifies the Bearer JWT and checks that the underlying session (sid) is still active.
 */
export function createAuthenticateMiddleware(
  pool: Queryable,
  getJwtSecret: () => string
): RequestHandler {
  return async (req: Request, res: Response, next: NextFunction): Promise<void> => {
    const authHeader = req.get('authorization');
    if (!authHeader || !authHeader.startsWith('Bearer ')) {
      res.status(401).json({ error: 'unauthorized', message: 'Missing bearer token' });
      return;
    }

    const token = authHeader.slice('Bearer '.length).trim();
    if (!token) {
      res.status(401).json({ error: 'unauthorized', message: 'Missing bearer token' });
      return;
    }

    let claims;
    try {
      claims = verifyAccessToken(token, getJwtSecret());
    } catch {
      res.status(401).json({ error: 'unauthorized', message: 'Invalid or expired access token' });
      return;
    }

    try {
      const result = await pool.query<SessionLookupRow>(
        `SELECT rt.revoked_at, rt.expires_at, u.id, u.name, u.email, u.role, u.timezone
         FROM refresh_tokens rt
         JOIN users u ON u.id = rt.user_id
         WHERE rt.id = $1 AND rt.user_id = $2`,
        [claims.sid, claims.sub]
      );

      const row = result.rows[0];
      if (!row || row.revoked_at !== null || new Date(row.expires_at).getTime() <= Date.now()) {
        res.status(401).json({ error: 'unauthorized', message: 'Session revoked or expired' });
        return;
      }

      req.user = {
        id: row.id,
        sid: claims.sid,
        role: row.role,
        name: row.name,
        email: row.email,
        timezone: row.timezone,
      };
      next();
    } catch (err) {
      next(err);
    }
  };
}

export function requireAdmin(req: Request, res: Response, next: NextFunction): void {
  if (!req.user) {
    res.status(401).json({ error: 'unauthorized', message: 'Authentication required' });
    return;
  }
  if (req.user.role !== 'admin') {
    res.status(403).json({ error: 'forbidden', message: 'Admin role required' });
    return;
  }
  next();
}
