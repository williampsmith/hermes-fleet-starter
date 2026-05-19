#!/usr/bin/env bash
# Reconcile the desired state from this repo onto an agent's host.
#
# Operates in two phases:
#
#   PHASE A — Bootstrap (only if the agent doesn't yet exist on the host):
#     1. Create /docker/hermes-agent-<agent>/ and data/, data/bin/ subdirs.
#     2. Render .env from $HERMES_ADMIN_USERNAME and $HERMES_ADMIN_PASSWORD
#        (which can come from your local env, or from GitHub Actions secrets
#        when this script runs in CI).
#     3. Copy docker-compose.yml and start.sh.
#     4. `docker compose up -d` — first launch on the bundled image binary.
#
#   PHASE B — Reconcile (always):
#     1. compose file matches agents/<agent>/docker-compose.yml
#     2. start.sh matches agents/<agent>/start.sh
#     3. Hermes side-loaded at the pinned SHA
#     4. config.partial.yaml leaves applied via `hermes config set`
#     5. agents/<agent>/personalities/*.md → agent.personalities.<name>
#        and agent.system_prompt = agent.personalities[display.personality]
#     6. agents/<agent>/SOUL.md → /opt/data/SOUL.md (if present)
#     7. Restart container only if any of the above changed
#
# What this does NOT touch:
#   - /opt/data/auth.json (use lib/oauth_login.sh)
#   - /opt/data/memories/, sessions/, kanban.db, plans/
#
# Usage:
#   lib/apply.sh <agent>                 # apply, restart only if needed
#   lib/apply.sh <agent> --dry           # show what would change
#   lib/apply.sh <agent> --force-restart # apply and force a restart

set -euo pipefail

# shellcheck source=lib/_lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
require_yq

agent="${1:-}"
mode="${2:-apply}"
[ -n "$agent" ] || die "usage: $0 <agent> [--dry|--force-restart]"

agent_dir="${REPO_ROOT}/agents/${agent}"
[ -d "$agent_dir" ] || die "agent dir not found: $agent_dir"

ssh="$(agent_ssh_target "$agent")"
project_dir="$(agent_project_dir "$agent")"
container="$(agent_container_name "$agent")"
host_key="$(agent_host "$agent")"
traefik_host="$(yq -r ".hosts.${host_key}.traefik_host" "$INVENTORY")"
sha="$(pinned_sha)"

dry=0
force_restart=0
case "$mode" in
  --dry|-n) dry=1 ;;
  --force-restart) force_restart=1 ;;
  apply|"") ;;
  *) die "unknown mode: $mode" ;;
esac

info "reconciling $agent (host: $ssh, project: $project_dir)"

#=======================================================================
# PHASE A: Bootstrap if missing
#=======================================================================
exists="$(ssh "$ssh" "[ -d $project_dir ] && echo y || echo n")"
if [ "$exists" = "n" ]; then
  info "bootstrap: $project_dir does not exist on host"
  : "${HERMES_ADMIN_USERNAME:?set HERMES_ADMIN_USERNAME in your environment for first-time provisioning}"
  : "${HERMES_ADMIN_PASSWORD:?set HERMES_ADMIN_PASSWORD in your environment for first-time provisioning}"

  if [ "$dry" -eq 1 ]; then
    info "(dry) would create $project_dir, render .env, copy compose+start.sh, docker compose up -d"
  else
    ssh "$ssh" "mkdir -p $project_dir/data/bin $project_dir/data/logs"
    ssh "$ssh" "chown -R 10000:10000 $project_dir/data 2>/dev/null || true"

    # Render .env on the host (kept off-repo; secrets come from env vars).
    ssh "$ssh" "cat > $project_dir/.env" <<EOF
