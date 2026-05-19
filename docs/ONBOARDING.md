# Onboarding a new agent

End-to-end walkthrough for spinning up a new Hermes agent on an existing host. If this is your *first* agent (you just cloned this repo), see `SETUP.md` at the repo root for the bigger picture; this document focuses on the per-agent provisioning step itself.

## Prerequisites

- The target host is in `inventory.yaml`.
- You have SSH access to the host as the user listed in `inventory.yaml`.
- You have a Telegram bot token (or the willingness to make one with `@BotFather` later).
- You have a model provider account ready (xAI SuperGrok / OpenAI / Anthropic / etc.).

## Step 1 — Scaffold

From the repo root:

```bash
lib/new_agent.sh <name> --host <host-key>
```

This creates `agents/<name>/` with a compose file, env template, start.sh, config.partial.yaml, and README.md, and adds an entry to `inventory.yaml`. Nothing has touched the host yet.

Review the diff and commit:

```bash
git add agents/<name> inventory.yaml
git commit -m "agent: scaffold <name>"
```

## Step 2 — Provide secrets

The agent needs an `ADMIN_USERNAME` and `ADMIN_PASSWORD` for the ttyd web TUI's basic auth. Per the project's secret-management policy these never live in this repo.

For now you'll provide them as local environment variables when running `apply.sh`:

```bash
export HERMES_ADMIN_USERNAME='<pick a username>'
export HERMES_ADMIN_PASSWORD='<pick a strong password>'
```

`apply.sh` will render those into `<project_dir>/.env` on the host at apply time.

## Step 3 — Apply

```bash
lib/apply.sh <name>
```

This will:

1. SSH to the host.
2. Create `/docker/hermes-agent-<name>/` and `/docker/hermes-agent-<name>/data/`.
3. Render `.env` from the env vars above.
4. Copy `docker-compose.yml` and `start.sh` into place.
5. `docker compose up -d` — container starts, gateway runs on the bundled Hermes (no specialist tools yet).
6. Run `side_load.sh` to install the pinned upstream Hermes; restart so the gateway picks it up.
7. Apply `config.partial.yaml` — sets model defaults etc.

Watch the output for any errors. Should take under a minute end-to-end.

## Step 4 — OAuth into your model provider

If using xAI SuperGrok:

```bash
lib/oauth_login.sh <name> xai-oauth
```

The script prints an authorization URL. Open it in your browser, sign in, approve. The script polls until completion, then verifies with `hermes auth status xai-oauth`.

For other providers (OpenAI Codex, Anthropic, etc.), use the appropriate `hermes auth add <provider>` command — most are well documented in the Hermes docs at <https://hermes-agent.nousresearch.com/docs/integrations/providers>.

## Step 5 — Hook up Telegram

Create a Telegram bot with `@BotFather`:

```
/newbot
<bot display name>
<bot username, must end with "bot">
```

Copy the bot token. Then in the agent's web TUI (open `https://hermes-agent-<name>.<TRAEFIK_HOST>/` in a browser; use ADMIN_USERNAME/ADMIN_PASSWORD), run:

```
hermes auth add telegram
```

Paste the token when prompted. The gateway will pick up the new credential within ~30s and start polling Telegram.

DM the new bot to verify it responds.

## Step 6 — Verify

```bash
lib/doctor.sh <name>
```

You should see all green (for the providers you configured). If not, see `RUNBOOK.md` → "Debug agent isn't responding to Telegram messages".

## What's next

- Customize the agent's persona by editing `agents/<name>/SOUL.md` and `agents/<name>/personalities/<persona>.md`, then `lib/apply.sh <name>`.
- Add per-channel Telegram prompts via `agents/<name>/config.partial.yaml` → `telegram.channel_prompts`.
- Wire up additional providers (`hermes auth add <provider>` in the web TUI).
- Add specialists by dropping more `personalities/<name>.md` files and updating the orchestrator's prompt to enumerate them.
