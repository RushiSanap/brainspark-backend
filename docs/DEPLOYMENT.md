# BrainSpark deployment

How BrainSpark is deployed to the production VPS, how the CI/CD pipeline works, and what to do when something breaks.

- **Frontend repo:** `RushiSanap/brainspark-frontend`
- **Backend repo:** `RushiSanap/brainspark-backend`
- **Production URLs:**
  - App: https://app.brainspark.tech
  - API: https://api.brainspark.tech (health check: `/up`)

---

## 1. Overview

```
 Frontend repo                              Backend repo
 push/merge to main                         push/merge to main
        |                                          |
   GitHub Actions                             GitHub Actions
   lint, typecheck,                           RSpec in 4 shards
   tests (4 shards)                                |
        |                                     build backend image
   build frontend image  ──► GHCR ◄────────  push to GHCR
   (VITE_API_URL baked in)                         |
        |                                     deploy over SSH:
   deploy over SSH                              copy compose + Caddyfile + deploy.sh
   deploy.sh frontend <sha>                     docker login GHCR
        |                                       deploy.sh backend <sha>
        +──────────────► VPS (191.45.13.35) ◄────┘
                         Docker Compose stack in /opt/brainspark
```

Both repos deploy only from `main`. Pull requests into `main` run the tests but don't build or deploy.

---

## 2. Infrastructure

| Item | Value |
|---|---|
| Provider | Hostinger VPS, plan KVM 1 (1 vCPU, 4 GB RAM, 50 GB disk) |
| Hostname | `srv2302147.hstgr.cloud` |
| IP address | `191.45.13.35` |
| OS | Ubuntu 24.04 LTS |
| Domain | `brainspark.tech` (registered at Hostinger) |
| DNS | `app.brainspark.tech` and `api.brainspark.tech`, both A records to `191.45.13.35` |
| Container registry | GitHub Container Registry (`ghcr.io/rushisanap/...`) |
| Docker | Docker Engine 29.x with the Compose plugin v5.x, installed from Docker's apt repository |

### Firewall

`ufw` is enabled with these rules: `OpenSSH` (22), `80/tcp`, and `443/tcp`. Everything else is denied inbound. Hostinger's panel firewall isn't attached to the VPS.

### Server folder

Everything the server needs lives in `/opt/brainspark`:

```
/opt/brainspark/
├── docker-compose.yml   copied by the backend workflow on every backend deploy
├── Caddyfile            copied by the backend workflow on every backend deploy
├── deploy.sh            copied by the backend workflow on every backend deploy
└── .env                 created by hand; holds secrets and image tags (chmod 600)
```

The app code isn't on the server. Images are pulled from GHCR, and their data lives in Docker volumes (`/var/lib/docker/volumes`).

---

## 3. Containers

Defined in `deploy/docker-compose.yml` (backend repo):

| Service | Image | Purpose | Exposed |
|---|---|---|---|
| `caddy` | `caddy:2` | HTTPS certificates, routes each domain | 80, 443 (public) |
| `frontend` | `ghcr.io/rushisanap/brainspark-frontend:<sha>` | nginx serving the built React app | internal, port 80 |
| `web` | `ghcr.io/rushisanap/brainspark-backend:<sha>` | Rails API (Puma), port 3000 | internal |
| `worker` | same image as `web` | Sidekiq background jobs and scheduled jobs | none |
| `postgres` | `postgres:16` | Database `brainspark_backend_production` | none |
| `redis` | `redis:7-alpine` | Sidekiq queue and Action Cable | none |

Volumes (named by Compose with the `brainspark_` prefix):

| Volume | Contains |
|---|---|
| `brainspark_pg_data` | Postgres data |
| `brainspark_redis_data` | Redis append-only file |
| `brainspark_app_storage` | Uploaded files (`/app/storage`) |
| `brainspark_caddy_data` | HTTPS certificates. Don't delete; deleting it means re-issuing certificates |
| `brainspark_caddy_config` | Caddy runtime config |

### Routing (Caddy)

- `app.brainspark.tech` → `frontend:80`
- `api.brainspark.tech` → `web:3000`

The browser calls the API across domains, so the API must allow the frontend origin in `CORS_ORIGINS`.

---

## 4. Configuration

### 4.1 Server `.env`

Lives at `/opt/brainspark/.env` and must be created by hand (the pipeline never writes secrets). Template: `deploy/env.example`.

| Variable | Notes |
|---|---|
| `GHCR_OWNER` | `rushisanap` (lowercase; GHCR requires it) |
| `BACKEND_TAG` | Set by `deploy.sh` on each backend deploy. Leave empty at setup |
| `FRONTEND_TAG` | Set by `deploy.sh` on each frontend deploy. Leave empty at setup |
| `APP_DOMAIN` | `app.brainspark.tech` |
| `API_DOMAIN` | `api.brainspark.tech` |
| `POSTGRES_PASSWORD` | Generate with `openssl rand -hex 24`. Changing it later means updating the database user too |
| `SECRET_KEY_BASE` | Generate with `openssl rand -hex 64` |
| `APP_URL` | `https://api.brainspark.tech` |
| `CORS_ORIGINS` | `https://app.brainspark.tech` |
| `STUDENT_SESSION_POLICY` | `replace` (or `block_during_exam`) |
| `MAIL_FROM` | `BrainSpark <no-reply@brainspark.tech>` |
| `SMTP_ADDRESS`, `SMTP_USERNAME`, `SMTP_PASSWORD` | Optional. Without them, emails such as password resets won't send |
| `SIDEKIQ_WEB_USERNAME`, `SIDEKIQ_WEB_PASSWORD` | Login for the Sidekiq dashboard at `/sidekiq`. If either is unset, the dashboard refuses every request |

