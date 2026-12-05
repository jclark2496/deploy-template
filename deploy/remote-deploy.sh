#!/usr/bin/env bash
# Runs on the server as the deploy user, from the release Actions just copied to APP_ROOT/incoming/<commit>.
# Installs it, points APP_ROOT/current at it, restarts the one unit and checks health.
# If anything fails after the switch, it puts the previous release back.
set -Eeuo pipefail
revision=${1:-}
fail() { echo "$*" >&2; exit 1; }
[[ $revision =~ ^[0-9a-f]{40}$ ]] || fail 'Invalid release commit'
[[ $EUID -ne 0 ]] || fail 'Run as the deploy user, never root'
here=$(cd "$(dirname "$0")/.." && pwd -P)
# shellcheck source=deploy/conf.sh
source "$here/deploy/conf.sh"
load_conf "$here/deploy/deploy.conf"

root=$APP_ROOT
incoming="$root/incoming/$revision"
release="$root/releases/$revision"
[[ $here == "$(cd "$incoming" && pwd -P)" ]] || fail 'This script runs only from its incoming release'
[[ $(cat "$incoming/REVISION") == "$revision" ]] || fail 'Release contents do not match the commit'

exec 9> "$root/deploy.lock"
flock -w 300 9 || fail 'Another deploy is still running'

unit_dir=$(systemctl show "$SERVICE" -p WorkingDirectory --value)
[[ $unit_dir == "$root/current" ]] || fail "$SERVICE must use WorkingDirectory=$root/current (it has '${unit_dir}'). See DEPLOY.md."

previous=''
if [[ -L $root/current ]]; then
  previous=$(readlink -f "$root/current")
  [[ $previous == "$root/releases/"* && -d $previous ]] || fail "$root/current points somewhere unexpected: $previous"
fi

if [[ -d $release ]]; then
  # The same commit again, from a re-run: use the copy already installed.
  rm -rf "$incoming"
else
  mv "$incoming" "$release"
  if [[ -f $release/package.json ]]; then
    echo "Installing production dependencies"
    if ! (cd "$release" && if [[ -f package-lock.json ]]; then npm ci --omit=dev --no-audit --no-fund; else npm install --omit=dev --no-audit --no-fund; fi); then
      rm -rf "$release"
      fail 'Installing dependencies failed. Nothing was switched; the running version is untouched.'
    fi
  fi
fi

swap() { ln -sfn "$1" "$root/current.next" && mv -Tf "$root/current.next" "$root/current"; }
restart() { sudo -n "$(command -v systemctl)" restart "$SERVICE"; }
# Up to about 30 seconds for the app to answer; only the last failure is printed.
healthy() {
  local _
  for _ in $(seq 1 30); do
    curl -fs -o /dev/null --max-time 5 "$1" && return 0
    sleep 1
  done
  curl -fsS -o /dev/null --max-time 5 "$1"
}

# shellcheck disable=SC2329  # called by the ERR trap
rollback() {
  local status=$?
  trap - ERR INT TERM
  rm -f "$root/current.next"
  if [[ -z $previous ]]; then
    echo 'The first release failed its checks, so there is nothing to roll back to.' >&2
    exit "$status"
  fi
  echo "Release failed; putting back $(basename "$previous")." >&2
  swap "$previous"
  if restart && healthy "$HEALTH_URL"; then
    echo 'Rolled back. The previous version is running.' >&2
  else
    echo 'Rollback did not come up healthy. Needs a person.' >&2
  fi
  exit "$status"
}
trap rollback ERR
trap 'false' INT TERM

swap "$release"
restart
echo "Checking $HEALTH_URL"
healthy "$HEALTH_URL"
if [[ -n $PUBLIC_URL ]]; then
  echo "Checking $PUBLIC_URL"
  healthy "$PUBLIC_URL"
fi
trap - ERR INT TERM

touch "$release"
printf '%s\n' "$revision" > "$root/tip"
echo "Release healthy: $revision"

# Keep the newest KEEP_RELEASES, and never the current one or the rollback target.
kept=0
while IFS= read -r dir; do
  dir=${dir%/}
  if [[ $dir == "$release" || $dir == "$previous" ]] || (( kept < KEEP_RELEASES )); then
    kept=$((kept + 1))
    continue
  fi
  rm -rf -- "$dir"
done < <(ls -1dt "$root"/releases/*/)
exit 0
