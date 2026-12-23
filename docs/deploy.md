# Deploying 3Musts Backend on the Home NAS

This runbook deploys `3musts-api` and `3musts-db` onto the primary x86-64 OpenMediaVault NAS at `https://3musts.opinasdeque.es`.

## 1. Build and push the `linux/amd64` image (from the Mac)

The NAS is x86-64 and the Mac is ARM64, so always build with `--platform linux/amd64`:

```bash
./deploy/build-and-push.sh
```

Override defaults if needed:

```bash
API_IMAGE=ghcr.io/pablogtuoc/3musts-api TAG=v0.1.0 ./deploy/build-and-push.sh
```

## 2. Log in to GHCR on the NAS

SSH into the NAS and authenticate Docker with a GitHub Personal Access Token (`read:packages`):

```bash
echo "$GHCR_TOKEN" | docker login ghcr.io -u pablogtuoc --password-stdin
```

## 3. Prepare the deploy directory and `.env` on the NAS

Copy `deploy/docker-compose.yml`, `deploy/backup.sh`, and `deploy/restore-test.sh` to the NAS stack directory (for example `/srv/stacks/3musts/deploy`), then create `deploy/.env` from `deploy/.env.example`:

- `API_IMAGE=ghcr.io/pablogtuoc/3musts-api:latest`
- `POSTGRES_PASSWORD`: strong random password
- `DATABASE_URL=postgres://postgres:<POSTGRES_PASSWORD>@3musts-db:5432/threemusts`
- `JWT_SECRET`: random 64+ character hex/base64 secret
- `PUBLIC_URL=https://3musts.opinasdeque.es`
- `ADMIN_EMAIL`: owner's admin email
- `MEDIA_DIR=/data/media`
- `BACKUP_DIR=/srv/remotemount/MyCloudNAS/3musts-backups`
- `TZ=Europe/Madrid`

Ensure `proxy-network` already exists (`docker network inspect proxy-network`).

## 4. Cloudflare Tunnel and Nginx Proxy Manager (order matters)

1. **Create the Cloudflare Tunnel public hostname first**: point `3musts.opinasdeque.es` to Nginx Proxy Manager.
   - **Do NOT put Cloudflare Access in front of `/v1`** — its login page breaks the iPhone and Apple Watch apps.
2. **Request the certificate and configure routes in Nginx Proxy Manager** (after the Cloudflare hostname resolves):
   - Route `/v1` and `/healthz` **only** to `http://3musts-api:3000`.
   - Until M4, do **not** route `/` (it returns `404` and `3musts-web` is not in Compose yet).

## 5. Pull and start the stack

```bash
cd /srv/stacks/3musts/deploy
docker compose pull
docker compose up -d
```

Note: always use `docker compose pull && docker compose up -d` for updates (`docker restart` does not load a newly pulled image).

Verify the health endpoint:

```bash
curl -fsS https://3musts.opinasdeque.es/healthz
```

## 6. Create the initial admin and import exercises

Create the first admin interactively (hidden password prompt):

```bash
docker compose run --rm -it 3musts-api create-admin
```

Import the exercise catalogue, stretch sets, meditations, and images into the database and `media` volume:

```bash
docker compose run --rm 3musts-api import-exercises
```

## 7. Nightly backups and restore verification

Make the scripts executable:

```bash
chmod +x /srv/stacks/3musts/deploy/backup.sh /srv/stacks/3musts/deploy/restore-test.sh
```

`backup.sh` refuses to run unless `BACKUP_DIR` is a mountpoint (`mountpoint -q`, with `findmnt` fallback), writes to a temp file before `mv`, keeps 14 daily dumps and 12 monthly dumps (from the 1st of each month), and never writes to the OS disk if the backup NAS mount is missing.

Add a nightly cron entry (e.g. `crontab -e` or `/etc/cron.d/3musts-backup` running at 03:15):

```cron
15 3 * * * /srv/stacks/3musts/deploy/backup.sh >> /var/log/3musts-backup.log 2>&1
```

Test a backup and verify a real restore before going live:

```bash
/srv/stacks/3musts/deploy/backup.sh
/srv/stacks/3musts/deploy/restore-test.sh /srv/remotemount/MyCloudNAS/3musts-backups/daily/3musts-$(date +%Y-%m-%d).dump
```

## 8. Uptime monitoring

Add an HTTP(S) monitor in **Uptime Kuma** for `https://3musts.opinasdeque.es/healthz` expecting status `200` and JSON containing `"status":"ok"`.
