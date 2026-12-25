# Deploying 3Musts Backend on the Home NAS

This runbook deploys `3musts-api` and `3musts-db` onto the primary x86-64 OpenMediaVault NAS at `https://3musts.opinasdeque.es`.

## Live setup (2026-12-24)

- NAS: OpenMediaVault, x86-64, reachable as `root@<nas-lan-ip>` over SSH from the Mac.
- Stack directory: `/srv/dev-disk-by-uuid-cccff270-64d8-4abd-bd78-a4bfdea7493b/docker-data/3Musts/deploy` (next to the other stacks). Compose project name `3musts`.
- `.env` lives only on the NAS (mode 600). Its secrets were generated on the NAS with `openssl rand`, never leave it, and are not in this repo.
- Images are copied over SSH (`docker save | ssh docker load`), so no registry or GHCR token is needed. `API_IMAGE` in `.env` pins the commit tag.
- Nightly backup: `/etc/cron.d/3musts-backup` at 03:15 → `/srv/remotemount/MyCloudNAS/3musts-backups`, log in `/var/log/3musts-backup.log`.

## 1. Ship an update (from the Mac)

```bash
NAS_SSH=root@<nas-lan-ip> NAS_DIR=/srv/dev-disk-by-uuid-cccff270-64d8-4abd-bd78-a4bfdea7493b/docker-data/3Musts/deploy \
  ./deploy/ship-to-nas.sh
```

It builds `linux/amd64` (the Mac is ARM64), copies the image and the compose/backup scripts, pins the tag, and runs `docker compose up -d --no-build`. Migrations apply on API start. After a change to `content/`, also re-run the importer (step 6).

Alternative (registry): `./deploy/build-and-push.sh` pushes to GHCR; then `docker login ghcr.io` on the NAS with a `read:packages` token and set `API_IMAGE=ghcr.io/<owner>/3musts-api:<tag>`.

## 2. First-time `.env` on the NAS

Create `deploy/.env` (mode 600) from `deploy/.env.example` with:

- `COMPOSE_PROJECT_NAME=3musts`, `API_IMAGE=3musts-api:<tag>`
- `POSTGRES_PASSWORD`: strong random password; `DATABASE_URL=postgres://postgres:<POSTGRES_PASSWORD>@3musts-db:5432/threemusts`
- `JWT_SECRET`: random 64+ byte hex secret
- `PUBLIC_URL=https://3musts.opinasdeque.es`, `MEDIA_DIR=/data/media`, `TZ=Europe/Madrid`
- `TESTFLIGHT_URL` (optional): public TestFlight beta link from App Store Connect (shown on `/invite/:code` and in share messages once set)
- `BACKUP_DIR=/srv/remotemount/MyCloudNAS/3musts-backups`, `BACKUP_MOUNT=/srv/remotemount/MyCloudNAS` (the guard checks the mount, not the subfolder)

`proxy-network` must already exist (`docker network inspect proxy-network`).

## 3. Nginx Proxy Manager target

`cloudflared` and Nginx Proxy Manager share `proxy-network`. The API answers `/v1`, `/healthz`, `/invite/:code`, `/privacy`, and `/.well-known/apple-app-site-association` (everything else is 404), so the proxy host can forward all paths to `http://3musts-api:3000`.

## 4. Cloudflare Tunnel and Nginx Proxy Manager (order matters)

1. **Cloudflare Zero Trust → Networks → Tunnels → (the NAS tunnel) → Public hostnames → Add:** subdomain `3musts`, domain `opinasdeque.es`, service `HTTP` → `nginx-proxy-manager:80` (the same target as the other `opinasdeque.es` hosts). Cloudflare terminates TLS.
   - **Do NOT put Cloudflare Access in front of `/v1`**: its login page breaks the iPhone and Apple Watch apps.
2. **Nginx Proxy Manager → Hosts → Proxy Hosts → Add:** domain `3musts.opinasdeque.es`, scheme `http`, forward hostname `3musts-api`, port `3000`, "Block common exploits" on, no SSL certificate (like the other tunnel hosts).
   - The API itself serves `/v1`, `/healthz`, `/invite/:code`, `/privacy`, and `/.well-known/apple-app-site-association`, and returns 404 for `/`. Until M4 (`3musts-web`), nothing else is routed.

## 5. Start the stack

```bash
cd <stack-dir>
docker compose up -d --no-build
```

Note: use `./deploy/ship-to-nas.sh` for updates (`docker restart` does not load a new image).

Verify the health endpoint:

```bash
curl -fsS https://3musts.opinasdeque.es/healthz
```

## 6. Create the initial admin and import exercises

Create the first admin interactively (hidden password prompt):

```bash
docker compose run --rm -it -e ADMIN_EMAIL=<your-email> 3musts-api create-admin
```

Import the exercise catalogue, stretch sets, meditations, and images into the database and `media` volume:

```bash
docker compose run --rm 3musts-api import-exercises
```

## 7. Nightly backups and restore verification

Make the scripts executable:

```bash
chmod +x <stack-dir>/backup.sh <stack-dir>/restore-test.sh
```

`backup.sh` refuses to run unless `BACKUP_DIR` is a mountpoint (`mountpoint -q`, with `findmnt` fallback), writes to a temp file before `mv`, keeps 14 daily dumps and 12 monthly dumps (from the 1st of each month), and never writes to the OS disk if the backup NAS mount is missing.

Add a nightly cron entry (e.g. `crontab -e` or `/etc/cron.d/3musts-backup` running at 03:15):

```cron
# /etc/cron.d/3musts-backup
15 3 * * * root <stack-dir>/backup.sh >> /var/log/3musts-backup.log 2>&1
```

Test a backup and verify a real restore before going live:

```bash
<stack-dir>/backup.sh
<stack-dir>/restore-test.sh /srv/remotemount/MyCloudNAS/3musts-backups/daily/3musts-$(date +%Y-%m-%d).dump
```

## 8. Uptime monitoring

Add an HTTP(S) monitor in **Uptime Kuma** for `https://3musts.opinasdeque.es/healthz` expecting status `200` and JSON containing `"status":"ok"`.
