#!/usr/bin/env bash
# Runs in the verify job: checks the deploy scripts parse and deploy.conf (if present) is valid.
set -Eeuo pipefail
cd "$(dirname "$0")/.."
for script in deploy/*.sh; do bash -n "$script"; done
if [[ -f deploy/deploy.conf ]]; then
  # shellcheck source=deploy/conf.sh
  source deploy/conf.sh
  load_conf deploy/deploy.conf
  if [[ -f deploy/app.service ]]; then
    grep -qx "WorkingDirectory=$APP_ROOT/current" deploy/app.service \
      || { echo "deploy/app.service must say WorkingDirectory=$APP_ROOT/current" >&2; exit 1; }
  fi
  echo "deploy.conf OK: $APP_NAME → $APP_ROOT ($SERVICE)"
else
  echo 'No deploy/deploy.conf yet: this repo verifies but does not deploy.'
fi
