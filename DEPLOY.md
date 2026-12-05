# Deploy contract (for agents and people)

This file is the source of truth for how an app made from this template goes from pull request to production. Any agent, or person, picks up mid-flight from **the open PR plus this file**, never from chat history.

## Lifecycle

```
feature branch → pull request against main
      ↓
  verify job (.github/workflows/deploy.yml)
  Node 22 → npm ci → lint / test / build (each only if the script exists) → deploy/check.sh
      ↓
  a person approves → merge to main
      ↓
  verify job again, then the deploy job (it needs verify, so nothing untested ships)
  build → pack only the SHIP paths → rsync to APP_ROOT/incoming/<commit> over pinned SSH
      ↓
  deploy/remote-deploy.sh on the server, as the deploy user
  install production dependencies → point APP_ROOT/current at the new release
  → restart this one unit → health check → on failure, put the previous release back
```

- **Pull requests never deploy.** Only `main` does, and only after verify passes on that commit.
- **A green deploy job means it deployed.** The one exception is a repo with no `deploy/deploy.conf` yet: the job says "Not deployed" in its summary. Once the file exists, a missing secret fails the run.
- **Releases are folders.** `APP_ROOT/releases/<commit>`, with `APP_ROOT/current` pointing at the live one. Re-running the same commit reuses its folder.
- **State lives in GitHub:** pull requests, Actions runs and commit history, not chat.

## Settings and secrets

`deploy/deploy.conf` (committed, no secrets) holds `APP_NAME`, `SERVICE`, `APP_ROOT`, `HEALTH_URL`, optional `PUBLIC_URL`, `SHIP` and `KEEP_RELEASES`. It's plain `KEY=value`; nothing in it is run as code.

GitHub Actions secrets, under Settings → Secrets and variables → Actions:

| Secret | Required | Meaning |
|--------|----------|---------|
| `VPS_HOST` | yes | The server's hostname or IP |
| `VPS_USER` | yes | The deploy user, `APP_NAME-deploy`. Never root |
| `VPS_SSH_KEY` | yes | Private half of a key made only for this app's deploys |
| `VPS_SSH_KNOWN_HOSTS` | yes | The server's host keys in known_hosts format, from `server-setup.sh` |
| `VPS_PORT` | no | SSH port, 22 if unset |

The app's own secrets live on the server in `/etc/APP_NAME.env` (root-owned, chmod 600), read by systemd. They never go in the repo or in GitHub.

**Agents must not invent, rename or hard-code secrets.** If one is missing, stop and ask a person to add it under the exact name above.

## New app checklist

1. Create the repo from this template, default branch `main`, or copy `.github/workflows/deploy.yml` and `deploy/` into an existing repo.
2. Copy `deploy/deploy.conf.example` to `deploy/deploy.conf` and `deploy/app.service.example` to `deploy/app.service`. Fill in the names, port, start command and `SHIP`.
3. Open a PR. The verify job checks the settings.
4. **A person, once, on the server:** install the runtime, make a deploy key pair locally, copy `deploy/` and the key's **public** half to the server, run `sudo bash deploy/server-setup.sh ./deploy-key.pub`, and put the app's secrets in `/etc/APP_NAME.env`.
5. **A person, in GitHub:** add the secrets above, using the values `server-setup.sh` printed.
6. Point the reverse proxy at the app's port. Then set `PUBLIC_URL` if you want it checked too.
7. Merge the PR. Confirm the deploy job is green and its summary says "Deployed".
8. Put app-specific notes (port, env variables, proxy) in the app's README. Keep this file generic.

## Agent rules

1. **No inventing secrets.** Use only the names above. Never paste a private key into an issue, PR or chat.
2. **No hand-deploys.** Production changes only through the deploy job after a merge to `main`. SSH-ing in to "just ship it" is for an emergency a person explicitly asked for, and gets written up in the PR or an issue.
3. **State in GitHub, not chat.** Progress is commits, the PR description, Actions run links and check results.
4. **Restart only this app's unit.** No reboots, no `docker compose down`, no other apps' services. The deploy user's sudo rule allows exactly one command for this reason.
5. **Don't touch the server's firewall, users, proxy or other config** unless the task says to. `server-setup.sh` is run by a person, once.
6. **Keep the template generic.** App names, paths and ports go in `deploy/deploy.conf`, `deploy/app.service` and the app's README.
7. **Deploys must be safe to re-run.** Re-running the deploy job for the same commit gives the same result.
8. **Merge only on green, and only when a person says so.** Check that verify passed on the PR's latest commit.

## Handoff protocol

When stopping or handing off:

1. Leave an open PR (or a clear issue) with what changed, what is blocked, and a link to the latest Actions run.
2. Point at this file for the lifecycle, secrets and rules.
3. Don't rely on chat memory for deploy steps, secret names, or "we usually SSH in as…".

Any agent resumes with: **clone → read DEPLOY.md → read the open PR → continue.**

## Recovery

- **A release failed its health check:** the job is red and the previous release is already running again. Fix forward in a new PR.
- **Roll back on purpose:** revert the commit in a PR and merge it. That ships a new, tested release the normal way.
- **The deploy key leaked:** make a new pair, replace `VPS_SSH_KEY`, put the new public half in `/home/APP_NAME-deploy/.ssh/authorized_keys` (starting with `restrict `), and delete the old line.
