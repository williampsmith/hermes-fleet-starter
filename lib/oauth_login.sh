#!/usr/bin/env bash
# Drive a Hermes OAuth login flow inside an agent's container, with the
# loopback callback bridged out to the operator's laptop.
#
# Steps performed:
#   1. Look up the container's bridge IP and the provider's loopback port.
#   2. Copy templates/xai_relay.py to the container and start it bound on
#      <container_ip>:<port>.
#   3. Open an SSH local-forward `laptop:<port> → <container_ip>:<port>` from
#      *this* machine. (Assumes the operator runs this script from the same
#      machine they'll use to open the auth URL in a browser.)
#   4. Trigger `hermes auth add <provider> --no-browser --timeout 600` in the
#      container, with output piped to /opt/data/logs/<provider>_auth.log.
#   5. Print the authorization URL prominently. Operator opens it in a
#      browser, signs in, approves.
#   6. Poll the auth log until completion or timeout.
#   7. Tear down the SSH tunnel and the in-container relay.
#   8. Report `hermes auth status <provider>`.
#
# Usage: lib/oauth_login.sh <agent> <provider>
# Example: lib/oauth_login.sh rnru xai-oauth

set -euo pipefail

# shellcheck source=lib/_lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
require_yq

agent="${1:-}"
provider="${2:-}"
[ -n "$agent" ] && [ -n "$provider" ] || die "usage: $0 <agent> <provider>"

ssh="$(agent_ssh_target "$agent")"
container="$(agent_container_name "$agent")"
port="$(pinned_oauth_port "$provider")"
[ "$port" != "0" ] && [ "$port" != "null" ] || die "no oauth port for provider '$provider' in pinned-versions.yaml"

info "OAuth login: agent=$agent provider=$provider port=$port"

# 1. Container IP
container_ip="$(ssh "$ssh" "docker inspect $container --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}'")"
[ -n "$container_ip" ] || die "could not determine container bridge IP"
info "container IP: $container_ip"

# 2. Copy and start relay
relay_local="${REPO_ROOT}/templates/xai_relay.py"
[ -f "$relay_local" ] || die "missing $relay_local"
relay_remote="/opt/data/bin/oauth_relay.py"
ssh "$ssh" "docker exec -i $container bash -c 'mkdir -p /opt/data/bin && cat > $relay_remote && chmod 755 $relay_remote'" < "$relay_local"
info "relay script copied to $relay_remote"

# Kill any prior relay on the port.
ssh "$ssh" "docker exec $container bash -c 'pkill -f \"oauth_relay.py\" 2>/dev/null || true'" || true
sleep 1

# Start the relay (background, log to /opt/data/logs/oauth_relay.log).
ssh "$ssh" "docker exec -d $container bash -c 'nohup python3 $relay_remote $container_ip $port >>/opt/data/logs/oauth_relay.log 2>&1'"
sleep 2

# 3. SSH local-forward from this machine
local_tun_log="$(mktemp /tmp/hermes-fleet-tunnel-XXXXXX.log)"
ssh -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 \
    -N -L "${port}:${container_ip}:${port}" "$ssh" \
    >"$local_tun_log" 2>&1 &
tun_pid=$!
trap 'cleanup' EXIT
cleanup() {
  if [ -n "${tun_pid:-}" ] && kill -0 "$tun_pid" 2>/dev/null; then
    kill "$tun_pid" 2>/dev/null || true
  fi
  ssh "$ssh" "docker exec $container bash -c 'pkill -f \"oauth_relay.py\" 2>/dev/null || true'" 2>/dev/null || true
  rm -f "$local_tun_log"
}
sleep 2
if ! kill -0 "$tun_pid" 2>/dev/null; then
  warn "ssh tunnel died; log:"
  cat "$local_tun_log"
  die "could not establish ssh tunnel"
fi
info "ssh tunnel: laptop:${port} -> ${container_ip}:${port} (pid=$tun_pid)"

# 4. Trigger auth in the container
auth_log="/opt/data/logs/${provider}_auth.log"
ssh "$ssh" "docker exec $container bash -c '> $auth_log; chown hermes:hermes $auth_log'"
ssh "$ssh" "docker exec -d $container bash -c \"nohup su -s /bin/sh hermes -c 'exec /opt/data/bin/hermes auth add $provider --no-browser --timeout 600' >$auth_log 2>&1\""

# 5. Wait for the URL to appear in the log, then print it.
info "waiting for authorization URL..."
url=""
for i in $(seq 1 30); do
  url="$(ssh "$ssh" "docker exec $container grep -m1 -E 'https://[^ ]+' $auth_log 2>/dev/null | head -1" || true)"
  if [ -n "$url" ]; then
    break
  fi
  sleep 1
done
[ -n "$url" ] || die "no auth URL appeared after 30s; check $auth_log"

cat <<EOF

──────────────────────────────────────────────────────────────────────
ACTION REQUIRED — open this URL in your browser (on this Mac):

  $url

Sign in, approve, then return here. The script will detect completion.
──────────────────────────────────────────────────────────────────────

EOF

# 6. Poll for completion (flow has 600s timeout server-side).
info "polling auth log for completion..."
for i in $(seq 1 120); do
  tail="$(ssh "$ssh" "docker exec $container tail -n 5 $auth_log 2>/dev/null" || true)"
  if printf '%s' "$tail" | grep -qE 'Added .* OAuth credential|logged in|Login successful'; then
    printf '\n'
    info "auth flow completed:"
    printf '%s\n' "$tail" | sed 's/^/    /'
    break
  fi
  if printf '%s' "$tail" | grep -qE 'invalid_grant|timed out|state mismatch|Authorization failed'; then
    warn "auth flow failed:"
    printf '%s\n' "$tail" | sed 's/^/    /'
    exit 1
  fi
  sleep 5
done

# 7. Verify
status="$(ssh "$ssh" "docker exec $container su -s /bin/sh hermes -c '/opt/data/bin/hermes auth status $provider'" || true)"
info "auth status:"
printf '%s\n' "$status" | sed 's/^/    /'
