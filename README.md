# Deploy template

A GitHub template that takes a small web app from pull request to production on a Linux server: tests on every pull request, then a release over SSH on every merge to `main`, with a health check and automatic rollback.

The deploy rules live in [DEPLOY.md](DEPLOY.md), written for AI agents as much as for people, so every agent that touches your apps ships them the same way.

## How it ships

1. A pull request runs **verify**: Node 22, install, then `lint`, `test` and `build` if those scripts exist, and a check of the deploy settings.
2. A merge to `main` runs verify again, then **deploy**, which needs verify to pass.
3. Deploy builds, packs only the paths listed in `SHIP`, and copies them over SSH to a new folder on the server. The server's host key is pinned in a secret, not learned on the fly.
4. On the server, the deploy user installs production dependencies, points `current` at the new release, restarts the app's one systemd unit, and checks its health URL.
5. If the check fails, the previous release goes back in and the run fails. If it passes, older releases beyond `KEEP_RELEASES` are removed.

The server never needs access to GitHub.

## What's included

| Path | Purpose |
|------|---------|
| `.github/workflows/deploy.yml` | The verify and deploy jobs |
| `deploy/deploy.conf.example` | App settings: name, unit, folder, health URL, what to ship. Copy to `deploy.conf` |
| `deploy/app.service.example` | A hardened systemd unit. Copy to `app.service` |
| `deploy/server-setup.sh` | One-time server setup, run by a person as root |
| `deploy/ci-deploy.sh` | Runs in Actions: packs and sends the release |
| `deploy/remote-deploy.sh` | Runs on the server: install, switch, restart, check, roll back |
| `deploy/conf.sh`, `deploy/check.sh` | Reads and checks `deploy.conf` |
| `DEPLOY.md` | The contract for agents: lifecycle, secret names, rules, handoff |

## Use it

1. **Use this template** on GitHub, with `main` as the default branch. For an existing app, copy `.github/workflows/deploy.yml` and `deploy/` in.
2. Copy and fill in the two examples:
   ```bash
   cp deploy/deploy.conf.example deploy/deploy.conf
   cp deploy/app.service.example deploy/app.service
   ```
3. Make a deploy key on your own machine:
   ```bash
   ssh-keygen -t ed25519 -N "" -C "deploy my-app" -f ./my-app-deploy
   ```
4. On the server, with Node installed, copy the `deploy/` folder and `my-app-deploy.pub` there and run:
   ```bash
   sudo bash deploy/server-setup.sh ./my-app-deploy.pub
   ```
   It creates a user to run the app and a separate deploy user that can only restart this app's unit. It also prints the values for the secrets.
5. Add the secrets in Settings → Secrets and variables → Actions: `VPS_HOST`, `VPS_USER`, `VPS_SSH_KEY` (the private half of `my-app-deploy`), `VPS_SSH_KNOWN_HOSTS`, and optionally `VPS_PORT`. Then delete the local private key.
6. Open a PR, check verify is green, and merge. The deploy job's summary says what it deployed.

The full walkthrough is at [forkthis.ai/docs/agent-deploy-template/](https://forkthis.ai/docs/agent-deploy-template/).

## Requirements

- A Linux server with systemd, `sudo`, `rsync`, `curl` and `flock` (Ubuntu and Debian have them), plus your app's runtime.
- An app that runs as one systemd service and answers a health URL on `127.0.0.1`.
- Node is the default; for another stack, change the verify and build steps and drop `package.json` from `SHIP`.

## Security notes

- The deploy key is added with `restrict` (no terminal, no port or agent forwarding), and the deploy user's only sudo right is `systemctl restart` for this app's unit.
- The app runs as its own user, which can read its code but not change it.
- `.git`, `node_modules`, `.env` files and key files are never shipped.
- Never commit `.env` files, private keys or real host details.

## License

Released under the MIT License. See [LICENSE](LICENSE).
