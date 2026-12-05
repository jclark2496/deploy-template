#!/usr/bin/env bash
# One-time server setup, run by an administrator as root. After this, releases go through GitHub Actions.
#
# Copy the deploy folder and the deploy key's PUBLIC half to the server, then:
#   sudo bash deploy/server-setup.sh ./my-app-deploy.pub
#
# It creates two users: APP_NAME runs the app, APP_NAME-deploy ships releases and may restart only SERVICE.
# Safe to run again; it changes only what is missing or different.
set -Eeuo pipefail
fail() { echo "$*" >&2; exit 1; }
[[ $EUID -eq 0 ]] || fail 'Run as root (sudo).'
here=$(cd "$(dirname "$0")" && pwd -P)
public_key=${1:-}
[[ -f $public_key ]] || fail 'Usage: sudo bash deploy/server-setup.sh PUBLIC_KEY_FILE'
# shellcheck source=deploy/conf.sh
source "$here/conf.sh"
load_conf "$here/deploy.conf"

[[ $(grep -cv '^[[:space:]]*$' "$public_key") == 1 ]] || fail 'Expected exactly one public key in the file'
grep -q 'PRIVATE KEY' "$public_key" && fail 'That is a private key. Use the .pub file; the private half goes only into GitHub.'
ssh-keygen -lf "$public_key" > /dev/null || fail 'Not a valid SSH public key'
for tool in systemctl visudo rsync curl flock; do command -v "$tool" > /dev/null || fail "Missing $tool"; done
command -v node > /dev/null || echo "Warning: node is not installed yet. Install the runtime before the first deploy."

run_user=$APP_NAME
deploy_user="$APP_NAME-deploy"
systemctl_bin=$(command -v systemctl)

id "$run_user" > /dev/null 2>&1 || useradd --system --no-create-home --shell /usr/sbin/nologin "$run_user"
if ! id "$deploy_user" > /dev/null 2>&1; then useradd --create-home --shell /bin/bash "$deploy_user"; fi
passwd -l "$deploy_user" > /dev/null

ssh_dir="/home/$deploy_user/.ssh"
install -d -m 700 -o "$deploy_user" -g "$deploy_user" "$ssh_dir"
authorized="$ssh_dir/authorized_keys"
touch "$authorized"
key=$(grep -v '^[[:space:]]*$' "$public_key")
# restrict: no port forwarding, no agent forwarding, no terminal. Commands only.
grep -Fq -- "$key" "$authorized" || printf 'restrict %s\n' "$key" >> "$authorized"
chown "$deploy_user:$deploy_user" "$authorized"
chmod 600 "$authorized"

install -d -m 755 -o "$deploy_user" -g "$deploy_user" "$APP_ROOT" "$APP_ROOT/releases" "$APP_ROOT/incoming"

env_file="/etc/$APP_NAME.env"
[[ -e $env_file ]] || install -m 600 -o root -g root /dev/null "$env_file"

sudoers="/etc/sudoers.d/$deploy_user"
tmp=$(mktemp)
printf '%s ALL=(root) NOPASSWD: %s restart %s\n' "$deploy_user" "$systemctl_bin" "$SERVICE" > "$tmp"
visudo -cqf "$tmp" || fail 'The sudoers rule did not validate'
install -m 440 -o root -g root "$tmp" "$sudoers"
rm -f "$tmp"

unit="/etc/systemd/system/$SERVICE"
if [[ -f $here/app.service ]]; then
  grep -qx "WorkingDirectory=$APP_ROOT/current" "$here/app.service" || fail "deploy/app.service must say WorkingDirectory=$APP_ROOT/current"
  grep -qx "User=$run_user" "$here/app.service" || fail "deploy/app.service must say User=$run_user"
  install -m 644 -o root -g root "$here/app.service" "$unit"
  "$systemctl_bin" daemon-reload
  "$systemctl_bin" enable "$SERVICE" > /dev/null 2>&1 || true
elif [[ ! -f $unit ]]; then
  echo "Warning: no deploy/app.service, and $unit does not exist. Create the unit before the first deploy."
fi

echo
echo "Done. Nothing was started; the first deploy from Actions starts $SERVICE."
echo
echo "GitHub secrets for this app:"
echo "  VPS_USER             $deploy_user"
echo "  VPS_HOST             this server's hostname or IP"
echo "  VPS_SSH_KNOWN_HOSTS  these lines, with HOST replaced by VPS_HOST ([HOST]:PORT if not port 22):"
for host_key in /etc/ssh/ssh_host_ed25519_key.pub /etc/ssh/ssh_host_ecdsa_key.pub /etc/ssh/ssh_host_rsa_key.pub; do
  [[ -f $host_key ]] && echo "    HOST $(cut -d' ' -f1-2 "$host_key")"
done
echo "  VPS_SSH_KEY          the private half of the deploy key"
echo
echo "Put the app's own secrets in $env_file (root-owned, chmod 600)."
