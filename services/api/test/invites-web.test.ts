import { afterAll, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { createTestSchema, seedUser, startTestServer, type TestSchemaContext } from './helpers/db.js';

interface AuthPayload {
  access_token: string;
  user: { id: string; email: string; role: 'admin' | 'member' };
}

describe('M6 invites API and public web routes', () => {
  let db: TestSchemaContext;
  let baseUrl: string;
  let closeServer: () => Promise<void>;
  let adminToken: string;
  let secondAdminToken: string;
  let memberToken: string;

  const originalPublicUrl = process.env.PUBLIC_URL;
  const originalTestflightUrl = process.env.TESTFLIGHT_URL;

  beforeAll(async () => {
    db = await createTestSchema();
    const srv = await startTestServer(db.pool);
    baseUrl = srv.baseUrl;
    closeServer = srv.close;

    await seedUser(db.pool, {
      name: 'Admin One',
      email: 'admin1@example.com',
      password: 'admin1-strong-password',
      role: 'admin',
      timezone: 'Europe/Madrid',
    });
    await seedUser(db.pool, {
      name: 'Admin Two',
      email: 'admin2@example.com',
      password: 'admin2-strong-password',
      role: 'admin',
      timezone: 'Europe/Madrid',
    });
    await seedUser(db.pool, {
      name: 'Member One',
      email: 'member1@example.com',
      password: 'member1-strong-password',
      role: 'member',
      timezone: 'Europe/Madrid',
    });

    const login = async (email: string, password: string): Promise<string> => {
      const res = await fetch(`${baseUrl}/v1/auth/login`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ email, password, device_name: 'Test' }),
      });
      const body = (await res.json()) as AuthPayload;
      return body.access_token;
    };

    adminToken = await login('admin1@example.com', 'admin1-strong-password');
    secondAdminToken = await login('admin2@example.com', 'admin2-strong-password');
    memberToken = await login('member1@example.com', 'member1-strong-password');
  });

  beforeEach(() => {
    process.env.PUBLIC_URL = 'https://3musts.opinasdeque.es';
    delete process.env.TESTFLIGHT_URL;
  });

  afterAll(async () => {
    if (originalPublicUrl === undefined) {
      delete process.env.PUBLIC_URL;
    } else {
      process.env.PUBLIC_URL = originalPublicUrl;
    }
    if (originalTestflightUrl === undefined) {
      delete process.env.TESTFLIGHT_URL;
    } else {
      process.env.TESTFLIGHT_URL = originalTestflightUrl;
    }
    await closeServer();
    await db.cleanup();
  });

  it('lists my pending and accepted invites newest first (admin only) and includes create url', async () => {
    process.env.TESTFLIGHT_URL = 'https://testflight.apple.com/join/ExampleCode';

    const create1 = await fetch(`${baseUrl}/v1/invites`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${adminToken}`,
        'Content-Type': 'application/json',
        'CF-Connecting-IP': '198.51.100.1',
      },
      body: JSON.stringify({ email: 'first@example.com' }),
    });
    expect(create1.status).toBe(201);
    const inv1 = (await create1.json()) as {
      code: string;
      email: string;
      url: string;
      testflight_url?: string;
    };
    expect(inv1.url).toBe(`https://3musts.opinasdeque.es/invite/${inv1.code}`);
    expect(inv1.testflight_url).toBe('https://testflight.apple.com/join/ExampleCode');

    // Accept the first invite
    const accept1 = await fetch(`${baseUrl}/v1/invites/${inv1.code}/accept`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        name: 'First Friend',
        password: 'friend-strong-password',
        timezone: 'Europe/Berlin',
      }),
    });
    expect(accept1.status).toBe(201);

    // Create a second invite by admin1, and one by admin2
    const create2 = await fetch(`${baseUrl}/v1/invites`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${adminToken}`,
        'Content-Type': 'application/json',
        'CF-Connecting-IP': '198.51.100.1',
      },
      body: JSON.stringify({ email: 'second@example.com' }),
    });
    expect(create2.status).toBe(201);
    const inv2 = (await create2.json()) as { code: string };

    const createOther = await fetch(`${baseUrl}/v1/invites`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${secondAdminToken}`,
        'Content-Type': 'application/json',
        'CF-Connecting-IP': '198.51.100.1',
      },
      body: JSON.stringify({ email: 'otheradmin@example.com' }),
    });
    expect(createOther.status).toBe(201);

    const listRes = await fetch(`${baseUrl}/v1/invites`, {
      headers: { Authorization: `Bearer ${adminToken}` },
    });
    expect(listRes.status).toBe(200);
    const listBody = (await listRes.json()) as {
      invites: Array<{
        code: string;
        email: string;
        role: string;
        created_at: string;
        expires_at: string;
        accepted_at: string | null;
        url: string;
      }>;
      testflight_url?: string;
    };

    expect(listBody.testflight_url).toBe('https://testflight.apple.com/join/ExampleCode');
    expect(listBody.invites.map((i) => i.code)).toEqual([inv2.code, inv1.code]);
    expect(listBody.invites[0].accepted_at).toBeNull();
    expect(listBody.invites[1].accepted_at).toBeTypeOf('string');
    expect(listBody.invites.some((i) => i.email === 'otheradmin@example.com')).toBe(false);

    // Member cannot list or revoke invites
    const memberList = await fetch(`${baseUrl}/v1/invites`, {
      headers: { Authorization: `Bearer ${memberToken}` },
    });
    expect(memberList.status).toBe(403);

    const memberDelete = await fetch(`${baseUrl}/v1/invites/${inv2.code}`, {
      method: 'DELETE',
      headers: { Authorization: `Bearer ${memberToken}` },
    });
    expect(memberDelete.status).toBe(403);
  });

  it('revokes pending invites and rejects unknown or already-accepted invites with 404', async () => {
    const createRes = await fetch(`${baseUrl}/v1/invites`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${adminToken}`,
        'Content-Type': 'application/json',
        'CF-Connecting-IP': '198.51.100.2',
      },
      body: JSON.stringify({ email: 'revokeme@example.com' }),
    });
    expect(createRes.status).toBe(201);
    const { code } = (await createRes.json()) as { code: string };

    const delOk = await fetch(`${baseUrl}/v1/invites/${code}`, {
      method: 'DELETE',
      headers: { Authorization: `Bearer ${adminToken}` },
    });
    expect(delOk.status).toBe(204);

    // Deleting again returns 404
    const delAgain = await fetch(`${baseUrl}/v1/invites/${code}`, {
      method: 'DELETE',
      headers: { Authorization: `Bearer ${adminToken}` },
    });
    expect(delAgain.status).toBe(404);

    // Unknown code returns 404
    const delUnknown = await fetch(`${baseUrl}/v1/invites/UNKNOWNINVITECODE123456`, {
      method: 'DELETE',
      headers: { Authorization: `Bearer ${adminToken}` },
    });
    expect(delUnknown.status).toBe(404);

    // Already accepted invite returns 404 on DELETE
    const createAcc = await fetch(`${baseUrl}/v1/invites`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${adminToken}`,
        'Content-Type': 'application/json',
        'CF-Connecting-IP': '198.51.100.2',
      },
      body: JSON.stringify({ email: 'accepted-no-del@example.com' }),
    });
    expect(createAcc.status).toBe(201);
    const accInvite = (await createAcc.json()) as { code: string };
    await fetch(`${baseUrl}/v1/invites/${accInvite.code}/accept`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'CF-Connecting-IP': '198.51.100.2' },
      body: JSON.stringify({
        name: 'Accepted User',
        password: 'accepted-strong-password',
        timezone: 'UTC',
      }),
    });

    const delAccepted = await fetch(`${baseUrl}/v1/invites/${accInvite.code}`, {
      method: 'DELETE',
      headers: { Authorization: `Bearer ${adminToken}` },
    });
    expect(delAccepted.status).toBe(404);
  });

  it('public lookup returns email for valid pending invite and 404 without detail for expired, accepted, or unknown', async () => {
    // Valid invite
    const validRes = await fetch(`${baseUrl}/v1/invites`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${adminToken}`,
        'Content-Type': 'application/json',
        'CF-Connecting-IP': '198.51.100.3',
      },
      body: JSON.stringify({ email: 'lookup@example.com' }),
    });
    expect(validRes.status).toBe(201);
    const valid = (await validRes.json()) as { code: string };

    const lookupValid = await fetch(`${baseUrl}/v1/invites/${valid.code}`, {
      headers: { 'CF-Connecting-IP': '198.51.100.3' },
    });
    expect(lookupValid.status).toBe(200);
    const validBody = (await lookupValid.json()) as { email: string; expires_at: string };
    expect(validBody.email).toBe('lookup@example.com');
    expect(validBody.expires_at).toBeTypeOf('string');

    // Accepted invite -> 404 with identical generic payload
    await fetch(`${baseUrl}/v1/invites/${valid.code}/accept`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'CF-Connecting-IP': '198.51.100.3' },
      body: JSON.stringify({
        name: 'Lookup Accepted',
        password: 'lookup-strong-password',
        timezone: 'UTC',
      }),
    });
    const lookupAccepted = await fetch(`${baseUrl}/v1/invites/${valid.code}`, {
      headers: { 'CF-Connecting-IP': '198.51.100.3' },
    });
    expect(lookupAccepted.status).toBe(404);
    const acceptedErr = await lookupAccepted.json();

    // Expired invite -> 404 with identical generic payload
    const expCode = 'EXPIREDINVITECODE234567234';
    await db.pool.query(
      `INSERT INTO invites (code, email, role, expires_at)
       VALUES ($1, 'expired@example.com', 'member', now() - interval '1 hour')`,
      [expCode]
    );
    const lookupExpired = await fetch(`${baseUrl}/v1/invites/${expCode}`, {
      headers: { 'CF-Connecting-IP': '198.51.100.3' },
    });
    expect(lookupExpired.status).toBe(404);
    const expiredErr = await lookupExpired.json();

    // Unknown invite -> 404 with identical generic payload
    const lookupUnknown = await fetch(`${baseUrl}/v1/invites/DOESNOTEXISTCODE23456723`, {
      headers: { 'CF-Connecting-IP': '198.51.100.3' },
    });
    expect(lookupUnknown.status).toBe(404);
    const unknownErr = await lookupUnknown.json();

    expect(acceptedErr).toEqual(unknownErr);
    expect(expiredErr).toEqual(unknownErr);
  });

  it('serves localized /invite/:code HTML with no code-validity leak and optional TestFlight step', async () => {
    const validRes = await fetch(`${baseUrl}/v1/invites`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${adminToken}`,
        'Content-Type': 'application/json',
        'CF-Connecting-IP': '198.51.100.4',
      },
      body: JSON.stringify({ email: 'htmlcheck@example.com' }),
    });
    expect(validRes.status).toBe(201);
    const { code } = (await validRes.json()) as { code: string };

    // Without TESTFLIGHT_URL, step 1 is hidden; valid vs invalid codes render the same template structure
    const validPage = await fetch(`${baseUrl}/invite/${code}`, {
      headers: { 'Accept-Language': 'en-US,en;q=0.9' },
    });
    expect(validPage.status).toBe(200);
    expect(validPage.headers.get('content-type')).toContain('text/html');
    const validHtml = await validPage.text();
    expect(validHtml).toContain("You&#39;re invited to 3Musts");
    expect(validHtml).toContain('<svg');
    expect(validHtml).not.toContain('Install TestFlight and join the beta');
    expect(validHtml).not.toContain('htmlcheck@example.com');

    const bogusPage = await fetch(`${baseUrl}/invite/BOGUSCODE123`, {
      headers: { 'Accept-Language': 'en-US,en;q=0.9' },
    });
    expect(bogusPage.status).toBe(200);
    const bogusHtml = await bogusPage.text();
    expect(bogusHtml.replace(/BOGUSCODE123/g, code)).toBe(validHtml);

    // With TESTFLIGHT_URL, ES and DE localization work
    process.env.TESTFLIGHT_URL = 'https://testflight.apple.com/join/MyBeta';
    const esPage = await fetch(`${baseUrl}/invite/${code}`, {
      headers: { 'Accept-Language': 'es-ES,es;q=0.9,en;q=0.8' },
    });
    expect(esPage.status).toBe(200);
    const esHtml = await esPage.text();
    expect(esHtml).toContain('Te han invitado a 3Musts');
    expect(esHtml).toContain('https://testflight.apple.com/join/MyBeta');

    const dePage = await fetch(`${baseUrl}/invite/${code}`, {
      headers: { 'Accept-Language': 'de-DE,de;q=0.9' },
    });
    expect(dePage.status).toBe(200);
    const deHtml = await dePage.text();
    expect(deHtml).toContain('Du bist zu 3Musts eingeladen');
    expect(deHtml).toContain('TestFlight installieren');
  });

  it('serves /privacy in EN/ES/DE and AASA JSON', async () => {
    const aasaRes = await fetch(`${baseUrl}/.well-known/apple-app-site-association`);
    expect(aasaRes.status).toBe(200);
    expect(aasaRes.headers.get('content-type')).toContain('application/json');
    const aasa = (await aasaRes.json()) as {
      applinks: { details: Array<{ appIDs: string[]; components: Array<{ '/': string }> }> };
    };
    expect(aasa.applinks.details[0].appIDs).toContain('63CZCUTA77.es.opinasdeque.threemusts');
    expect(aasa.applinks.details[0].components[0]['/']).toBe('/invite/*');

    const enPrivacy = await fetch(`${baseUrl}/privacy`, {
      headers: { 'Accept-Language': 'en' },
    });
    expect(enPrivacy.status).toBe(200);
    const enHtml = await enPrivacy.text();
    expect(enHtml).toContain('Privacy Policy');
    expect(enHtml).toContain('RepDB');
    expect(enHtml).toContain('Apple Health');
    expect(enHtml).toContain('European Union');

    const esPrivacy = await fetch(`${baseUrl}/privacy`, {
      headers: { 'Accept-Language': 'es' },
    });
    expect(esPrivacy.status).toBe(200);
    expect(await esPrivacy.text()).toContain('Política de privacidad');

    const dePrivacy = await fetch(`${baseUrl}/privacy`, {
      headers: { 'Accept-Language': 'de' },
    });
    expect(dePrivacy.status).toBe(200);
    expect(await dePrivacy.text()).toContain('Datenschutz');
  });
});
