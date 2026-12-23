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

const INVITE_TTL_DAYS = 7;

interface InviteRow {
  id: string;
  email: string;
  role: UserRole;
}

export function createInvitesRouter(
  pool: pg.Pool,
  authenticate: RequestHandler,
  getJwtSecret: () => string
): Router {
  const router = Router();
  const createInviteRateLimit = createPerMinuteRateLimiter(5);
  const acceptInviteRateLimit = createPerMinuteRateLimiter(5);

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

      res.status(201).json({
        code,
        email: normalizedEmail,
        role,
        expires_at: expiresAt.toISOString(),
      });
    }
  );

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
