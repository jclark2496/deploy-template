# shellcheck shell=bash
# Reads deploy/deploy.conf: plain KEY=value lines, comments on their own lines.
# Nothing in the file is run as shell code. Shared by the runner, the server and check.sh.

conf_fail() { echo "deploy.conf: $*" >&2; return 1; }

load_conf() {
  local file=$1 line key value path
  [[ -f $file ]] || conf_fail "missing $file" || return 1
  APP_NAME='' SERVICE='' APP_ROOT='' HEALTH_URL='' PUBLIC_URL='' SHIP='' KEEP_RELEASES=5
  local re_line='^([A-Z_]+)=(.*)$'
  while IFS= read -r line || [[ -n $line ]]; do
    line=${line%$'\r'}
    [[ $line =~ ^[[:space:]]*$ || $line =~ ^[[:space:]]*# ]] && continue
    [[ $line =~ $re_line ]] || { conf_fail "can't read this line: $line"; return 1; }
    key=${BASH_REMATCH[1]}
    value=${BASH_REMATCH[2]}
    value=${value#\"}; value=${value%\"}
    case $key in
      APP_NAME|SERVICE|APP_ROOT|HEALTH_URL|PUBLIC_URL|SHIP|KEEP_RELEASES) printf -v "$key" '%s' "$value" ;;
      *) conf_fail "unknown setting $key"; return 1 ;;
    esac
  done < "$file"

  local re_name='^[a-z][a-z0-9-]{0,30}$'
  local re_unit='^[A-Za-z0-9@._-]+\.service$'
  local re_root='^/[A-Za-z0-9._/-]+$'
  local re_health='^http://(127\.0\.0\.1|localhost)(:[0-9]{1,5})?(/[^[:space:]]*)?$'
  local re_public='^https://[A-Za-z0-9.-]+(:[0-9]{1,5})?(/[^[:space:]]*)?$'
  [[ $APP_NAME =~ $re_name ]] || { conf_fail 'APP_NAME: lowercase letters, digits and dashes'; return 1; }
  [[ $SERVICE =~ $re_unit ]] || { conf_fail 'SERVICE: a systemd unit name ending in .service'; return 1; }
  [[ $APP_ROOT =~ $re_root && $APP_ROOT != *..* && $APP_ROOT != */ ]] || { conf_fail 'APP_ROOT: an absolute path such as /srv/my-app'; return 1; }
  [[ $HEALTH_URL =~ $re_health ]] || { conf_fail 'HEALTH_URL: an http://127.0.0.1 address on the server'; return 1; }
  [[ -z $PUBLIC_URL || $PUBLIC_URL =~ $re_public ]] || { conf_fail 'PUBLIC_URL: empty, or an https:// address'; return 1; }
  if [[ ! $KEEP_RELEASES =~ ^[0-9]+$ ]] || (( KEEP_RELEASES < 2 )); then conf_fail 'KEEP_RELEASES: a number, 2 or more'; return 1; fi
  [[ -n $SHIP ]] || { conf_fail 'SHIP: list what to deploy, such as: package.json server.js public'; return 1; }
  for path in $SHIP; do
    [[ $path != /* && $path != . && $path != *..* && $path != .git* && $path != node_modules* ]] \
      || { conf_fail "SHIP can't include $path"; return 1; }
  done
  return 0
}