Set the permissions after creating the file: `chmod 600 /opt/brainspark/.env`.

### 4.2 GitHub secrets and variables

Each repo has its own secrets, under the **production** environment (Settings → Environments → production). Both repos need the same six secrets:

| Secret | Value |
|---|---|
| `VPS_HOST` | `191.45.13.35` |
| `VPS_USER` | `root` |
| `VPS_SSH_KEY` | Private key for the deploy key (the dedicated CI key, not a personal key) |
| `VPS_KNOWN_HOSTS` | Host key lines from `ssh-keyscan 191.45.13.35` (the `ssh-ed25519` line is enough) |
| `GHCR_PULL_USER` | `RushiSanap` |
| `GHCR_PULL_TOKEN` | Classic token with only `read:packages` scope, used by the server to pull images |

The frontend also needs one **repository variable** (Settings → Secrets and variables → Actions → Variables):

| Variable | Value |
|---|---|
| `VITE_API_URL` | `https://api.brainspark.tech` |

It's a variable rather than a secret because it's baked into the public JavaScript bundle.

The `production` environment should restrict deployments to the `main` branch, and can require a reviewer.

---

## 5. CI/CD pipeline

### 5.1 Backend (`.github/workflows/ci-cd.yml`)

| Job | Runs on | What it does |
|---|---|---|
| `test` (4 shards) | push and PR to `main` | Installs libvips and Tesseract, loads the schema (no seeds), and runs one quarter of the spec files in each shard |
| `build` | push to `main` only | Builds the Docker image and pushes `ghcr.io/rushisanap/brainspark-backend:<sha>` |
| `deploy` | push to `main` only | Copies the compose files and `deploy.sh` to the server, logs in to GHCR, and runs `deploy.sh backend <sha>` |

`deploy.sh backend` does this on the server:
1. Sets `BACKEND_TAG` in `.env`.
2. Pulls the `web` and `worker` images.
3. Runs `bin/rails db:migrate` in a one-off `web` container.
4. Starts `web`, `worker`, and `caddy`.
5. Checks `https://<API_DOMAIN>/up` with retries. The deploy fails if it doesn't return 200.

Migrations run before the new code starts, so a migration failure stops the deploy with the old containers still running.

Ruby version: `.ruby-version` (3.4.13). The runner image is `ubuntu-latest`, which GitHub moved to Ubuntu 26.04. Only the newest Ruby 3.4 patch is available there, so keep `.ruby-version` on the newest patch.

### 5.2 Frontend (`.github/workflows/ci-cd.yml`)

| Job | Runs on | What it does |
|---|---|---|
| `lint` | push and PR | `pnpm lint` and `pnpm typecheck` |
| `test` (4 shards) | push and PR | Vitest, split with `--shard=N/4` |
| `build` | push to `main` only | Builds the image with `VITE_API_URL` as a build argument, pushes `brainspark-frontend:<sha>` |
| `deploy` | push to `main` only | Logs in to GHCR and runs `deploy.sh frontend <sha>` |

`deploy.sh frontend` sets `FRONTEND_TAG`, pulls the `frontend` image, and restarts only that container. It doesn't touch the database or the backend.

Node 22 and pnpm 11.1.3 are required. pnpm 11 won't run on Node 20.

### 5.3 Order for a release touching both repos

1. Merge the backend change first if it changes the API or `deploy/` files. The backend deploy also copies the compose file and Caddyfile.
2. Merge the frontend change after that. Caddy depends on the frontend container, so the frontend must be running before Caddy starts. The first-ever deploy has to go frontend, then backend (or, as on the first deploy, get the frontend up first).

---

## 6. First-time setup (summary)

Done once for the VPS:

1. Create the Hostinger VPS (Ubuntu 24.04) and add an SSH key.
2. Install Docker and the Compose plugin from Docker's apt repository.
3. Enable `ufw` with OpenSSH, 80, and 443.
4. Create `/opt/brainspark` and write `.env` (section 4.1). Run `chmod 600`.
5. Point the DNS A records for `app.` and `api.` at the VPS IP.

Done once per repo:

1. Create the `production` environment with the branch rule and, optionally, required reviewers.
2. Add the six deploy secrets (section 4.2).
3. Add the `VITE_API_URL` variable to the frontend repo.

Then merge the frontend PR, then the backend PR, to `main`.

---

## 7. Verifying a deploy

```bash
curl -s https://api.brainspark.tech/up        # expect: ok
curl -sI https://app.brainspark.tech | head -1 # expect: HTTP/2 200
```

