# Deploy contract (agent-facing)

This file is the **source of truth** for how apps that adopt this template go from PR to production. Any agent (or human) should pick up mid-flight via an **open PR + this file** — not via chat lore.

## Lifecycle

```
feature branch → open PR against main
       ↓
  GitHub Actions CI (.github/workflows/ci.yml)
  checkout → Node setup → npm ci (if lockfile) → lint/test/build --if-present
       ↓
  review + merge to main
       ↓
  GitHub Actions Deploy (.github/workflows/deploy.yml)  [push to main only]
  install SSH key → ssh user@host → cd $DEPLOY_PATH && bash deploy/prod.sh
       ↓
  prod.sh: fetch/reset (or artifact) → build → restart THIS unit → healthcheck
```

- **CI** gates merges. Empty / young projects do not fail for missing scripts (`npm run X --if-present`).
- **Deploy** runs only on `main` after merge. Do not trigger production deploys from PRs.
- State lives in **GitHub** (PRs, Actions runs, commit history) — not in chat.

## Exact secret names

Set these as **repository secrets** (Settings → Secrets and variables → Actions).  
Optional: also bind them to a GitHub Environment named `production` (the deploy workflow references `environment: production`).

| Secret | Required | Meaning |
|--------|----------|---------|
| `DEPLOY_HOST` | yes | Hostname or IP of the VPS |
| `DEPLOY_USER` | yes | SSH user Actions logs in as |
| `DEPLOY_SSH_KEY` | yes | Private key (PEM / OpenSSH) whose public half is in that user's `authorized_keys` |
| `DEPLOY_PATH` | yes | Absolute path on the host to the app checkout (where `deploy/prod.sh` lives) |
| `DEPLOY_PORT` | no | SSH port; workflow defaults to `22` if unset |

**Agents must not invent, rename, or hard-code secrets.** If a secret is missing, stop and tell the human to add it under the exact name above.

## New project checklist

1. **Create the GitHub repo** from this template (or copy the files into an existing repo).
2. **Default branch = `main`.**
3. **Copy** `deploy/prod.sh.example` → `deploy/prod.sh` and customize:
   - `APP_NAME`, `SERVICE_UNIT`, `HEALTHCHECK_URL`
   - build steps for this stack
   - keep restarts scoped to **this** unit only
4. **Commit `deploy/prod.sh`** (no secrets inside). Ensure it is executable (`chmod +x`).
5. **On the VPS (human / one-time):**
   - Create app directory = `DEPLOY_PATH`
   - `git clone` this repo there (or init + remote), deploy user can `git fetch`
   - Install runtime deps the app needs (Node, etc.) — outside this template’s scope
   - Create the systemd (or user) unit named in `SERVICE_UNIT`
   - Append the **public** half of the deploy key to `~/.ssh/authorized_keys` for `DEPLOY_USER`
   - Ensure `deploy/prod.sh` is present after first clone (or copy it once)
6. **In GitHub:** add the five secrets (four required + optional port) listed above.
7. **Optional:** create Environment `production` and restrict who can approve / which branches deploy.
8. **Smoke test:** open a tiny PR → confirm CI green → merge → confirm Deploy workflow green → hit healthcheck URL.
9. **Document app-specific notes** in the app’s own README (port, unit name, env files on disk) — keep this `DEPLOY.md` generic.

## Agent rules

1. **No inventing secrets.** Use only `DEPLOY_HOST`, `DEPLOY_USER`, `DEPLOY_SSH_KEY`, `DEPLOY_PATH`, and optional `DEPLOY_PORT`. Never paste private keys into issues, PRs, or chat.
2. **No manual deploys from a personal machine when Actions exists.** If `.github/workflows/deploy.yml` is present and secrets are configured, production goes through Actions after merge to `main`. Do not SSH in to “just ship it” unless the human explicitly asks for an emergency override — and then record it in the PR/issue.
3. **State in GitHub, not chat.** Progress = commits, PR description, Actions run links, check conclusions. Next agent reads the open PR + this file.
4. **Do not restart unrelated services.** `prod.sh` may only restart the unit it owns. No blanket `docker compose down`, no rebooting the VPS, no touching other apps’ units.
5. **Do not change VPS firewall / users / unrelated configs** unless the human’s task explicitly says so. This template assumes host prep is already done or done by a human checklist step.
6. **Framework-agnostic.** Do not bake in app-specific product names, project-specific paths, or one-off ports into the shared template. Customize in each app’s `deploy/prod.sh`.
7. **Idempotent deploys.** Re-running `prod.sh` must be safe (git reset to `origin/main`, rebuild, restart self, healthcheck).

## Handoff protocol

When stopping work or handing off:

1. Leave an **open PR** (or a clear issue) with: what changed, what is blocked, link to latest Actions run.
2. Point at **`DEPLOY.md`** (this file) for lifecycle + secrets + rules.
3. Do not rely on chat memory for deploy steps, secret names, or “we usually SSH in as …”.

Any agent can resume with: **clone → read DEPLOY.md → read open PR → continue.**