ADMIN_USERNAME=$HERMES_ADMIN_USERNAME
ADMIN_PASSWORD=$HERMES_ADMIN_PASSWORD
TRAEFIK_HOST=$traefik_host
EOF
    ssh "$ssh" "chmod 600 $project_dir/.env"

    # Copy compose + start.sh BEFORE first up so the entrypoint override
    # is in place on first launch.
    scp -q "$agent_dir/docker-compose.yml" "${ssh}:${project_dir}/docker-compose.yml"
    scp -q "$agent_dir/start.sh"           "${ssh}:${project_dir}/data/bin/start.sh"
    ssh "$ssh" "chmod 755 $project_dir/data/bin/start.sh"

    info "bootstrap: docker compose up -d"
    ssh "$ssh" "cd $project_dir && docker compose up -d"
    sleep 8
  fi
fi

#=======================================================================
# PHASE B: Reconcile
#=======================================================================

#-----------------------------------------------------------------------
# B.1 — docker-compose.yml
#-----------------------------------------------------------------------
local_compose="$agent_dir/docker-compose.yml"
remote_compose_diff="$(ssh "$ssh" "cat $project_dir/docker-compose.yml 2>/dev/null" | diff -u - "$local_compose" || true)"
if [ -z "$remote_compose_diff" ]; then
  info "compose: in sync"
  compose_dirty=0
else
  warn "compose: out of sync"
  printf '%s\n' "$remote_compose_diff"
  compose_dirty=1
  if [ "$dry" -eq 0 ]; then
    scp -q "$local_compose" "${ssh}:${project_dir}/docker-compose.yml"
  fi
fi

#-----------------------------------------------------------------------
# B.2 — start.sh
#-----------------------------------------------------------------------
local_start="$agent_dir/start.sh"
remote_start_path="${project_dir}/data/bin/start.sh"
remote_start_diff="$(ssh "$ssh" "cat $remote_start_path 2>/dev/null" | diff -u - "$local_start" || true)"
if [ -z "$remote_start_diff" ]; then
  info "start.sh: in sync"
  start_dirty=0
else
  warn "start.sh: out of sync"
  printf '%s\n' "$remote_start_diff"
  start_dirty=1
  if [ "$dry" -eq 0 ]; then
    ssh "$ssh" "mkdir -p $(dirname "$remote_start_path")"
    scp -q "$local_start" "${ssh}:${remote_start_path}"
    ssh "$ssh" "chmod 755 $remote_start_path"
  fi
fi

#-----------------------------------------------------------------------
# B.3 — Hermes pinned SHA in /opt/data/hermes-src
#-----------------------------------------------------------------------
remote_sha="$(ssh "$ssh" "docker exec --user hermes $container git -C /opt/data/hermes-src rev-parse --short HEAD 2>/dev/null" || echo "none")"
# Prefix-match: git's --short length is dynamic, so 9818b9a1 may render as
# 9818b9a1a in a repo with more commits. Treat any prefix match as "in sync".
if [ "$remote_sha" != "none" ] && [[ "$remote_sha" == "$sha"* || "$sha" == "$remote_sha"* ]]; then
  info "hermes SHA: $remote_sha (matches pin $sha)"
  sha_dirty=0
else
  warn "hermes SHA: have='$remote_sha' want='$sha'"
  sha_dirty=1
  if [ "$dry" -eq 0 ]; then
    "${REPO_ROOT}/lib/side_load.sh" "$agent"
  fi
fi

#-----------------------------------------------------------------------
# B.4 — config.partial.yaml → `hermes config set` for each leaf scalar
#-----------------------------------------------------------------------
config_partial="$agent_dir/config.partial.yaml"
if [ -f "$config_partial" ]; then
  # Convert YAML → JSON via yq (already required), then walk in Python with stdlib only.
  # Avoids depending on PyYAML, which the system python3 on macOS often lacks.
  flat="$(yq -o=json '.' "$config_partial" | python3 -c '
import sys, json
def fmt(v):
    if isinstance(v, bool): return "true" if v else "false"
    if v is None: return ""
    if isinstance(v, list): return ",".join(str(x) for x in v)
    return str(v)
def walk(prefix, node):
    if isinstance(node, dict):
        for k, v in node.items(): walk(prefix + [k], v)
    else:
        print(".".join(prefix) + "=" + fmt(node))
