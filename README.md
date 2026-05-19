# hermes-fleet-starter

Personal-AI starter kit — declarative fleet management for [Hermes Agent](https://github.com/NousResearch/hermes-agent), preconfigured for a single user running on a Hostinger VPS.

This is a **template repo**. Click "Use this template" on GitHub to create your own copy, then follow `SETUP.md` (or just point your Claude Code at this repo and say "bootstrap my Hermes agent" — see "Skill-driven setup" below).

## What you get out of the box

- A `lib/apply.sh` reconciler that brings a Hermes agent up from zero on a fresh VPS in one command.
- A `lib/doctor.sh` health check that reports container, gateway, Hermes version, OAuth, and Telegram status.
- A `lib/oauth_login.sh` helper that drives loopback-OAuth flows (xAI SuperGrok, etc.) through an SSH tunnel for you.
- A `lib/new_agent.sh` scaffolder for adding more agents later.
- A `lib/side_load.sh` that pins your Hermes version to a specific upstream commit instead of waiting for the Hostinger image to ship features.
- Persona templates for an "Orchestrator + specialists" agent design (a Chief-of-Staff coordinator that delegates to focused subagent personas like `general` and `xresearch`).
- Documented procedures in `docs/` for upgrading Hermes, switching personas, rotating credentials, and decommissioning agents.

## What's NOT here (and why)

- No agent state (`MEMORY.md`, `auth.json`, kanban DB, sessions). Those live on your VPS and never enter the repo.
- No secrets. Admin credentials and bot tokens are passed via env vars at apply time.
- No personal content from previous setups. The persona files are templates with placeholders — your Claude Code (or you) fills them in during setup.

## Skill-driven setup (recommended)

This repo ships with a Claude Code skill at `.claude/skills/hermes-fleet-setup/SKILL.md`. When you run Claude Code in your clone of this repo and say something like "bootstrap my Hermes agent" or "give my agent a soul", Claude reads the skill and walks you through the entire setup interactively — including:

1. Verifying SSH access to your Hostinger VPS.
2. Conducting a SOUL.md interview (10–15 questions to elicit your agent's identity, values, tools, and tone preferences).
3. Rendering the persona templates with your answers and committing them.
4. Running the apply, OAuth login, and Telegram setup.
5. Coming back later to add specialists, upgrade Hermes, etc.

If you'd rather drive the setup manually, `SETUP.md` has the same playbook in human-runnable form.

## Quick reference (after setup)

| Task | Command |
| --- | --- |
| Bring an agent to its declared state | `lib/apply.sh <agent>` |
| Provision a new agent | `lib/new_agent.sh <name>` |
| Side-load Hermes at the pinned SHA | `lib/side_load.sh <agent>` |
| OAuth login for a provider on an agent | `lib/oauth_login.sh <agent> <provider>` |
| Health-check all agents | `lib/doctor.sh` |
| Bump Hermes version | edit `pinned-versions.yaml` → `lib/apply.sh <agent>` |
| Roll back Hermes | revert the commit, `lib/apply.sh <agent>` |

## Layout

```
agents/                  Per-agent declarative state (one dir per agent; empty until setup)
templates/               Files copied verbatim into a new agent
templates/persona/       Persona templates with {{placeholders}} the skill fills in
lib/                     Reconcilers and helper scripts
docs/                    ARCHITECTURE, ONBOARDING, RUNBOOK, CUSTOMIZATION, ROADMAP
.claude/skills/          Claude Code skills (auto-discovered when Claude is in this repo)
inventory.yaml           Hosts and agents → which host runs which agent
pinned-versions.yaml     Hermes git SHA + Python extras list
SETUP.md                 4-step playbook for first-time setup
```

## See also

- `SETUP.md` — first-time setup, 4 steps from forking to live agent
- `docs/ARCHITECTURE.md` — how the side-load works and why
- `docs/ONBOARDING.md` — provisioning a per-agent (after the host is set up)
- `docs/CUSTOMIZATION.md` — SOUL.md interview reference + persona-template field guide
- `docs/RUNBOOK.md` — operational procedures (upgrade, rollback, troubleshoot)
- `docs/ROADMAP.md` — planned next steps and deferred work

## Provenance

This repo was extracted from a working `hermes-fleet` deployment, sanitized for downstream forks. Personal content, agent state, and host-specific identifiers were stripped. Bug reports for the templates and lib scripts welcome at the upstream repo.
