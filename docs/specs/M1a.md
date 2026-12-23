# M1a spec — Backend: accounts, settings, goals, catalogue, media

Builds on M0. README §2, §5, §6 and §10 are binding. Update `openapi.yaml` first for any shape you add, so the contract stays the source of truth and the validator enforces it.

## Auth (README §10 Security)
- Argon2id via the `argon2` package. Login: `POST /v1/auth/login {email, password, device_name}` → `{access_token, refresh_token, expires_in, user}`.
- Access token: HS256 JWT with `JWT_SECRET`, 15 min, claims `sub` (user id), `sid` (refresh_tokens.id), `role`.
- Refresh token: 32 random bytes, base64url. Store only its sha256 in `refresh_tokens.token_hash`, valid 60 days. `POST /v1/auth/refresh {refresh_token}` rotates it: the old row gets `revoked_at`, and a new row is created with the same `device_name` and `family_id` (add the column). **Reuse detection:** presenting a token that is already revoked revokes the whole family and returns 401.
- `POST /v1/auth/logout` (bearer) revokes the current `sid`'s row. Access tokens whose `sid` is revoked must fail. Check this on every request: a cheap indexed lookup, fine for a family app.
- `POST /v1/auth/device-token {device_name}` (bearer) creates a new, independent session (a new family) for the Watch, with the same response shape as login.
- `GET /v1/auth/sessions` and `DELETE /v1/auth/sessions/{id}` list and revoke the user's own devices (revocable per device).
- Rate limits (`express-rate-limit`): login and refresh 10/min, invites 5/min. Key: `CF-Connecting-IP` header if present, else `req.ip`. `app.set('trust proxy', 'loopback, linklocal, uniquelocal')`.
- Web cookie mode (HttpOnly/Secure/SameSite=Strict + CSRF) is **out of scope until M4**. Bearer only for now.

## Users, invites, admin
- `create-admin` CLI (in the image): reads `ADMIN_EMAIL`, prompts for the name and the password twice **interactively with hidden input** (fails if there is no TTY), creates an `admin`, and refuses if that email exists. Run with `docker compose run --rm -it 3musts-api create-admin`.
- `POST /v1/invites {email, role?}` admin only → `{code, expires_at}`. Code: 16 random bytes in base32, valid 7 days, single use. `POST /v1/invites/{code}/accept {name, password, device_name, timezone}` → creates the user and returns login-shaped tokens. Passwords must be at least 10 characters.
- Every new user gets default settings and default goal rows (below).

## Settings — `GET`/`PATCH /v1/me/settings`
Defaults: `work_hours {start:"09:00", end:"18:00", days:[1,2,3,4,5]}` (ISO weekday), `nudge_interval: 90`, `equipment: []`, `breath_holds: true`, `language: "en"`, `timezone` (stored on users). PATCH merges and validates. Last write wins by server time, and `updated_at` is returned.

## Goals — `GET`/`PUT /v1/me/goals`
- Rows `{must: "stretch"|"meditate"|"move", valid_from: date, target: int}`. Units: stretch = active seconds (540), meditate = minutes, move = reps per block (100).
- Defaults: stretch 540 from 2000-01-01; move 100 from 2000-01-01; meditate 5 from 2000-01-01, 7 from 2027-04-01, 10 from 2027-07-01, 15 from 2027-10-01.
- PUT replaces the user's whole schedule. Each must needs at least one row.
- Put `targetsFor(userId, localDate)` in `src/domain/goals.ts` (the latest `valid_from <= date` per must). It is used by plans.
- **Test:** the meditation target on 2027-03-31 → 5, 04-01 → 7, 06-30 → 7, 07-01 → 10, 09-30 → 10, 10-01 → 15.

## Catalogue and media
- `GET /v1/catalogue` (bearer): `{exercises:[… with pool info merged], stretch_sets, meditations}`. Strong ETag = sha256 of the JSON body; `If-None-Match` → 304. Names and instructions as imported.
- `GET /v1/media/{path}` (bearer): serve from `MEDIA_DIR`, block path traversal (resolve and check the prefix), 404 if missing, `Cache-Control: private, max-age=31536000, immutable`.

## Cross-cutting
- An `authenticate` middleware puts `req.user` on the request. Every data query takes `userId` from `req.user` and never from the body or the path.
- Errors are JSON `{error, message?}`. Validation errors come from express-openapi-validator as 400.
- **Tests (vitest + real Postgres, one fresh schema per test file):** login ok/bad, refresh rotation and reuse detection, logout invalidates the access token, device-token is independent (revoking it keeps the phone session), invite flow incl. non-admin forbidden and code reuse, the 6 meditation-target dates, catalogue 304, media traversal blocked and no-auth 401. Keep it to these. No snapshot spam.

## Rules
Same as M0: no git commits, do not change daily rules, sync model or licences. Finish with `npm test` green and a short summary.
