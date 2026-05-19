#!/usr/bin/env bash
# Common helpers sourced by all lib/ scripts.
#
# Conventions:
#   - REPO_ROOT is the absolute path of the repo root.
#   - All scripts use `set -euo pipefail`.
#   - All `inventory.yaml` / `pinned-versions.yaml` parsing goes through
#     yq (mikefarah/yq, the Go one). Scripts will print an installation
#     hint if it's missing.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INVENTORY="${REPO_ROOT}/inventory.yaml"
PINS="${REPO_ROOT}/pinned-versions.yaml"

die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

info() {
  printf '\033[36m[hermes-fleet]\033[0m %s\n' "$*"
}

warn() {
  printf '\033[33m[hermes-fleet]\033[0m %s\n' "$*" >&2
}

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "required command not found: $1"
}

require_yq() {
  if ! command -v yq >/dev/null 2>&1; then
    die "yq (https://github.com/mikefarah/yq) is required. Install: brew install yq"
  fi
  # Reject the python-yq fork; their schemas differ.
  if ! yq --version 2>&1 | grep -qiE 'mikefarah|version v?[0-9]+\.[0-9]+'; then
    die "yq found, but appears not to be mikefarah/yq. Install: brew install yq"
  fi
}

agent_host() {
  local agent="$1"
  yq -r ".agents.${agent}.host" "$INVENTORY"
}

host_ssh() {
  local host="$1"
  yq -r ".hosts.${host}.ssh" "$INVENTORY"
}

host_docker_root() {
  local host="$1"
  yq -r ".hosts.${host}.docker_root" "$INVENTORY"
}

agent_ssh_target() {
  local agent="$1"
  local host
  host="$(agent_host "$agent")"
  [ "$host" != "null" ] || die "agent '$agent' not found in $INVENTORY"
  host_ssh "$host"
}

agent_project_dir() {
  local agent="$1"
  local host
  host="$(agent_host "$agent")"
  local docker_root
  docker_root="$(host_docker_root "$host")"
  printf '%s/hermes-agent-%s' "$docker_root" "$agent"
}

agent_container_name() {
  local agent="$1"
  printf 'hermes-agent-%s-hermes-agent-1' "$agent"
}

# Run a command in the agent's container as root.
agent_exec_root() {
  local agent="$1"
  shift
  local ssh
  ssh="$(agent_ssh_target "$agent")"
  local container
  container="$(agent_container_name "$agent")"
  ssh "$ssh" "docker exec -i \"$container\" bash -s" -- "$@"
}

# Run a command on the host (not in the container).
host_run() {
  local agent="$1"
  shift
  local ssh
  ssh="$(agent_ssh_target "$agent")"
  ssh "$ssh" "$@"
}

pinned_sha() {
  yq -r '.hermes.sha' "$PINS"
}

pinned_repo() {
  yq -r '.hermes.repo' "$PINS"
}

pinned_extras() {
  # Returns a comma-separated extras list suitable for `pip install -e '.[X,Y,Z]'`.
  yq -r '.hermes.extras | join(",")' "$PINS"
}

pinned_oauth_port() {
  local provider="$1"
  yq -r ".oauth.ports.\"${provider}\" // 0" "$PINS"
}
