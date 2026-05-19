#!/usr/bin/env bash
# Idempotently install the pinned Hermes git SHA into <agent>'s container.
#
# Steps performed inside the container:
#   1. Clone or fetch ${pinned_repo} into /opt/data/hermes-src (bind-mounted).
#   2. Reset to the pinned SHA.
#   3. (Re)create /opt/data/hermes-src/.venv via `python3 -m venv --without-pip`.
#   4. Bootstrap pip via get-pip.py (the image's python3 lacks ensurepip).
#   5. `pip install -e '.[<extras>]'` from pinned-versions.yaml.
#   6. Smoke-test the resulting binary.
#
# This script does NOT change /opt/data/bin/start.sh or restart the container.
# Use lib/apply.sh for that.
#
# Usage: lib/side_load.sh <agent>
#
# Idempotent: re-running on an agent that's already at the pinned SHA is a no-op
# beyond the smoke test.

set -euo pipefail

# shellcheck source=lib/_lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
require_yq

agent="${1:-}"
[ -n "$agent" ] || die "usage: $0 <agent>"

repo="$(pinned_repo)"
sha="$(pinned_sha)"
extras="$(pinned_extras)"

info "side-loading $agent → $repo @ $sha (extras: $extras)"

# Generate the in-container script with the pin substituted in.
# We export SHA/REPO/EXTRAS so the `su` subshell inherits them, otherwise
# `set -u` inside the hermes-user subshell trips on the unset names.
remote_script="$(cat <<EOF
set -euo pipefail
export SHA='${sha}'
export REPO='${repo}'
export EXTRAS='${extras}'

mkdir -p /opt/data/hermes-src
chown hermes:hermes /opt/data/hermes-src

su -m -s /bin/bash hermes <<'HERMSH'
set -euo pipefail
cd /opt/data

if [ -d hermes-src/.git ]; then
  cd hermes-src
  echo "[+] fetching latest"
  git fetch --tags --prune origin
else
  rm -rf hermes-src
  echo "[+] fresh clone"
  git clone "\$REPO" hermes-src
  cd hermes-src
fi

CURRENT_SHA="\$(git rev-parse --short HEAD || echo none)"
WANT_SHA="\${SHA:0:\${#CURRENT_SHA}}"

if [ "\$CURRENT_SHA" = "\$WANT_SHA" ] && [ -x .venv/bin/hermes ]; then
  echo "[=] already at pinned SHA \$CURRENT_SHA with venv; skipping rebuild"
  .venv/bin/hermes --version
  exit 0
fi

echo "[+] checking out \$SHA"
git checkout --quiet "\$SHA"
git log -1 --format='%h %ad %s' --date=short

echo "[+] (re)creating venv"
rm -rf .venv
python3 -m venv --without-pip .venv

echo "[+] bootstrapping pip"
curl -fsSL https://bootstrap.pypa.io/get-pip.py -o /tmp/get-pip.py
.venv/bin/python3 /tmp/get-pip.py >/dev/null
.venv/bin/python3 -m pip install --quiet --upgrade pip wheel setuptools

echo "[+] pip install -e .[\$EXTRAS]"
.venv/bin/pip install --quiet -e ".[\$EXTRAS]"

echo "[+] smoke test"
.venv/bin/hermes --version
.venv/bin/python -c "import telegram, discord, edge_tts; print('messaging extras OK:', telegram.__version__, discord.__version__, edge_tts.__version__)"
HERMSH
EOF
)"

# Send the script via stdin to bash inside the container as root.
ssh="$(agent_ssh_target "$agent")"
container="$(agent_container_name "$agent")"
printf '%s\n' "$remote_script" | ssh "$ssh" "docker exec -i \"$container\" bash -s"

info "side-load complete for $agent"
