import crypto from 'node:crypto';
import jwt from 'jsonwebtoken';
import type { Queryable } from '../db.js';
import { generateRefreshToken, sha256Hex } from '../utils/crypto.js';
import type { UserRecord, UserRole } from './users.js';

export const ACCESS_TOKEN_TTL_SECONDS = 15 * 60;
export const REFRESH_TOKEN_TTL_DAYS = 60;

export interface AccessTokenClaims {
  sub: string;
  sid: string;
  role: UserRole;
}

export interface AuthResponse {
  access_token: string;
  refresh_token: string;
  expires_in: number;
  user: UserRecord;
}

export function signAccessToken(
  user: { id: string; role: UserRole },
  sid: string,
  jwtSecret: string
): string {
  return jwt.sign(
    { sub: user.id, sid, role: user.role },
    jwtSecret,
    { algorithm: 'HS256', expiresIn: ACCESS_TOKEN_TTL_SECONDS }
  );
}

export function verifyAccessToken(token: string, jwtSecret: string): AccessTokenClaims {
  const decoded = jwt.verify(token, jwtSecret, { algorithms: ['HS256'] });
  if (
    typeof decoded !== 'object' ||
    decoded === null ||
    typeof decoded.sub !== 'string' ||
    typeof decoded.sid !== 'string' ||
    (decoded.role !== 'admin' && decoded.role !== 'member')
  ) {
    throw new Error('Invalid access token claims');
  }
  return {
    sub: decoded.sub,
    sid: decoded.sid,
    role: decoded.role,
  };
}

/**
 * Persists a new refresh_tokens row and issues a matching access + refresh token pair.
 */
export async function issueSessionTokens(
  db: Queryable,
  user: UserRecord,
  deviceName: string,
  jwtSecret: string,
  options?: { familyId?: string }
): Promise<AuthResponse> {
  const sid = crypto.randomUUID();
  const familyId = options?.familyId ?? crypto.randomUUID();
  const refreshToken = generateRefreshToken();
  const tokenHash = sha256Hex(refreshToken);
  const expiresAt = new Date(Date.now() + REFRESH_TOKEN_TTL_DAYS * 24 * 60 * 60 * 1000);
  const cleanDevice = deviceName.trim() || 'Unknown device';

  await db.query(
    `INSERT INTO refresh_tokens (id, user_id, family_id, device_name, token_hash, expires_at)
     VALUES ($1, $2, $3, $4, $5, $6)`,
    [sid, user.id, familyId, cleanDevice, tokenHash, expiresAt]
  );

  const accessToken = signAccessToken(user, sid, jwtSecret);

  return {
    access_token: accessToken,
    refresh_token: refreshToken,
    expires_in: ACCESS_TOKEN_TTL_SECONDS,
    user: {
      id: user.id,
      name: user.name,
      email: user.email,
      role: user.role,
      timezone: user.timezone,
    },
  };
}
