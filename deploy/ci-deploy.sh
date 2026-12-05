#!/usr/bin/env bash
# Runs in GitHub Actions on main, after verify passed and the build ran.
# Packs only what deploy.conf lists, copies it to the server and starts the release there.
set -Eeuo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=deploy/conf.sh
source deploy/conf.sh
load_conf deploy/deploy.conf

fail() { echo "::error::$*" >&2; exit 1; }
for name in VPS_HOST VPS_USER VPS_SSH_KEY VPS_SSH_KNOWN_HOSTS; do
  [[ -n ${!name:-} ]] || fail "Missing secret $name. Add it under Settings → Secrets and variables → Actions, with exactly this name."
done
port=${VPS_PORT:-22}
[[ $VPS_HOST =~ ^[A-Za-z0-9][A-Za-z0-9.-]*$ ]] || fail 'VPS_HOST: a hostname or IPv4 address'
[[ $VPS_USER =~ ^[a-z_][a-z0-9_-]*$ && $VPS_USER != root ]] || fail 'VPS_USER: the dedicated deploy user, never root'
[[ $port =~ ^[0-9]{1,5}$ ]] || fail 'VPS_PORT: a port number'
[[ ${GITHUB_SHA:-} =~ ^[0-9a-f]{40}$ && $(git rev-parse HEAD) == "$GITHUB_SHA" ]] || fail 'The checkout is not the commit being released'
[[ ${GITHUB_REF:-} == refs/heads/main ]] || fail 'Only main deploys'

umask 077
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
printf '%s\n' "$VPS_SSH_KEY" > "$scratch/key"
printf '%s\n' "$VPS_SSH_KNOWN_HOSTS" > "$scratch/known_hosts"
unset VPS_SSH_KEY VPS_SSH_KNOWN_HOSTS
ssh-keygen -y -f "$scratch/key" > /dev/null 2>&1 || fail 'VPS_SSH_KEY is not a private key without a passphrase. Paste the whole file, BEGIN and END lines included.'

# The release: SHIP paths after the build, plus the tools the server needs. Never .git, env files or keys.
release="$scratch/release"
mkdir "$release"
read -r -a ship <<< "$SHIP"
for path in "${ship[@]}"; do
  [[ -e $path ]] || fail "deploy.conf SHIP lists $path, but it doesn't exist after the build"
done
rsync -a --relative \
  --exclude .git --exclude node_modules --exclude '.env' --exclude '.env.*' \
  --exclude '*.pem' --exclude '*.key' --exclude 'id_rsa*' --exclude 'id_ed25519*' --exclude 'deploy_key*' \
  -- "${ship[@]}" deploy/deploy.conf deploy/conf.sh deploy/remote-deploy.sh "$release/"
printf '%s\n' "$GITHUB_SHA" > "$release/REVISION"
echo "Release $GITHUB_SHA: $(find "$release" -type f | wc -l | tr -d ' ') files, $(du -sh "$release" | cut -f1)"

ssh_opts="-i $scratch/key -p $port -o BatchMode=yes -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=$scratch/known_hosts -o ConnectTimeout=15"
target="$VPS_USER@$VPS_HOST"
incoming="$APP_ROOT/incoming/$GITHUB_SHA"
# shellcheck disable=SC2086,SC2029  # word-split options; paths are validated and meant to expand here
ssh $ssh_opts "$target" "mkdir -p '$incoming'"
rsync -az --delete --chmod=D755,F644 -e "ssh $ssh_opts" "$release/" "$target:$incoming/"
# shellcheck disable=SC2086,SC2029
ssh $ssh_opts "$target" "bash '$incoming/deploy/remote-deploy.sh' '$GITHUB_SHA'"

summary="Deployed \`${GITHUB_SHA:0:7}\` to $APP_NAME"
[[ -n $PUBLIC_URL ]] && summary+=" ($PUBLIC_URL)"
echo "$summary"
[[ -n ${GITHUB_STEP_SUMMARY:-} ]] && echo "### $summary" >> "$GITHUB_STEP_SUMMARY"
exit 0
