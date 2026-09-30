# Deploy template

Reusable GitHub CI/CD lifecycle for Node (and similar) apps:

**PR → CI → merge `main` → Actions SSH-deploys via `deploy/prod.sh`**

Framework-agnostic. No app-specific product wiring. No secrets in the repo.

## What’s included

| Path | Purpose |
|------|---------|
| `.github/workflows/ci.yml` | On `pull_request` → `main`: checkout, Node 22, `npm ci` if lockfile, `lint` / `test` / `build` with `--if-present` |
| `.github/workflows/deploy.yml` | On `push` → `main`: SSH with secrets, run `bash deploy/prod.sh` on the host |
| `deploy/prod.sh.example` | Idempotent deploy stub — copy to `deploy/prod.sh` and customize |
| `DEPLOY.md` | **Agent-facing contract**: lifecycle, exact secret names, checklist, rules, handoff |
| `.gitignore` | Sensible defaults (node_modules, .env, keys, build dirs) |

Read **[DEPLOY.md](./DEPLOY.md)** before changing deploy behavior.

## Use this template

### Option A — GitHub “Use this template”

1. On GitHub, open this repository → **Use this template** → create a new repo (default branch `main`).
2. Clone the new repo locally.

### Option B — Copy into an existing repo

Copy the paths above into your project root (keep structure). Commit on a branch and open a PR to verify CI.

### Then, for every app

1. **Copy the deploy script**
   ```bash
   cp deploy/prod.sh.example deploy/prod.sh
   chmod +x deploy/prod.sh
   ```
2. **Edit `deploy/prod.sh`**: set `APP_NAME`, `SERVICE_UNIT`, `HEALTHCHECK_URL`, and your build steps. Restart **only** that unit.
3. **Set GitHub Actions secrets** (Settings → Secrets and variables → Actions):
   - `DEPLOY_HOST`
   - `DEPLOY_USER`
   - `DEPLOY_SSH_KEY`
   - `DEPLOY_PATH`
   - `DEPLOY_PORT` (optional; default 22)
4. **On the VPS (one-time)**: clone the repo at `DEPLOY_PATH`, install runtime, create the systemd/user unit, put the deploy **public** key in `authorized_keys` for `DEPLOY_USER`. Details in [DEPLOY.md](./DEPLOY.md).
5. **Open a PR** to confirm CI; merge to `main` to trigger deploy.

## Local development

This template does not prescribe an app framework. Add your own `package.json` scripts (`lint`, `test`, `build`). CI will run whichever exist.

## Security

- Never commit `.env`, private keys, or real host credentials.
- Rotate `DEPLOY_SSH_KEY` if it leaks; update the matching public key on the server.
- Prefer a dedicated deploy user with the minimum permissions needed for this app path + unit.

## License

Use freely for Jason Clark’s projects. No warranty.
