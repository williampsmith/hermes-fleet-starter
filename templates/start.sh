#!/bin/zsh
# Canonical start.sh for hermes-fleet agents.
#
# This file is rsync'd to /opt/data/bin/start.sh on the host by lib/apply.sh.
# Edit it here, never on the host.
#
# Responsibilities:
#   1. Cleanup stale lock/pid files left over from a prior container.
#   2. Decide which Hermes binary to run (side-loaded if present, else bundled).
#   3. Maintain a /opt/data/bin/hermes shim and PATH prepend so interactive
#      shells (ttyd web TUI, cron scripts) pick up the same binary the
#      gateway uses.
#   4. Launch the gateway as user `hermes`, detached, logs to /opt/data/logs/.
#   5. Exec the original image entrypoint (/entrypoint.sh) so ttyd remains
#      PID 1 and serves the web TUI on port 4860.
#
# Rollback to bundled Hermes: rm -rf /opt/data/hermes-src && container restart.

set -u

mkdir -p /opt/data/logs /opt/data/bin
chown hermes:hermes /opt/data/logs 2>/dev/null || true

rm -f /opt/data/gateway.lock /opt/data/gateway.pid 2>/dev/null || true

NEW_HERMES=/opt/data/hermes-src/.venv/bin/hermes
OLD_HERMES=/opt/hermes/.venv/bin/hermes
if [ -x "$NEW_HERMES" ]; then
  HERMES_BIN="$NEW_HERMES"
else
  HERMES_BIN="$OLD_HERMES"
fi

ln -sfn "$HERMES_BIN" /opt/data/bin/hermes

HERMES_HOME=/opt/data
mkdir -p "$HERMES_HOME"
for rc in "$HERMES_HOME/.zshrc" "$HERMES_HOME/.bashrc"; do
  if [ ! -f "$rc" ] || ! grep -q "/opt/data/bin in PATH" "$rc" 2>/dev/null; then
    {
      echo ''
      echo '# /opt/data/bin in PATH (managed by start.sh — side-loaded Hermes)'
      echo 'case ":$PATH:" in *":/opt/data/bin:"*) ;; *) export PATH="/opt/data/bin:$PATH" ;; esac'
    } >>"$rc"
    chown hermes:hermes "$rc" 2>/dev/null || true
  fi
done

nohup su -s /bin/sh hermes -c \
  "exec '$HERMES_BIN' gateway run --accept-hooks" \
  >> /opt/data/logs/gateway.log 2>&1 </dev/null &

exec /entrypoint.sh
