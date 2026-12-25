import { Router, type Request, type RequestHandler, type Response } from 'express';
import type pg from 'pg';
import { withTransaction } from '../db.js';
import { HttpError } from '../errors.js';
import { requireAdmin } from '../middleware/auth.js';
import { createPerMinuteRateLimiter } from '../middleware/rateLimit.js';
import { issueSessionTokens } from '../services/tokens.js';
import { createUserWithDefaults, type UserRole } from '../services/users.js';
import { generateInviteCode, hashPassword } from '../utils/crypto.js';
import { isValidTimeZone, normalizeEmail } from '../utils/validation.js';
import { getPublicBaseUrl, getTestflightUrl } from './publicWeb.js';

const INVITE_TTL_DAYS = 7;

interface InviteRow {
  id: string;
  email: string;
  role: UserRole;
}

interface InviteListRow {
  code: string;
  email: string;
  role: UserRole;
  created_at: Date;
  expires_at: Date;
  accepted_at: Date | null;
}

interface InviteLookupRow {
  email: string;
  expires_at: Date;
}

export function createInvitesRouter(
  pool: pg.Pool,
  authenticate: RequestHandler,
  getJwtSecret: () => string
): Router {
  const router = Router();
  const createInviteRateLimit = createPerMinuteRateLimiter(5);
  const lookupInviteRateLimit = createPerMinuteRateLimiter(5);
  const acceptInviteRateLimit = createPerMinuteRateLimiter(5);

  router.get('/', authenticate, requireAdmin, async (req: Request, res: Response) => {
    const result = await pool.query<InviteListRow>(
      `SELECT code, email, role, created_at, expires_at, accepted_at
       FROM invites
       WHERE created_by = $1
       ORDER BY created_at DESC
       LIMIT 50`,
      [req.user!.id]
    );

    const baseUrl = getPublicBaseUrl(req);
    const testflightUrl = getTestflightUrl();

    res.status(200).json({
      invites: result.rows.map((row) => ({
        code: row.code,
        email: row.email,
        role: row.role,
        created_at: new Date(row.created_at).toISOString(),
        expires_at: new Date(row.expires_at).toISOString(),
        accepted_at: row.accepted_at ? new Date(row.accepted_at).toISOString() : null,
        url: `${baseUrl}/invite/${encodeURIComponent(row.code)}`,
      })),
      ...(testflightUrl ? { testflight_url: testflightUrl } : {}),
    });
  });

  router.post(
    '/',
    createInviteRateLimit,
    authenticate,
    requireAdmin,
    async (req: Request, res: Response) => {
      const { email, role = 'member' } = req.body as {
        email: string;
        role?: UserRole;
      };
      const normalizedEmail = normalizeEmail(email);

      const existing = await pool.query(
        'SELECT id FROM users WHERE email = $1',
        [normalizedEmail]
      );
      if (existing.rowCount && existing.rowCount > 0) {
        throw new HttpError(409, 'email_exists', 'User with this email already exists');
      }

      const code = generateInviteCode();
      const expiresAt = new Date(Date.now() + INVITE_TTL_DAYS * 24 * 60 * 60 * 1000);

      await pool.query(
        `INSERT INTO invites (code, email, role, created_by, expires_at)
         VALUES ($1, $2, $3, $4, $5)`,
        [code, normalizedEmail, role, req.user!.id, expiresAt]
      );

      const baseUrl = getPublicBaseUrl(req);
      const testflightUrl = getTestflightUrl();

      res.status(201).json({
        code,
        email: normalizedEmail,
        role,
        expires_at: expiresAt.toISOString(),
        url: `${baseUrl}/invite/${encodeURIComponent(code)}`,
        ...(testflightUrl ? { testflight_url: testflightUrl } : {}),
      });
    }
  );

  router.get('/:code', lookupInviteRateLimit, async (req: Request, res: Response) => {
    const code = String(req.params.code);
    const result = await pool.query<InviteLookupRow>(
      `SELECT email, expires_at
       FROM invites
       WHERE code = $1 AND accepted_at IS NULL AND expires_at > now()`,
      [code]
    );

    const invite = result.rows[0];
    if (!invite) {
      throw new HttpError(404, 'not_found', 'Invite not found');
    }

    res.status(200).json({
      email: invite.email,
      expires_at: new Date(invite.expires_at).toISOString(),
    });
  });

  router.delete('/:code', authenticate, requireAdmin, async (req: Request, res: Response) => {
    const code = String(req.params.code);
    const result = await pool.query(
      `DELETE FROM invites
       WHERE code = $1 AND accepted_at IS NULL
       RETURNING id`,
      [code]
    );

    if (result.rowCount === 0) {
      throw new HttpError(404, 'not_found', 'Invite not found');
    }

    res.status(204).end();
  });

  router.post('/:code/accept', acceptInviteRateLimit, async (req: Request, res: Response) => {
    const code = String(req.params.code);
    const { name, password, device_name, timezone } = req.body as {
      name: string;
      password: string;
      device_name?: string;
      timezone: string;
    };

    if (password.length < 10) {
      throw new HttpError(400, 'validation_error', 'Password must be at least 10 characters');
    }

    if (!isValidTimeZone(timezone)) {
      throw new HttpError(400, 'validation_error', 'Invalid IANA timezone');
    }

    if (!name.trim()) {
      throw new HttpError(400, 'validation_error', 'Name must not be empty');
    }

    const passwordHash = await hashPassword(password);
    const jwtSecret = getJwtSecret();

    const authResponse = await withTransaction(pool, async (client) => {
      const inviteRes = await client.query<InviteRow>(
        `UPDATE invites
         SET accepted_at = now()
         WHERE code = $1 AND accepted_at IS NULL AND expires_at > now()
         RETURNING id, email, role`,
        [code]
      );

      const invite = inviteRes.rows[0];
      if (!invite) {
        throw new HttpError(404, 'invite_invalid', 'Invite not found, expired, or already used');
      }

      const user = await createUserWithDefaults(client, {
        name,
        email: invite.email,
        passwordHash,
        role: invite.role,
        timezone,
      });

      return issueSessionTokens(client, user, device_name ?? 'Unknown device', jwtSecret);
    });

    res.status(201).json(authResponse);
  });

  return router;
}
