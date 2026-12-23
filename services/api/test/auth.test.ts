import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { createTestSchema, seedUser, startTestServer, type TestSchemaContext } from './helpers/db.js';

interface AuthPayload {
  access_token: string;
  refresh_token: string;
  expires_in: number;
  user: {
    id: string;
    name: string;
    email: string;
    role: 'admin' | 'member';
    timezone: string;
  };
}

describe('Auth, sessions, and invites', () => {
  let db: TestSchemaContext;
  let baseUrl: string;
  let closeServer: () => Promise<void>;

  beforeAll(async () => {
    db = await createTestSchema();
    const srv = await startTestServer(db.pool);
    baseUrl = srv.baseUrl;
    closeServer = srv.close;

    await seedUser(db.pool, {
      name: 'Admin User',
      email: 'admin@example.com',
      password: 'correct-horse-battery-staple',
      role: 'admin',
      timezone: 'Europe/Madrid',
    });
  });

  afterAll(async () => {
    await closeServer();
    await db.cleanup();
  });

  it('login ok returns tokens and login bad returns 401', async () => {
    const okRes = await fetch(`${baseUrl}/v1/auth/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email: 'admin@example.com',
        password: 'correct-horse-battery-staple',
        device_name: 'iPhone',
      }),
    });
    expect(okRes.status).toBe(200);
    const body = (await okRes.json()) as AuthPayload;
    expect(body.access_token).toBeTypeOf('string');
    expect(body.refresh_token).toBeTypeOf('string');
    expect(body.expires_in).toBe(900);
    expect(body.user.email).toBe('admin@example.com');
    expect(body.user.role).toBe('admin');

    const badPassRes = await fetch(`${baseUrl}/v1/auth/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email: 'admin@example.com',
        password: 'wrong-password',
        device_name: 'iPhone',
      }),
    });
    expect(badPassRes.status).toBe(401);

    const badEmailRes = await fetch(`${baseUrl}/v1/auth/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email: 'nobody@example.com',
        password: 'correct-horse-battery-staple',
      }),
    });
    expect(badEmailRes.status).toBe(401);
  });

  it('rotates refresh tokens and revokes the whole family on reuse', async () => {
    const loginRes = await fetch(`${baseUrl}/v1/auth/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email: 'admin@example.com',
        password: 'correct-horse-battery-staple',
        device_name: 'iPhone Rotation',
      }),
    });
    const loginBody = (await loginRes.json()) as AuthPayload;

    const refreshRes = await fetch(`${baseUrl}/v1/auth/refresh`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ refresh_token: loginBody.refresh_token }),
    });
    expect(refreshRes.status).toBe(200);
    const rotatedBody = (await refreshRes.json()) as AuthPayload;
    expect(rotatedBody.refresh_token).not.toBe(loginBody.refresh_token);

    // Presenting the already-rotated (revoked) refresh token triggers reuse detection.
    const reuseRes = await fetch(`${baseUrl}/v1/auth/refresh`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ refresh_token: loginBody.refresh_token }),
    });
    expect(reuseRes.status).toBe(401);

    // The descendant token in the same family must also be revoked now.
    const descendantRefreshRes = await fetch(`${baseUrl}/v1/auth/refresh`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ refresh_token: rotatedBody.refresh_token }),
    });
    expect(descendantRefreshRes.status).toBe(401);

    const descendantAccessRes = await fetch(`${baseUrl}/v1/me/settings`, {
      headers: { Authorization: `Bearer ${rotatedBody.access_token}` },
    });
    expect(descendantAccessRes.status).toBe(401);
  });

  it('logout invalidates the current access token', async () => {
    const loginRes = await fetch(`${baseUrl}/v1/auth/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email: 'admin@example.com',
        password: 'correct-horse-battery-staple',
        device_name: 'iPhone Logout',
      }),
    });
    const loginBody = (await loginRes.json()) as AuthPayload;

    const beforeLogout = await fetch(`${baseUrl}/v1/me/settings`, {
      headers: { Authorization: `Bearer ${loginBody.access_token}` },
    });
    expect(beforeLogout.status).toBe(200);

    const logoutRes = await fetch(`${baseUrl}/v1/auth/logout`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${loginBody.access_token}` },
    });
    expect(logoutRes.status).toBe(204);

    const afterLogout = await fetch(`${baseUrl}/v1/me/settings`, {
      headers: { Authorization: `Bearer ${loginBody.access_token}` },
    });
    expect(afterLogout.status).toBe(401);
  });

  it('device-token creates an independent session and revoking it keeps the phone session', async () => {
    const phoneLoginRes = await fetch(`${baseUrl}/v1/auth/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email: 'admin@example.com',
        password: 'correct-horse-battery-staple',
        device_name: 'iPhone Primary',
      }),
    });
    const phone = (await phoneLoginRes.json()) as AuthPayload;

    const watchRes = await fetch(`${baseUrl}/v1/auth/device-token`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${phone.access_token}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ device_name: 'Apple Watch' }),
    });
    expect(watchRes.status).toBe(201);
    const watch = (await watchRes.json()) as AuthPayload;

    const sessionsRes = await fetch(`${baseUrl}/v1/auth/sessions`, {
      headers: { Authorization: `Bearer ${phone.access_token}` },
    });
    expect(sessionsRes.status).toBe(200);
    const { sessions } = (await sessionsRes.json()) as {
      sessions: Array<{ id: string; device_name: string; current: boolean }>;
    };
    const watchSession = sessions.find((s) => s.device_name === 'Apple Watch');
    expect(watchSession).toBeDefined();
    expect(watchSession!.current).toBe(false);

    const revokeRes = await fetch(`${baseUrl}/v1/auth/sessions/${watchSession!.id}`, {
      method: 'DELETE',
      headers: { Authorization: `Bearer ${phone.access_token}` },
    });
    expect(revokeRes.status).toBe(204);

    // Watch access and refresh tokens are both rejected.
    const watchAccessCheck = await fetch(`${baseUrl}/v1/me/settings`, {
      headers: { Authorization: `Bearer ${watch.access_token}` },
    });
    expect(watchAccessCheck.status).toBe(401);

    const watchRefreshCheck = await fetch(`${baseUrl}/v1/auth/refresh`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ refresh_token: watch.refresh_token }),
    });
    expect(watchRefreshCheck.status).toBe(401);

    // Phone session remains active.
    const phoneCheck = await fetch(`${baseUrl}/v1/me/settings`, {
      headers: { Authorization: `Bearer ${phone.access_token}` },
    });
    expect(phoneCheck.status).toBe(200);
  });

  it('invite flow enforces admin-only creation, password length, and single-use codes', async () => {
    const adminLoginRes = await fetch(`${baseUrl}/v1/auth/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email: 'admin@example.com',
        password: 'correct-horse-battery-staple',
        device_name: 'Admin Mac',
      }),
    });
    expect(adminLoginRes.status).toBe(200);
    const admin = (await adminLoginRes.json()) as AuthPayload;

    const inviteRes = await fetch(`${baseUrl}/v1/invites`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${admin.access_token}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ email: 'family@example.com', role: 'member' }),
    });
    expect(inviteRes.status).toBe(201);
    const invite = (await inviteRes.json()) as {
      code: string;
      email: string;
      role: string;
      expires_at: string;
    };
    expect(invite.code).toMatch(/^[A-Z2-7]{26}$/);

    // Short password rejected by OpenAPI validator (< 10 chars).
    const shortPwRes = await fetch(`${baseUrl}/v1/invites/${invite.code}/accept`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        name: 'Family Member',
        password: 'shortpw9',
        device_name: 'iPhone',
        timezone: 'Europe/Berlin',
      }),
    });
    expect(shortPwRes.status).toBe(400);

    const acceptRes = await fetch(`${baseUrl}/v1/invites/${invite.code}/accept`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        name: 'Family Member',
        password: 'member-strong-password',
        device_name: 'Family iPhone',
        timezone: 'Europe/Berlin',
      }),
    });
    expect(acceptRes.status).toBe(201);
    const member = (await acceptRes.json()) as AuthPayload;
    expect(member.user.email).toBe('family@example.com');
    expect(member.user.role).toBe('member');
    expect(member.user.timezone).toBe('Europe/Berlin');

    // Reusing the same invite code fails with 404.
    const reuseRes = await fetch(`${baseUrl}/v1/invites/${invite.code}/accept`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        name: 'Intruder',
        password: 'another-strong-password',
        device_name: 'Intruder Phone',
        timezone: 'UTC',
      }),
    });
    expect(reuseRes.status).toBe(404);

    // Non-admin member cannot create invites.
    const forbiddenRes = await fetch(`${baseUrl}/v1/invites`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${member.access_token}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ email: 'other@example.com' }),
    });
    expect(forbiddenRes.status).toBe(403);
  });
});
