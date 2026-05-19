# AGENTS.md

This file is auto-loaded by Claude Code (and similar agents) when they operate in this repository.

## Primary skill

When the user wants to set up, evolve, or troubleshoot their Hermes agent, **read and follow `.claude/skills/hermes-fleet-setup/SKILL.md` immediately**. That skill is the source of truth for every operational procedure in this repo.

Do not skip it. Do not summarize from these files yourself. The skill exists because it has tested-in-production sequencing, gotchas, and conversational patterns that aren't captured anywhere else.

## What this repo is

A declarative fleet manager for [Hermes Agent](https://github.com/NousResearch/hermes-agent) deployments running on Hostinger VPSes. The user forked it from `hermes-fleet-starter` to set up their own personal AI assistant.

See `README.md` for the high-level orientation, `SETUP.md` for the human-runnable playbook, and `docs/` for the rest.

## Core constraints (apply across all sessions in this repo)

- **No secrets in the repo.** `.env*` files and credentials never get committed. Anything secret-shaped flows through env vars or stays on the user's VPS.
- **Don't push to git unless asked.** The user reviews locally first.
- **Don't run destructive operations without confirmation.** "Destructive" includes decommissioning agents, removing volumes, force-pulling images, or anything that loses agent memory / kanban / sessions.
- **Always run `lib/apply.sh <agent> --dry` before `lib/apply.sh <agent>`** for any non-trivial change. Show the user the dry-run output first.
- **Use `lib/doctor.sh` before guessing** when something seems wrong. It surfaces the actual broken surface in seconds.