On the server:

```bash
cd /opt/brainspark
docker compose ps                  # all services should be running (postgres healthy)
docker compose logs --tail=50 web  # Rails logs
docker compose logs --tail=50 caddy
```

In GitHub: **Actions** tab in each repo, then the run for the commit.

---

## 8. Rollback

Each image is tagged with the commit SHA, so any previous build can be redeployed as long as its image is still in GHCR.

On the server:

```bash
cd /opt/brainspark
./deploy.sh backend <previous-sha>     # or: ./deploy.sh frontend <previous-sha>
```

Caveats:
- **Database migrations are not reversed.** If the new release added a migration, rolling back the code may not match the schema. Check the migration before rolling back. A reverse migration requires running `docker compose run --rm web bin/rails db:rollback` by hand.
- The `deploy.sh` script runs migrations again on rollback. For a backend rollback to an older release that doesn't have newer migrations, this is a no-op.

---

## 9. Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| Deploy fails at `ssh` with `Connection timed out` on port 22 | Transient network problem between GitHub's runner and the VPS | Re-run the failed job. Check the server's `ufw` status if it persists |
| Deploy fails at `Host key verification failed` | `VPS_KNOWN_HOSTS` doesn't match the server's host key | Re-run `ssh-keyscan 191.45.13.35` and update the secret |
| Deploy fails at `Permission denied (publickey)` | `VPS_SSH_KEY` isn't in the server's `authorized_keys` | Install the matching public key on the server, or update the secret |
| Deploy fails at `docker login` | `GHCR_PULL_TOKEN` expired or lacks `read:packages` | Create a new token and update the secret |
| Health check fails with `curl: (7)` on port 443 | Caddy isn't running | Check `docker compose ps`. Caddy must be in the `up` command in `deploy.sh` |
| `Unavailable version 3.4.x for ruby on ubuntu-26.04` in CI | `.ruby-version` is no longer the newest patch | Update `.ruby-version` (and the Dockerfile `RUBY_VERSION` arg) to the newest 3.4 patch |
| `Name has already been taken` in specs on CI only | Seed data loaded into the test database | Keep `db:schema:load` in CI; never `db:prepare` or `db:seed` for tests |
| Frontend build passes, but the browser calls `localhost` or the wrong host | `VITE_API_URL` variable missing or wrong | Set the `VITE_API_URL` repo variable and re-run the frontend build |
| Browser shows a CORS error on API calls | `CORS_ORIGINS` doesn't match the frontend origin | Update `.env` to `https://app.brainspark.tech` and restart `web`: `docker compose up -d web worker` |
| Emails link to `example.com` | Mailer host is still set to `example.com` in `config/environments/production.rb` | Set it to `api.brainspark.tech` or `app.brainspark.tech`, as appropriate, and redeploy |

---

## 10. Operations

### Logs and status

```bash
docker compose ps
docker compose logs -f web worker
docker compose exec web bin/rails console      # production console, careful
```

### Sidekiq dashboard

Open https://api.brainspark.tech/sidekiq and log in with `SIDEKIQ_WEB_USERNAME` and `SIDEKIQ_WEB_PASSWORD` from the server `.env`. It shows queues, scheduled and retry jobs, dead jobs, and the cron schedule.

To read the counts from the command line instead:

```bash
docker compose exec -T worker bin/rails runner 'require "sidekiq/api"; s = Sidekiq::Stats.new; puts "processed=#{s.processed} failed=#{s.failed} enqueued=#{s.enqueued} scheduled=#{s.scheduled_size} retries=#{s.retry_size} dead=#{s.dead_size}"'
```

### Restart a service

```bash
docker compose restart web worker
```

### Database

```bash
docker compose exec postgres psql -U brainspark_backend -d brainspark_backend_production
```

Use the password from `.env` when prompted. Don't put it in shell history.

### Backups (not yet automated)

There's no backup job yet. Until one exists, back up manually:

```bash
docker compose exec -T postgres pg_dump -U brainspark_backend brainspark_backend_production | gzip > ~/backups/db-$(date +%F).sql.gz
docker run --rm -v brainspark_app_storage:/data -v ~/backups:/backup alpine tar -czf /backup/storage-$(date +%F).tgz -C /data .
```

Store copies off the server. A backup on the same VPS won't help if the VPS fails.

---

## 11. Known gaps and next steps

- **Backups** aren't automated (section 10).
- **Deploy key:** `VPS_SSH_KEY` should be a dedicated CI key. The previous personal key was pasted into a chat and should be removed from the server's `authorized_keys`.
- **Secrets shown in chat:** Rotate `POSTGRES_PASSWORD` and `SECRET_KEY_BASE` if they've been shown anywhere outside your own machine. Rotating the database password requires updating the database user as well.
- **Mailer host** in `config/environments/production.rb` still points to `example.com`.
- **RuboCop** was removed from CI because the existing code has 115 offenses. Re-add it once they're cleaned up.
- **Root login over SSH** is in use. Consider a non-root deploy user.
- **Domains:** `brainspark.tech` has both a free and a paid entry in Hostinger. Check that only one is active.
