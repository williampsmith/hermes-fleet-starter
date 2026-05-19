# Architecture

## Big picture

```
┌─────────────────────────────────┐         ┌────────────────────────────────────┐
│  hermes-fleet (your fork)       │         │  Hostinger VPS (your IP)           │
│  ─────────────────────────────  │  SSH +  │  ───────────────────────────────   │
│  agents/<name>/                 │  scp    │  /docker/hermes-agent-<name>/      │
│  pinned-versions.yaml           │ ──────► │  └── data/                         │
│  inventory.yaml                 │         │      ├── hermes-src/   (git)       │
│  lib/*.sh                       │         │      ├── bin/start.sh              │
│                                 │         │      ├── auth.json, config.yaml,…  │
└─────────────────────────────────┘         │      └── memories/, sessions/, …   │
                                            └────────────────────────────────────┘
```

This repo is the **declarative source of truth** for your agent fleet. The host is treated as a cache: anything in `/docker/hermes-agent-*/` should be derivable by running `lib/apply.sh <agent>` from this repo. Anything that *isn't* — memory, conversation history, kanban, OAuth tokens — is agent state that legitimately lives only on the host.

## The Hostinger image

Each agent runs the upstream Hostinger image `ghcr.io/hostinger/hvps-hermes-agent:latest`. That image bakes a snapshot of Hermes into `/opt/hermes/` and runs `ttyd` on port 4860 to serve the interactive Hermes TUI in a browser. It does **not** start the messaging gateway by itself.

We override the image's entrypoint to a small shell script we control (`/opt/data/bin/start.sh`) which:

1. Cleans up stale lock files.
2. Picks the side-loaded Hermes if present, else the bundled one.
3. Symlinks `/opt/data/bin/hermes` to that binary so interactive shells get the same version.
4. Launches `hermes gateway run` in the background.
5. `exec`s the original image entrypoint so `ttyd` still serves the TUI.

The override file lives in the bind-mounted `data/` directory, so it survives container recreates and image pulls.

## The side-load

The Hostinger image ships a Hermes snapshot that lags upstream by weeks-to-months. To track upstream more closely (e.g. to get providers like `xai-oauth` that aren't in the image yet), we install a fresh Hermes git checkout into `/opt/data/hermes-src/` and build its own venv. Because that path is bind-mounted, the new install survives container recreates.

```
/opt/hermes/                            ← bundled snapshot (untouched, used as fallback only)
/opt/data/hermes-src/                   ← side-loaded git checkout, pinned by pinned-versions.yaml
/opt/data/hermes-src/.venv/bin/hermes   ← what the gateway actually runs
```

`lib/side_load.sh` is idempotent. Re-running it on an agent already at the pinned SHA is a no-op.

## OAuth flows

xAI, Nous, Google, Qwen, MiniMax all do OAuth via a loopback HTTP listener on `127.0.0.1:<port>` *inside* the container's network namespace. The browser on your laptop can't reach that directly. `lib/oauth_login.sh` solves this by:

1. Starting a small Python TCP relay (`templates/xai_relay.py`) inside the container, bound to `<container-bridge-ip>:<port>`.
2. Opening an SSH local-forward `laptop:<port> → <container-bridge-ip>:<port>`.
3. Triggering the in-container `hermes auth add <provider> --no-browser`.
4. Printing the auth URL for you to open.
5. Polling the auth log until completion, then tearing down the relay and tunnel.

Net effect: same UX as a local Hermes install, just with two extra hops invisible to the browser.

## Pinning and upgrades

`pinned-versions.yaml` is the single source of truth for which Hermes commit each agent runs. Upgrading is a one-line edit:

```diff
 hermes:
   repo: https://github.com/NousResearch/hermes-agent
-  sha: <old-sha>
+  sha: <newer-sha>
```

`lib/apply.sh <agent>` (or CI on merge to main) detects drift between the pinned SHA and what's actually running, runs `lib/side_load.sh`, and restarts the container.

Rollback is `git revert` + re-apply. The agent's data (memories, kanban, etc.) is unaffected.

## Why not a different approach?

A few alternatives we considered and rejected:

- **Build our own Docker image from upstream.** Loses the Hostinger ttyd web TUI and the panel integration. Adds a build pipeline. Not worth it for ≤5 agents.
- **Native install on the host.** `hermes update` would Just Work, but we lose the ttyd TUI, lose the per-agent isolation Docker provides, and it doesn't fit well with the Hostinger Docker Compose Catalog UI.
- **Wait for Hostinger to ship a newer image.** Out of our control. `docker compose pull` doesn't currently buy us features that landed upstream after their image was built.

The side-load + bind-mount pattern is the smallest possible change that gets us upstream parity without giving up anything we have.
