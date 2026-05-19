# Setup — first-time playbook

This is the human-runnable version of the same flow the `hermes-fleet-setup` Claude skill drives. If you have Claude Code, you can just run it in your clone of this repo and say "bootstrap my Hermes agent" — it will read this file and walk you through interactively. If you'd rather do it by hand, follow these four steps.

## Step 1 — Provision a Hostinger VPS using the **Hermes Agent** catalog template

1. Sign up for or log into your [Hostinger](https://www.hostinger.com/vps-hosting) account.
2. Buy a VPS plan (the cheapest plan, currently ~$5/mo, is enough for one personal agent + a Camofox browser sidecar).
3. When asked for an OS / template, pick the **"Hermes Agent"** template from Hostinger's Docker Compose Catalog. **Do not** pick a bare Ubuntu / Debian / etc. — this starter assumes the Hermes Agent baseline.
4. Once provisioning finishes, note your VPS's IP and the Traefik hostname Hostinger assigned (looks like `srv1234567.hstgr.cloud`). You'll need both in step 3.
5. Set up SSH access:
   - Hostinger gives you a root password by default; consider replacing it with a key (`ssh-copy-id root@<your-ip>`).
   - Verify: `ssh root@<your-ip> 'hostname'` should print without prompting for a password.

> Why the catalog template and not a bare VPS?
>
> The whole `hermes-fleet-starter` pattern is built on top of the bundled
> `ghcr.io/hostinger/hvps-hermes-agent:latest` image — that's what gives you
> Traefik routing, the ttyd web TUI, the bundled fallback Hermes binary, and
> the `/docker/<project>/data/` bind-mount layout that everything else
> depends on. Using a bare VPS would mean rebuilding all of that yourself.

## Step 2 — Use this template

1. Click **"Use this template"** on this repo's GitHub page → **"Create a new repository"**.
2. Name your new repo whatever you like — `hermes-fleet`, `my-ai-assistant`, anything.
3. Make it **private** unless you specifically want to share your agent's persona publicly.
4. Clone it locally:

   ```bash
   git clone git@github.com:<your-user>/<your-repo>.git
   cd <your-repo>
   ```

5. Install the local dependency: [`yq`](https://github.com/mikefarah/yq) v4+ (the Go one, not the Python fork).

   ```bash
   brew install yq          # macOS
   # or via your distro's package manager / a tarball release
   yq --version             # confirm v4+
   ```

## Step 3 — Bootstrap your agent

Pick **one** of:

### Option A: Skill-driven (recommended, requires Claude Code)

```bash
# In your clone:
cd <your-repo>
# Open Claude Code; ask it to bootstrap your agent. It will:
#   - read .claude/skills/hermes-fleet-setup/SKILL.md
#   - ask for your VPS IP and Traefik host (from step 1)
#   - conduct a SOUL.md interview to capture your agent's identity
#   - render persona templates and commit them
#   - run lib/apply.sh and lib/oauth_login.sh
#   - tell you how to wire up Telegram (step 4)
```

You'll do most of your work here just by answering Claude's questions in plain English. The skill is the actor; you're the source of truth.

### Option B: Manual

1. Edit `inventory.yaml`:

   ```yaml
   hosts:
     vps-1:
       ssh: root@<your-ip>
       type: hostinger-vps
       docker_root: /docker
       traefik_host: srv1234567.hstgr.cloud
   agents: {}
   ```

2. Scaffold an agent (call it whatever you like — e.g. `assistant`):

   ```bash
   lib/new_agent.sh assistant --host vps-1 --role primary
   ```

3. Customize the persona files in `agents/assistant/`:
   - `SOUL.md` — copy from `templates/persona/SOUL.md.template` and fill in placeholders
   - `personalities/orchestrator.md` — copy from `templates/persona/orchestrator.md.template`
   - Optional: copy `templates/persona/general.md.template` and `templates/persona/xresearch.md.template` for specialist subagents

4. Commit:

   ```bash
   git add agents/assistant inventory.yaml
   git commit -m "agent: scaffold assistant"
   ```

5. Provide admin credentials and apply:

   ```bash
   export HERMES_ADMIN_USERNAME='<a username for the web TUI>'
   export HERMES_ADMIN_PASSWORD='<a strong password for the web TUI>'
   lib/apply.sh assistant
   ```

   This SSHes to your VPS, creates the project directory, brings the container up, side-loads the pinned Hermes version, applies your persona, and restarts.

6. Log into your model provider:

   ```bash
   lib/oauth_login.sh assistant xai-oauth   # if you have a SuperGrok subscription
   ```

   Or use a non-OAuth provider (OpenAI, Anthropic, etc.) by editing
   `agents/assistant/config.partial.yaml` and using `hermes auth add` in the web TUI.

7. Health check:

   ```bash
   lib/doctor.sh
   ```

## Step 4 — Wire up Telegram

1. Open Telegram, message `@BotFather`.
2. `/newbot` → give it a display name and a username (must end with `bot`).
3. Copy the bot token BotFather gives you.
4. Open your agent's web TUI in a browser:
   `https://hermes-agent-<your-agent>.<traefik-host>/`
   Log in with the `HERMES_ADMIN_USERNAME` / `HERMES_ADMIN_PASSWORD` you set.
5. In the web TUI, run `hermes auth add telegram` and paste the token.
6. The gateway picks up the new credential within ~30s and starts polling Telegram.
7. DM your bot to verify it responds.

## You're live

Your agent is now running 24/7, reachable via Telegram, with the persona you defined.

To evolve it from here — add specialists, change tone, upgrade Hermes, troubleshoot — see `docs/RUNBOOK.md`. Or just tell Claude in your repo what you want; the skill keeps applying.
