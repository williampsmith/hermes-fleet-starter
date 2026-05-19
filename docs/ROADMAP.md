# Roadmap

Things this starter doesn't do yet but might be worth adding once you have your agent running. None of these are required for the basic setup.

## 1. CI deploy workflow

**Trigger:** You're tired of running `lib/apply.sh` manually on every Hermes pin bump.

**Shape:**

- `.github/workflows/deploy.yml` triggered on push to `main`. Detects which `agents/<name>/` paths changed and runs `lib/apply.sh` only for affected agents.
- SSH key in `secrets.SSH_DEPLOY_KEY`, `HERMES_ADMIN_USERNAME` and `HERMES_ADMIN_PASSWORD` in repo secrets.
- `.github/workflows/lint.yml` running shellcheck on `lib/*.sh` and `templates/start.sh`, plus yamllint and `lib/apply.sh <agent> --dry` (without SSH; just sanity-check scripts compile).

**Risks:** GHA SSH out is rate-limited and can be flaky on busy days; for one or two agents this is overkill. Mostly justifies itself once you have 3+ agents.

## 2. Off-host backups

**Trigger:** You've put state into the agent that you'd be sad to lose if the VPS disk failed (curated memory, important kanban tasks, custom skills).

**Shape:**

- `lib/snapshot.sh <agent>` — tarballs `/opt/data` (excluding caches), pipes to a remote S3-compatible target.
- `lib/restore.sh <agent> <snapshot-id>` — fetches and restores with safety prompts.
- `.github/workflows/nightly-snapshot.yml` cron 02:00 UTC runs snapshot for every agent.
- Retention: 7 daily, 4 weekly, 3 monthly.

**Storage:** Backblaze B2 is cheapest (~$6/TB/mo). Cloudflare R2 has no egress fees. Pick whichever you have.

**Prerequisite:** A bucket + credentials, plus one restore drill before relying on it.

## 3. Cross-agent MCP delegation

**Trigger:** You have at least two agents and want them to delegate work to each other (e.g. a "router" that DMs both bots, or a research agent that asks a code agent to run a script).

**Shape:**

- `agents/<name>/mcp.partial.yaml` declaring which other agents are MCP servers this agent can talk to.
- `lib/apply.sh` extension: writes those declarations to `/opt/data/config.yaml` → `mcp.servers`.
- Each agent exposes its own MCP server endpoint; route through Traefik.
- Capability tags in `inventory.yaml` get surfaced to the delegating agent's prompt context.

**Risks:** MCP authentication between agents is the part most likely to bite. Worth a small spike before committing to a design.

## 4. Add a `lib/decommission.sh`

Right now retiring an agent is a documented multi-step procedure (see `docs/RUNBOOK.md`). A one-liner would be friendlier:

```bash
lib/decommission.sh <agent>
```

Stops the container, removes the project dir on host, deletes `agents/<name>/` locally, removes the inventory entry, commits.

## 5. Multi-host support

The infrastructure already supports this (inventory.yaml has a `hosts:` map), it just hasn't been exercised. If you ever want one VPS for personal-use agents and another for cron-driven workers, populate a second host entry and assign agents to either.

## 6. Status page

**Trigger:** You want at-a-glance fleet health without running `lib/doctor.sh`.

**Shape:**

- A small Cloudflare Worker (or static page) that calls a `/healthz` endpoint each agent exposes.
- Or: a GitHub Action that runs `doctor.sh` every 15 minutes and publishes a JSON to GitHub Pages.

---

Items deliberately not on this roadmap:

- **Self-built Docker image from upstream Hermes.** Loses the Hostinger ttyd web TUI and panel integration; the side-load pattern is strictly better for our needs.
- **Native (non-Docker) install on the host.** Loses per-agent isolation. Side-load + bind-mount achieves the same `hermes update` experience.
- **A custom dashboard / TUI.** ttyd already does this for free, per agent.
