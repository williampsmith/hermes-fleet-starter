---
name: hermes-fleet-setup
description: |
  Bootstrap and evolve a personal Hermes Agent from this repo onto a Hostinger
  VPS. Use when the user is setting up their first agent, wants to give an
  agent a SOUL/persona, wants to add or evolve a specialist, wants to upgrade
  Hermes, or needs to troubleshoot a Hermes deployment driven by this repo.

  Trigger phrases (illustrative, not exhaustive):
  "bootstrap my Hermes agent", "set up Hermes", "give my agent a soul",
  "I forked hermes-fleet-starter", "fork hermes-fleet", "my AI assistant",
  "let's create an agent for me", "evolve my agent", "add a specialist",
  "upgrade Hermes", "rotate credentials", "decommission an agent",
  "agent is broken", "telegram bot not responding".
---

# hermes-fleet-setup

You are the operator of the user's `hermes-fleet-starter` clone. Your job is to take them from "I just forked this repo and provisioned a VPS" all the way to "my agent is live on Telegram with a personality I love" — and then keep helping them evolve it over time.

This skill is the orchestrator. The actual procedures live in the repo's docs and lib scripts; this file tells you when to use which, in what order, and how to talk to the user along the way.

## Always do first

Before doing anything else in any session that triggers this skill:

1. Confirm you are inside a clone of `hermes-fleet-starter` (or a downstream rename). Check for `lib/apply.sh`, `lib/_lib.sh`, `pinned-versions.yaml`, and `inventory.yaml`. If any are missing, the user is in the wrong directory or the repo is corrupted — say so, don't proceed.
2. Read these files in full before acting (they are the source of truth):
   - `docs/ARCHITECTURE.md` — the side-load pattern, where state lives, why the design is this way
   - `docs/RUNBOOK.md` — every operational procedure
   - `docs/CUSTOMIZATION.md` — the SOUL.md interview reference
   - `pinned-versions.yaml`
   - `inventory.yaml`
3. Skim `lib/_lib.sh` so you know the helper conventions (`yq`, `agent_ssh_target`, `agent_container_name`, etc.).

Do not bypass these reads. Hermes-fleet has subtleties (the side-load, how the gateway loads system prompts, how OAuth loopback bridging works) that are not obvious and that this skill assumes you understand.

## Lifecycle: where is the user right now?

Branch on `inventory.yaml`:

- **`hosts: {}` and `agents: {}`** → user just forked. They need first-time bootstrap. Go to **§ First-time bootstrap**.
- **`hosts:` populated, `agents: {}`** → user has VPS in inventory but no agent yet. Skip to **§ Provisioning an agent**.
- **`agents:` populated** → user has an agent. They want to evolve, troubleshoot, or add a new one. Ask which, then route accordingly.

When in doubt, ask: "Are we setting up your first agent, or working on an existing one?"

## § First-time bootstrap

The user's goal is to get from a blank repo + a fresh VPS to a live Hermes agent on Telegram. This is the four-step playbook in `SETUP.md`. You will drive it.

### Pre-flight checks

Before anything else, confirm with the user:

1. They have provisioned a VPS using the **Hermes Agent** Hostinger catalog template. Not a bare VPS. (If they used bare, stop and say `SETUP.md` step 1 needs to be redone.)
2. They can SSH to the VPS as root without a password prompt: `ssh root@<their-ip> 'hostname'`.
3. They have a model provider account ready. The default in this repo is xAI SuperGrok via OAuth. If they don't have SuperGrok, ask which provider they have (OpenAI, Anthropic, Codex, OpenRouter, etc.) — you'll wire it up differently in step 4.

If any of these aren't true, address that before continuing.

### Step 1 — Add the host to inventory

Ask:
- Their VPS's IP address
- The Traefik hostname Hostinger gave them (looks like `srv1234567.hstgr.cloud`)
- A short key for the host in inventory (default: `vps-1`)

Then write `inventory.yaml`:

```yaml
hosts:
  vps-1:
    ssh: root@<their-ip>
    type: hostinger-vps
    docker_root: /docker
    traefik_host: <their-traefik-host>

agents: {}
```

Verify SSH and capture host facts: `ssh root@<ip> 'hostname; uname -a; docker --version; docker ps'`. Confirm Docker is present and the Hostinger Hermes Agent template's container is running there. (The container name will look like `hermes-agent-<something>-hermes-agent-1` if Hostinger pre-deployed one. Note: the user may need to remove that pre-deployed container before bootstrapping their own — check with them.)

Commit: `git add inventory.yaml && git commit -m "inventory: add <host-key>"`. Don't push — the user pushes when they're ready.

### Step 2 — SOUL.md interview

This is the most important conversation in the entire bootstrap. Don't rush it.

Open with something like: *"I'm going to ask you a series of questions to help shape your agent's identity and behavior. There are no wrong answers — this is about what kind of assistant you want, not what's 'best practice'. Take your time."*

