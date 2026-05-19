#!/usr/bin/env bash
# Scaffold a new agent: create agents/<name>/ from templates and add it
# to inventory.yaml. Does NOT touch any host — review the diff and run
# `lib/apply.sh <name>` to provision.
#
# Usage:
#   lib/new_agent.sh <name> [--host <inventory-host-key>] [--role <free-form>]
#
# Example:
#   lib/new_agent.sh research --host hostinger-vps-1 --role research

set -euo pipefail

# shellcheck source=lib/_lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
require_yq

name=""
host=""
role="generic"

while [ $# -gt 0 ]; do
  case "$1" in
    --host)  host="$2"; shift 2 ;;
    --role)  role="$2"; shift 2 ;;
    -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
    -*) die "unknown flag: $1" ;;
    *)  [ -z "$name" ] && name="$1" || die "unexpected argument: $1"; shift ;;
  esac
done

[ -n "$name" ] || die "missing agent name. usage: $0 <name> [--host <key>] [--role <tag>]"

# Validate name: alphanumeric + dash, 2-32 chars
if ! [[ "$name" =~ ^[a-z][a-z0-9-]{1,31}$ ]]; then
  die "invalid agent name '$name' (must be lowercase, start with a letter, [a-z0-9-], 2-32 chars)"
fi

agent_dir="${REPO_ROOT}/agents/${name}"
[ ! -e "$agent_dir" ] || die "agent dir already exists: $agent_dir"

# Determine host: if not specified and only one host exists, use it.
if [ -z "$host" ]; then
  hosts="$(yq -r '.hosts | keys | .[]' "$INVENTORY")"
  count="$(printf '%s\n' "$hosts" | wc -l | tr -d ' ')"
  if [ "$count" = "1" ]; then
    host="$hosts"
    info "defaulting to only host in inventory: $host"
  else
    die "multiple hosts in inventory; pass --host explicitly. Available:
$hosts"
  fi
fi

# Validate host exists
if ! yq -e ".hosts.${host}" "$INVENTORY" >/dev/null; then
  die "host '$host' not found in inventory.yaml"
fi

traefik_host="$(yq -r ".hosts.${host}.traefik_host" "$INVENTORY")"

mkdir -p "$agent_dir"

# 1. docker-compose.yml from template (no substitutions needed; ${VAR} is read at runtime)
cp "${REPO_ROOT}/templates/agent.docker-compose.yml" "${agent_dir}/docker-compose.yml"

# 2. .env.template with traefik host substituted in
sed "s|__TRAEFIK_HOST__|${traefik_host}|g" \
  "${REPO_ROOT}/templates/agent.env.template" > "${agent_dir}/.env.template"

# 3. start.sh from canonical template
cp "${REPO_ROOT}/templates/start.sh" "${agent_dir}/start.sh"
chmod 755 "${agent_dir}/start.sh"

# 4. config.partial.yaml seeded with model defaults (matching pin)
cat > "${agent_dir}/config.partial.yaml" <<EOF
# Managed slice of /opt/data/config.yaml for the ${name} agent.
# lib/apply.sh applies these via \`hermes config set <key> <value>\`.

model:
  default: grok-4.3
  provider: xai-oauth
  base_url: https://api.x.ai/v1

memory:
  memory_enabled: true
  user_profile_enabled: true

timezone: America/Los_Angeles
EOF

# 5. README.md stub
cat > "${agent_dir}/README.md" <<EOF
# ${name}

Hermes agent. Runs in \`hermes-agent-${name}-hermes-agent-1\` on \`${host}\`.

## Endpoints

- Web TUI: \`https://hermes-agent-${name}.${traefik_host}/\` (basic auth via \`ADMIN_USERNAME\` / \`ADMIN_PASSWORD\`)
- Telegram: bot configured in agent's \`auth.json\` (managed via \`hermes auth\`)

## Active model

See \`config.partial.yaml\`.

## Provisioning

\`\`\`bash
lib/apply.sh ${name}
lib/oauth_login.sh ${name} xai-oauth   # log into SuperGrok
\`\`\`
EOF

# 6. inventory.yaml entry
yq -i ".agents.${name} = {
  \"host\": \"${host}\",
  \"role\": \"${role}\",
  \"capabilities\": [\"telegram\", \"kanban\", \"memory\"],
  \"grok\": true
}" "$INVENTORY"

info "scaffolded agents/${name}/"
printf '\n'
info "next steps:"
cat <<EOF
  1. Review the generated files:
       agents/${name}/docker-compose.yml
       agents/${name}/.env.template
       agents/${name}/start.sh
       agents/${name}/config.partial.yaml
       agents/${name}/README.md

  2. Provision ADMIN_USERNAME and ADMIN_PASSWORD as GitHub Actions secrets
     (or set via your local env at apply time). The deploy workflow will
     render the .env on the host from those secrets.

  3. Run: lib/apply.sh ${name}
     This will:
       - Create /docker/hermes-agent-${name}/ on ${host}
       - Render the .env from secrets
       - docker compose up -d
       - Side-load Hermes at the pinned SHA
       - Apply config.partial.yaml settings

  4. Run: lib/oauth_login.sh ${name} xai-oauth
     This will walk you through SuperGrok login.

  5. Hook up a Telegram bot:
       hermes auth add telegram   (run in the container's web TUI)
EOF