walk([], json.load(sys.stdin) or {})
')"
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    key="${line%%=*}"
    val="${line#*=}"
    if [ "$dry" -eq 1 ]; then
      info "(dry) hermes config set $key '$val'"
    else
      # shellcheck disable=SC2029
      ssh "$ssh" "docker exec $container su -s /bin/sh hermes -c \"/opt/data/bin/hermes config set $key '$val'\"" >/dev/null
    fi
  done <<< "$flat"
  info "config.partial.yaml: applied"
fi

#-----------------------------------------------------------------------
# B.5 — personalities/*.md → agent.personalities.<name> + system_prompt
#-----------------------------------------------------------------------
personalities_dir="$agent_dir/personalities"
personalities_dirty=0
if [ -d "$personalities_dir" ] && [ -n "$(ls -1 "$personalities_dir"/*.md 2>/dev/null || true)" ]; then
  # Pull the active personality name out of config.partial.yaml.
  # Falls back to "default" if no display.personality is declared.
  active_pers="$(yq -r '.display.personality // "default"' "$config_partial" 2>/dev/null || echo default)"

  # Build a JSON dict {name: content} of all repo personalities.
  pers_json="$(python3 - <<PY
import json, os, sys
out = {}
d = "$personalities_dir"
for f in sorted(os.listdir(d)):
    if f.endswith(".md"):
        name = f[:-3]
        with open(os.path.join(d, f)) as fh:
            out[name] = fh.read()
print(json.dumps(out))
PY
)"

  # Compare to host state and, if different or active personality content
  # differs from agent.system_prompt, apply via the side-loaded venv's
  # ruamel.yaml (preserves config.yaml comments and ordering).
  remote_check_script='
import json, sys
from ruamel.yaml import YAML
y = YAML()
with open("/opt/data/config.yaml") as f:
    cfg = y.load(f)
ag = cfg.get("agent") or {}
ps = ag.get("personalities") or {}
ps_dump = {k: str(v) for k, v in ps.items()}
sp = str(ag.get("system_prompt", ""))
print(json.dumps({"personalities": ps_dump, "system_prompt": sp}))
'
  remote_state="$(ssh "$ssh" "docker exec --user hermes $container /opt/data/hermes-src/.venv/bin/python -c '$remote_check_script'" 2>/dev/null || echo '{}')"

  drift_detected="$(python3 - "$pers_json" "$active_pers" "$remote_state" <<'PY'
import json, sys
desired = json.loads(sys.argv[1])
active = sys.argv[2]
remote = json.loads(sys.argv[3]) if sys.argv[3].strip() else {}
remote_pers = remote.get("personalities", {})
remote_sp   = remote.get("system_prompt", "")

drift = []
# Each desired personality must match exactly on host.
for name, content in desired.items():
    if remote_pers.get(name, "") != content:
        drift.append(f"personalities.{name} ({len(content)} chars desired, {len(remote_pers.get(name, ''))} on host)")
# Active personality must also match agent.system_prompt.
if active in desired and desired[active] != remote_sp:
    drift.append(f"system_prompt (active='{active}', {len(desired[active])} chars desired, {len(remote_sp)} on host)")
print("\n".join(drift))
PY
)"

  if [ -z "$drift_detected" ]; then
    info "personalities: in sync ($(echo "$pers_json" | python3 -c 'import json,sys; print(", ".join(json.load(sys.stdin).keys()))'))"
  else
    warn "personalities: out of sync"
    printf '%s\n' "$drift_detected" | sed 's/^/  /'
    personalities_dirty=1
    if [ "$dry" -eq 0 ]; then
      # Stage the JSON dict on the host via tempfile + docker cp (avoids
      # heredoc shell interpolation of $... inside personality content).
      tmp_json="$(mktemp /tmp/hermes-fleet-pers-XXXXXX.json)"
      printf '%s' "$pers_json" > "$tmp_json"
      scp -q "$tmp_json" "${ssh}:/tmp/$(basename "$tmp_json")"
      rm -f "$tmp_json"
      remote_json="/tmp/$(basename "$tmp_json")"
      ssh "$ssh" "docker cp $remote_json $container:/tmp/personalities.json && rm -f $remote_json"

      apply_script='