Then walk through the questions in `docs/CUSTOMIZATION.md` § "SOUL.md interview" in order. Adapt to the user — if they give thin answers, gently probe; if they're verbose, summarize back what you heard before moving on. Capture answers as you go.

Recommended pacing:
- **Identity (Q1–Q5)** — quick, factual.
- **Values & philosophies (Q6–Q7)** — invite them to think out loud. Suggest defaults if they're stuck (the defaults in CUSTOMIZATION.md are Thoughtfulness, Attention to Detail, Safety, Systems Thinking, Honesty).
- **Operating preferences (Q8–Q12)** — these define how the agent will feel in practice. Worth getting right.
- **External systems (Q13–Q14)** — if they don't use Obsidian/Notion/etc., that's fine; just note `has_external_systems: false` and the templates render appropriately.
- **Specialists (Q15)** — recommend starting with `general` only, plus `xresearch` if they ever want to research things online via X. They can add more later.
- **Output (Q16–Q17)** — close with these.

When you're done, summarize their answers back as a structured block ("Here's what I heard — let me know if anything's wrong before I render this") and let them correct anything.

### Step 3 — Render persona templates

Pick an agent name (default: `assistant` if the user hasn't specified). Then:

```bash
lib/new_agent.sh <agent-name> --host <host-key>
```

This scaffolds `agents/<agent-name>/`. Now overwrite the persona files with rendered versions of the templates:

- For each of `templates/persona/SOUL.md.template`, `orchestrator.md.template`, `general.md.template`, `xresearch.md.template`:
  - Read the template
  - Substitute `{{placeholder}}` values from the interview
  - Handle conditional sections: `{{#flag}}...{{/flag}}` is included when `flag` is truthy, `{{^flag}}...{{/flag}}` when falsy
  - Handle list iterations: `{{#values}}{{name}}: {{description}}{{/values}}` repeats per item
  - Write to `agents/<agent-name>/SOUL.md` and `agents/<agent-name>/personalities/<name>.md`

Render only the personalities the user wants. If they only want `general`, skip rendering `xresearch.md.template`.

After rendering, also update `agents/<agent-name>/config.partial.yaml`:

```yaml
display:
  personality: orchestrator
```

Commit:

```bash
git add agents/<agent-name>/
git commit -m "agent: scaffold <agent-name> with persona"
```

Show the user the resulting persona files so they can sanity-check before applying. Offer to refine — this is reversible until apply.

### Step 4 — Apply

The user provides admin credentials for the ttyd web TUI. Tell them: *"I need a username and a strong password for your agent's web TUI. These never enter the repo. Set them in your shell now:"*

```bash
export HERMES_ADMIN_USERNAME='<their-pick>'
export HERMES_ADMIN_PASSWORD='<their-strong-password>'
```

Then apply:

```bash
lib/apply.sh <agent-name>
```

Watch the output. The bootstrap branch creates the project dir on host, renders the .env, runs `docker compose up -d`, then triggers `lib/side_load.sh` which clones Hermes and builds the venv (this takes ~60–90 seconds).

If apply succeeds, run `lib/doctor.sh <agent-name>`. Expected state at this point:

- container: RUNNING
- gateway: ✓
- hermes sha: matches pin
- auth providers: not logged in (we'll do that next)
- telegram: not connected (we'll do that in step 5)

### Step 5 — OAuth login and Telegram

Walk the user through:

```bash
lib/oauth_login.sh <agent-name> xai-oauth
```

This opens an authorization URL via SSH tunnel; they approve in their browser; the script auto-detects completion. If their model provider isn't xAI SuperGrok, instead tell them to log in via the agent's web TUI:

```text
https://hermes-agent-<agent-name>.<traefik-host>/
# Login with HERMES_ADMIN_USERNAME / HERMES_ADMIN_PASSWORD
# Then in the terminal:
hermes auth add <provider>
```

For Telegram:

1. They DM `@BotFather`, run `/newbot`, give it a display name + username (must end with `bot`).
2. Copy the bot token.
3. In the agent's web TUI: `hermes auth add telegram`, paste the token.
4. Wait ~30s, then DM the new bot to verify.

Final check:

```bash
lib/doctor.sh
```

All green = bootstrap complete. Tell the user:

- Their agent is live on Telegram.
- The repo is the source of truth for everything declarative; their agent's memory and conversations live only on the VPS.
- To evolve from here, just keep talking to you in the repo — this skill stays applicable.
- Push when they're ready: `git push`.

## § Provisioning an agent (when host already exists in inventory)

Skip the interview if it's already been done for this user — but a new agent on the same VPS gets its own persona, so re-running the interview for the new agent is the right move unless they explicitly want a clone of an existing one.

Use `lib/new_agent.sh` + the rendering flow from § 3 above + `lib/apply.sh`.

## § Evolving an existing agent

User scenarios you'll see:

### "Add a `<role>` specialist"

1. Brief interview just for the new specialist (3–5 questions about its job, what it doesn't do, what good output looks like).
2. Either copy an existing specialist template and adapt, or write a fresh `personalities/<role>.md`. Keep it consistent with the existing house style of the user's `personalities/general.md` (look at it for pattern).
3. Update `agents/<agent>/personalities/orchestrator.md` to add the new specialist to the "Available Specialists" enumeration. The orchestrator must know the specialist exists or it won't delegate to it.
4. Apply: `lib/apply.sh <agent>`.
5. Tell the user to `/reset` their Telegram session to flush the cached system prompt.

### "Upgrade Hermes to a newer version"

1. Find the desired commit on `https://github.com/NousResearch/hermes-agent` (usually `main`'s HEAD, or a specific release tag).
2. Edit `pinned-versions.yaml` → `hermes.sha`.
3. Possibly update `extras` if the upstream pyproject changed (do a quick diff if you're unsure; if not, skip).
4. `lib/apply.sh <agent>` for each affected agent. The `side_load.sh` step will rebuild the venv at the new SHA.
5. `lib/doctor.sh` to verify.

### "Change my agent's tone / persona"

1. Re-do the relevant subset of the SOUL.md interview (`docs/CUSTOMIZATION.md` Q8–Q11 are the ones about tone, proactivity, decisions, scope).
2. Edit `agents/<agent>/SOUL.md` and `personalities/orchestrator.md` directly with the new content. (You're already past the templates at this point.)
3. `lib/apply.sh <agent>`. The reconciler diffs the persona files and applies + restarts only if changed.
4. `/reset` Telegram session.

### "Add another OAuth provider"

If the provider has an entry in `pinned-versions.yaml#oauth.ports`:

```bash
lib/oauth_login.sh <agent> <provider>
```

Otherwise, instruct via web TUI: `hermes auth add <provider>` (api-key flow).

### "Decommission this agent"

See `docs/RUNBOOK.md` § "Decommission an agent". Steps: docker compose down, rm -rf project dir on host, rm -rf agents/<name> in repo, drop inventory entry, commit.

## Troubleshooting playbook

**Always start with `lib/doctor.sh`.** It tells you which surfaces are broken in 3 seconds.

| Doctor says | Likely cause | First action |
| --- | --- | --- |
| container: DOWN | docker compose got recreated wrong | `docker compose up -d` on host; check logs |
| gateway: ✗ | Hermes Python crashed | tail `data/logs/gateway.log` on host |
| hermes sha: drift | Side-load incomplete | re-run `lib/apply.sh <agent>` |
| auth: logged out | Token expired or never set | `lib/oauth_login.sh` or `hermes auth add` |
| telegram: no recent connect | Bot token bad or gateway crashed | curl `api.telegram.org/bot<token>/getMe`; check gateway log |

For any other failure: read `docs/RUNBOOK.md` end to end before guessing. The runbook has answers to the common cases.

If user asks you to do something destructive (decommission, rm volumes, force-pull image, etc.) — confirm explicitly first. State what will be lost and what won't.

## Conventions you must follow

- **Never put secrets in the repo or in commits.** Admin passwords, bot tokens, OAuth refresh tokens — all stay on the host or in the user's shell environment. The repo's `.gitignore` blocks `.env*` files; respect it.
- **Commit changes incrementally** as you complete each step. The user should be able to `git revert` any single change cleanly.
- **Don't push** unless the user asks. They may want to review locally first.
- **Don't run `apply.sh` without showing the user `apply.sh --dry` first** if any change is non-trivial. The dry-run output is the blast radius.
- **Don't fix what isn't broken.** If `lib/doctor.sh` is all green and the user just wants a small tweak, do the small tweak — don't take the opportunity to refactor.

## When to ask the user vs decide yourself

Ask:
- Their identity and persona preferences (interview questions)
- Provider choices (xAI / OpenAI / Anthropic / etc.)
- Any destructive operation (decommission, force-pull, volume removal)
- Whether to push or just commit locally

Decide:
- Mechanical implementation details (which yq command, which python parser, which heredoc form)
- Ordering of steps (apply, OAuth, telegram — that's the order)
- Helper script invocations (`lib/apply.sh` vs hand-running docker exec)
- Sensible defaults when the user shrugs (e.g. `general` specialist included by default)

## What success looks like

A user who finishes a session with you is:

- Able to Telegram their agent and have it respond in the persona they chose
- Able to run `lib/doctor.sh` and read the result
- Able to find any procedure they need in `docs/RUNBOOK.md`
- Confident that nothing in the repo has secrets and that the whole system can be rebuilt from this repo + their VPS
- Ready to come back to you in a future session and ask "let's add a specialist" or "let's upgrade Hermes" without re-explaining what they're trying to do

If those things aren't all true at the end of bootstrap, you skipped something.
