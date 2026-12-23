import { Router, type Request, type RequestHandler, type Response } from 'express';
import type pg from 'pg';
import { withTransaction } from '../db.js';
import { HttpError } from '../errors.js';
import { createPerMinuteRateLimiter } from '../middleware/rateLimit.js';
import { issueSessionTokens } from '../services/tokens.js';
import type { UserRole } from '../services/users.js';
import { sha256Hex, verifyPassword } from '../utils/crypto.js';
import { normalizeEmail } from '../utils/validation.js';

interface UserAuthRow {
  id: string;
  name: string;
  email: string;
  password_hash: string;
  role: UserRole;
  timezone: string;
}

interface RefreshTokenJoinRow {
  id: string;
  user_id: string;
  family_id: string;
  device_name: string;
  expires_at: Date;
  revoked_at: Date | null;
  name: string;
  email: string;
  role: UserRole;
  timezone: string;
}

interface SessionRow {
  id: string;
  device_name: string;
  created_at: Date;
  expires_at: Date;
}

export function createAuthRouter(
  pool: pg.Pool,
  authenticate: RequestHandler,
  getJwtSecret: () => string
): Router {
  const router = Router();
  const loginRateLimit = createPerMinuteRateLimiter(10);
  const refreshRateLimit = createPerMinuteRateLimiter(10);

  router.post('/login', loginRateLimit, async (req: Request, res: Response) => {
    const { email, password, device_name } = req.body as {
      email: string;
      password: string;
      device_name?: string;
    };

    const normalizedEmail = normalizeEmail(email);
    const userRes = await pool.query<UserAuthRow>(
      `SELECT id, name, email, password_hash, role, timezone
       FROM users
       WHERE email = $1`,
      [normalizedEmail]
    );

    const user = userRes.rows[0];
    if (!user || !(await verifyPassword(user.password_hash, password))) {
      throw new HttpError(401, 'invalid_credentials', 'Invalid email or password');
    }

    const authResponse = await issueSessionTokens(
      pool,
      user,
      device_name ?? 'Unknown device',
      getJwtSecret()
    );
    res.status(200).json(authResponse);
  });

  router.post('/refresh', refreshRateLimit, async (req: Request, res: Response) => {
    const { refresh_token } = req.body as { refresh_token: string };
    const tokenHash = sha256Hex(refresh_token);
    const jwtSecret = getJwtSecret();

    const result = await withTransaction(pool, async (client) => {
      const tokenRes = await client.query<RefreshTokenJoinRow>(
        `SELECT rt.id, rt.user_id, rt.family_id, rt.device_name, rt.expires_at, rt.revoked_at,
                u.name, u.email, u.role, u.timezone
         FROM refresh_tokens rt
         JOIN users u ON u.id = rt.user_id
         WHERE rt.token_hash = $1
         FOR UPDATE OF rt`,
        [tokenHash]
      );

      const row = tokenRes.rows[0];
      if (!row) {
        return { ok: false as const, code: 'invalid_token', message: 'Invalid refresh token' };
      }

      // Reuse detection: revoked token revokes the entire session family.
      if (row.revoked_at !== null) {
        await client.query(
          `UPDATE refresh_tokens
           SET revoked_at = COALESCE(revoked_at, now())
           WHERE family_id = $1`,
          [row.family_id]
        );
        return { ok: false as const, code: 'token_reused', message: 'Refresh token has been revoked' };
      }

      if (new Date(row.expires_at).getTime() <= Date.now()) {
        return { ok: false as const, code: 'token_expired', message: 'Refresh token expired' };
      }

      await client.query(
        `UPDATE refresh_tokens
         SET revoked_at = now()
         WHERE id = $1`,
        [row.id]
      );

      const authResponse = await issueSessionTokens(
        client,
        {
          id: row.user_id,
          name: row.name,
          email: row.email,
          role: row.role,
          timezone: row.timezone,
        },
        row.device_name,
        jwtSecret,
        { familyId: row.family_id }
      );

      return { ok: true as const, authResponse };
    });

    if (!result.ok) {
      throw new HttpError(401, result.code, result.message);
    }

    res.status(200).json(result.authResponse);
  });

  router.post('/logout', authenticate, async (req: Request, res: Response) => {
    const user = req.user!;
    await pool.query(
      `UPDATE refresh_tokens
       SET revoked_at = now()
       WHERE id = $1 AND user_id = $2 AND revoked_at IS NULL`,
      [user.sid, user.id]
    );
    res.status(204).end();
  });

  router.post('/device-token', authenticate, async (req: Request, res: Response) => {
    const user = req.user!;
    const { device_name } = req.body as { device_name: string };
    const authResponse = await issueSessionTokens(pool, user, device_name, getJwtSecret());
    res.status(201).json(authResponse);
  });

  router.get('/sessions', authenticate, async (req: Request, res: Response) => {
    const user = req.user!;
    const result = await pool.query<SessionRow>(
      `SELECT id, device_name, created_at, expires_at
       FROM refresh_tokens
       WHERE user_id = $1 AND revoked_at IS NULL AND expires_at > now()
       ORDER BY created_at DESC`,
      [user.id]
    );

    res.status(200).json({
      sessions: result.rows.map((row) => ({
        id: row.id,
        device_name: row.device_name,
        created_at: new Date(row.created_at).toISOString(),
        expires_at: new Date(row.expires_at).toISOString(),
        current: row.id === user.sid,
      })),
    });
  });

  router.delete('/sessions/:id', authenticate, async (req: Request, res: Response) => {
    const user = req.user!;
    const sessionId = req.params.id;
    const result = await pool.query(
      `UPDATE refresh_tokens
       SET revoked_at = now()
       WHERE id = $1 AND user_id = $2 AND revoked_at IS NULL
       RETURNING id`,
      [sessionId, user.id]
    );

    if (result.rowCount === 0) {
      throw new HttpError(404, 'not_found', 'Session not found');
    }

    res.status(204).end();
  });

  return router;
}