import json, sys
from ruamel.yaml import YAML
from ruamel.yaml.scalarstring import LiteralScalarString
active = sys.argv[1]
with open("/tmp/personalities.json") as f:
    desired = json.load(f)
y = YAML()
y.preserve_quotes = True
y.width = 4096
y.indent(mapping=2, sequence=4, offset=2)
with open("/opt/data/config.yaml") as f:
    cfg = y.load(f)
agent = cfg.setdefault("agent", {})
pers  = agent.setdefault("personalities", {})
for name, content in desired.items():
    pers[name] = LiteralScalarString(content)
if active in desired:
    agent["system_prompt"] = LiteralScalarString(desired[active])
with open("/opt/data/config.yaml", "w") as f:
    y.dump(cfg, f)
print(f"applied personalities: {sorted(desired.keys())}")
print(f"system_prompt set to: {active!r}")
'
      ssh "$ssh" "docker exec --user hermes $container /opt/data/hermes-src/.venv/bin/python -c '$apply_script' $active_pers"
      ssh "$ssh" "docker exec $container rm -f /tmp/personalities.json"
    fi
  fi
else
  info "personalities: no personalities/ dir, skipping"
fi

#-----------------------------------------------------------------------
# B.6 — SOUL.md sync
#-----------------------------------------------------------------------
local_soul="$agent_dir/SOUL.md"
soul_dirty=0
if [ -f "$local_soul" ]; then
  remote_soul_diff="$(ssh "$ssh" "docker exec $container cat /opt/data/SOUL.md 2>/dev/null" | diff -u - "$local_soul" || true)"
  if [ -z "$remote_soul_diff" ]; then
    info "SOUL.md: in sync"
  else
    warn "SOUL.md: out of sync"
    printf '%s\n' "$remote_soul_diff" | head -30
    soul_dirty=1
    if [ "$dry" -eq 0 ]; then
      # Backup the existing SOUL.md before overwriting (defensive — persona content matters).
      ssh "$ssh" "docker exec $container bash -c '
        ts=\$(date +%Y%m%d_%H%M%S)
        d=/opt/data/backups/soul-pre-apply-\${ts}
        mkdir -p \$d
        cp -a /opt/data/SOUL.md \$d/SOUL.md 2>/dev/null || true
        echo \"backup: \$d\"
      '"
      ssh "$ssh" "docker cp - $container:/opt/data/SOUL.md.tmp" < "$local_soul"
      ssh "$ssh" "docker exec $container bash -c 'mv /opt/data/SOUL.md.tmp /opt/data/SOUL.md && chown hermes:hermes /opt/data/SOUL.md'"
    fi
  fi
else
  info "SOUL.md: no agents/$agent/SOUL.md in repo, skipping"
fi

#-----------------------------------------------------------------------
# B.7 — Restart if needed
#-----------------------------------------------------------------------
need_restart=0
if [ "$compose_dirty" -eq 1 ] || [ "$start_dirty" -eq 1 ] || [ "$sha_dirty" -eq 1 ] \
   || [ "$personalities_dirty" -eq 1 ] || [ "$soul_dirty" -eq 1 ] || [ "$force_restart" -eq 1 ]; then
  need_restart=1
fi

if [ "$need_restart" -eq 1 ]; then
  if [ "$dry" -eq 1 ]; then
    info "(dry) would restart container (cd $project_dir && docker compose up -d)"
  else
    info "restarting container"
    ssh "$ssh" "cd $project_dir && docker compose up -d"
    sleep 5
    ssh "$ssh" "docker exec $container su -s /bin/sh hermes -c '/opt/data/bin/hermes gateway status'" || true
  fi
else
  info "no restart required"
fi

info "apply complete for $agent"
