# Runbook

Operational procedures, in approximate order of frequency. Replace `<agent>` with the name you used when scaffolding your agent (e.g. `assistant`).

## Health-check everything

```bash
lib/doctor.sh
```

Per-agent table covering container state, gateway status, pinned vs running Hermes SHA, OAuth provider status, and recent Telegram connect lines. Exit code: `0` green, `1` warnings, `2` failures.

## Bump Hermes version everywhere

1. Edit `pinned-versions.yaml`, set `hermes.sha` to the desired upstream commit.
2. (Optional) update the `extras` list to match upstream's pyproject changes.
3. For each affected agent:

   ```bash
   lib/apply.sh <agent>
   ```

   This runs `side_load.sh` (which rebuilds the venv at the new SHA), then restarts the container. The gateway comes back on the new binary; Telegram reconnects automatically.

4. Verify with `lib/doctor.sh`.

Rollback: `git revert <commit>` and re-run `apply.sh`.

## Switch an agent's persona / personality

The gateway's active persona has two contributing files:

| File | Loaded by | Purpose |
| --- | --- | --- |
| `/opt/data/SOUL.md` | `agent/prompt_builder.py:load_soul_md()` at every request | Identity / who I am |
| `agent.system_prompt` in `/opt/data/config.yaml` | `gateway/run.py:_load_ephemeral_system_prompt()` at gateway startup | Operational instructions / how I behave |

There is also `agent.personalities.<name>` (a registry of named system prompts) and `display.personality: <name>` (CLI selector). A personality becomes active for the gateway only when its content is copied into `agent.system_prompt`.

`lib/apply.sh` handles all of this declaratively from the repo. To switch personas:

```bash
# 1. Edit / add persona files in the repo:
#      agents/<agent>/SOUL.md                            (identity)
#      agents/<agent>/personalities/<name>.md            (system prompt)
#      agents/<agent>/config.partial.yaml: display.personality = <name>

# 2. Apply.
lib/apply.sh <agent>

# 3. Telegram /reset (in the bot DM) so the new system prompt takes effect
#    immediately for the in-flight session. Without this, the old session's
#    cached prompt persists until natural session expiry.

# 4. Verify.
lib/doctor.sh <agent>
```

`apply.sh` snapshots the existing SOUL.md to `/opt/data/backups/soul-pre-apply-<ts>/` before overwriting, and restarts the container only if any persona-affecting file changed.

### Rollback

```bash
# Repo rollback:
git revert <commit>
lib/apply.sh <agent>
```

## Add an OAuth credential to an agent

```bash
lib/oauth_login.sh <agent> <provider>
```

Currently supported `<provider>` values: `xai-oauth`. To add more, extend `pinned-versions.yaml#oauth.ports`.

For non-loopback flows (API key paste, device code), use `hermes auth add <provider> --type api-key` directly in the container's web TUI.

## Restart a stuck gateway

```bash
ssh root@<host>
docker exec hermes-agent-<agent>-hermes-agent-1 \
  su -s /bin/sh hermes -c '/opt/data/bin/hermes gateway stop'
docker exec -d hermes-agent-<agent>-hermes-agent-1 \
  su -s /bin/sh hermes -c \
  "exec /opt/data/bin/hermes gateway run --accept-hooks" \
  >>/opt/data/logs/gateway.log 2>&1
```

Or just `docker compose restart` — the container's entrypoint (`/opt/data/bin/start.sh`) relaunches the gateway.

## Take a one-off backup before a risky change

```bash
ssh root@<host> 'docker exec hermes-agent-<agent>-hermes-agent-1 bash -c "
  TS=\$(date +%Y%m%d_%H%M%S)
  D=/opt/data/backups/manual-\${TS}
  mkdir -p \$D
  cp -a /opt/data/auth.json \$D/
  cp -a /opt/data/config.yaml \$D/
  cp -a /opt/data/kanban.db \$D/
  cp -a /opt/data/.env \$D/ 2>/dev/null || true
  tar --exclude=backups --exclude=cache --exclude=models_dev_cache.json \
      -czf \$D/data.tgz -C /opt/data .
  echo \$D
"'
```

## Provision a new agent

