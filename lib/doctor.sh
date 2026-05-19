#!/usr/bin/env bash
# Health check across all agents in inventory.yaml.
#
# Per agent, reports:
#   - Container running?
#   - Gateway PID alive?
#   - Telegram connected (last seen in gateway log)?
#   - Hermes SHA vs pinned SHA
#   - Auth status of each provider in pinned-versions.yaml#oauth.ports
#
# Exit codes:
#   0 = all green
#   1 = at least one yellow (warning)
#   2 = at least one red (broken)
#
# Usage: lib/doctor.sh [agent]
#   With no arg: checks every agent in inventory.yaml.

set -euo pipefail

# shellcheck source=lib/_lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
require_yq

red()    { printf '\033[31m%s\033[0m' "$*"; }
green()  { printf '\033[32m%s\033[0m' "$*"; }
yellow() { printf '\033[33m%s\033[0m' "$*"; }

worst=0  # 0 ok, 1 warn, 2 fail

check_agent() {
  local agent="$1"
  local ssh container project_dir
  ssh="$(agent_ssh_target "$agent")"
  container="$(agent_container_name "$agent")"
  project_dir="$(agent_project_dir "$agent")"

  printf '\n=== %s ===\n' "$agent"
  printf '  host:        %s\n' "$ssh"
  printf '  project:     %s\n' "$project_dir"
  printf '  container:   %s\n' "$container"

  local status
  status="$(ssh "$ssh" "docker inspect -f '{{.State.Status}}' $container" 2>/dev/null || echo missing)"
  if [ "$status" = "running" ]; then
    printf '  container:   %s\n' "$(green RUNNING)"
  else
    printf '  container:   %s (%s)\n' "$(red DOWN)" "$status"
    worst=2
    return
  fi

  # Gateway status
  local gw
  gw="$(ssh "$ssh" "docker exec $container su -s /bin/sh hermes -c '/opt/data/bin/hermes gateway status' 2>/dev/null | head -1" || echo unknown)"
  if printf '%s' "$gw" | grep -q '✓'; then
    printf '  gateway:     %s\n' "$(green "$gw")"
  else
    printf '  gateway:     %s\n' "$(red "$gw")"
    [ "$worst" -lt 2 ] && worst=2
  fi

  # Pinned SHA vs running SHA. Prefix-match either way: git's --short length
  # is dynamic so the same commit may display as e.g. 9818b9a1 in one repo
  # and 9818b9a1a in another that has more commits to disambiguate from.
  local pinned remote
  pinned="$(pinned_sha)"
  remote="$(ssh "$ssh" "docker exec --user hermes $container git -C /opt/data/hermes-src rev-parse --short HEAD 2>/dev/null" || echo none)"
  if [ "$remote" = "none" ]; then
    printf '  hermes sha:  %s — running bundled image binary\n' "$(yellow "no side-load")"
    [ "$worst" -lt 1 ] && worst=1
  elif [[ "$remote" == "$pinned"* || "$pinned" == "$remote"* ]]; then
    printf '  hermes sha:  %s (%s)\n' "$remote" "$(green "matches pin $pinned")"
  else
    printf '  hermes sha:  %s (want %s) %s\n' "$remote" "$pinned" "$(yellow drift)"
    [ "$worst" -lt 1 ] && worst=1
  fi

  # Auth status for OAuth providers in pinned-versions.yaml
  local providers
  providers="$(yq -r '.oauth.ports | keys | .[]' "$PINS" 2>/dev/null || true)"
  if [ -n "$providers" ]; then
    while IFS= read -r prov; do
      local astatus
      astatus="$(ssh "$ssh" "docker exec $container su -s /bin/sh hermes -c '/opt/data/bin/hermes auth status $prov' 2>/dev/null | head -1" || echo unknown)"
      if printf '%s' "$astatus" | grep -q 'logged in'; then
        printf '  auth %-12s %s\n' "$prov:" "$(green "$astatus")"
      else
        printf '  auth %-12s %s\n' "$prov:" "$(yellow "$astatus")"
        [ "$worst" -lt 1 ] && worst=1
      fi
    done <<< "$providers"
  fi

  # Recent Telegram connection in gateway.log
  local tg_last
  tg_last="$(ssh "$ssh" "docker exec $container tail -n 200 /opt/data/logs/gateway.log 2>/dev/null | grep -E '\\[Telegram\\] Connected|telegram connected' | tail -1" || true)"
  if [ -n "$tg_last" ]; then
    printf '  telegram:    %s %s\n' "$(green seen)" "$tg_last"
  else
    printf '  telegram:    %s\n' "$(yellow "no recent connect line in last 200 log lines")"
  fi
}

if [ $# -ge 1 ]; then
  check_agent "$1"
else
  for a in $(yq -r '.agents | keys | .[]' "$INVENTORY"); do
    check_agent "$a"
  done
fi

printf '\n'
case "$worst" in
  0) printf '%s\n' "$(green 'ALL GREEN')" ;;
  1) printf '%s\n' "$(yellow 'WARNINGS PRESENT')"; exit 1 ;;
  2) printf '%s\n' "$(red 'FAILURES PRESENT')"; exit 2 ;;
esac