```bash
lib/new_agent.sh <name> --host <host-key>
git diff
git add . && git commit -m "agent: scaffold $NAME"

# Then on the host:
lib/apply.sh <name>           # creates /docker/hermes-agent-<name>/, up -d, side-load
lib/oauth_login.sh <name> xai-oauth
```

Telegram bot setup (one-time per agent): create a bot with `@BotFather`, then in the agent's web TUI run `hermes auth add telegram` and paste the token.

See `docs/ONBOARDING.md` for the full walkthrough.

## Decommission an agent

```bash
ssh <host>
cd /docker/hermes-agent-<name>
docker compose down --remove-orphans
cd / && rm -rf /docker/hermes-agent-<name>

# Then in this repo:
rm -rf agents/<name>
yq -i 'del(.agents.<name>)' inventory.yaml
git add . && git commit -m "agent: decommission $NAME"
```

## Browser backend (Camofox) — verify and troubleshoot

If you've added the `camofox` sibling service to your agent's `docker-compose.yml`, Hermes routes browser tool calls through it via `CAMOFOX_URL=http://camofox:9377`.

```bash
# Is Hermes seeing the env var?
ssh root@<host> 'docker exec hermes-agent-<agent>-hermes-agent-1 printenv CAMOFOX_URL'

# Is Hermes' is_camofox_mode() returning true?
ssh root@<host> 'docker exec hermes-agent-<agent>-hermes-agent-1 /opt/data/hermes-src/.venv/bin/python -c "
import sys; sys.path.insert(0, \"/opt/data/hermes-src\")
from tools.browser_camofox import is_camofox_mode, get_camofox_url
print(\"url:\", get_camofox_url())
print(\"mode:\", is_camofox_mode())
"'

# Is Camofox itself healthy?
ssh root@<host> 'docker exec hermes-agent-<agent>-hermes-agent-1 curl -sS --max-time 5 http://camofox:9377/health'
# Expected: {"ok":true,"engine":"camoufox","browserConnected":true,"browserRunning":true,...}
```

If `/health` returns `ok:false` with `recovering:true`, the Camoufox launch failed and is in a backoff loop. Common causes: image-internal Camoufox download interrupted (delete the `camofox_cache` volume and recreate to redownload), Xvfb couldn't start, or Camoufox crashed at startup. Inspect `docker logs` for the actual error.

## Debug "agent isn't responding to Telegram messages"

1. `lib/doctor.sh <agent>` — does it show telegram connected and gateway running?
2. If `gateway: ✗` — check `data/logs/gateway.log` on the host; usually the model API returned an error (rate limit, auth expired).
3. If telegram has no recent connect line — the gateway might be in a connect loop. Check log for telegram-side errors. Usually fixed by restart.
4. If gateway is up and telegram is connected but messages still don't get responses:
   - Try sending a message and watching `data/logs/gateway.log` in real-time. If you see `inbound message:` but no `response ready:` shortly after, the agent is stuck in a long tool call or the model is rate-limited.
   - If you don't see `inbound message:` at all, the bot isn't actually receiving updates. Likely a Telegram bot token issue — verify with `curl https://api.telegram.org/bot<TOKEN>/getMe`.

## Check OAuth token expiry / refresh

```bash
ssh <host>
docker exec <container> su -s /bin/sh hermes -c '/opt/data/bin/hermes doctor 2>&1' | grep -A1 'Auth Providers'
```

For `xai-oauth` specifically, refresh happens automatically. If you see "invalid_grant", run `lib/oauth_login.sh <agent> xai-oauth` to re-auth.

## What lives where (cheat sheet)

| Concern | Location |
| --- | --- |
| Hermes binary the gateway runs | `/opt/data/hermes-src/.venv/bin/hermes` |
| Bundled fallback Hermes | `/opt/hermes/.venv/bin/hermes` |
| Entrypoint override | `/opt/data/bin/start.sh` |
| Auth (all providers) | `/opt/data/auth.json` |
| Config | `/opt/data/config.yaml` |
| Memories | `/opt/data/memories/` |
| Sessions | `/opt/data/sessions/` |
| Kanban | `/opt/data/kanban.db` |
| Cron jobs | `/opt/data/cron/` |
| Gateway logs | `/opt/data/logs/gateway.log` |
| Backups (host-side) | `/opt/data/backups/` |
