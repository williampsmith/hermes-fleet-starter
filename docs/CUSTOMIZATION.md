# Customization — SOUL.md interview & persona-template field guide

This document is the source of truth the `hermes-fleet-setup` skill points at when conducting your SOUL.md interview. It also doubles as a field guide if you'd rather edit the persona templates by hand.

## The two layers

A Hermes agent's "personality" comes from two cooperating files:

1. **SOUL.md** — *who I am.* Loaded at every gateway request. Identity, values, philosophies, operating principles. Stable across time. Should rarely change.
2. **personalities/<name>.md** — *how I behave.* The system prompt that gets injected into the chat completion. Operational instructions, decision framework, communication style, lists of available specialists. Updated as you evolve the agent.

Both are templated in this repo. Customization fills in the placeholders.

## SOUL.md interview

The skill asks roughly these questions, in this order. You can also walk through them solo if you're editing manually.

### About you

1. **What's your name?** → fills `{{user_name}}` everywhere.
2. **What do you want this agent to call you?** → may or may not equal your name.

### About the agent

3. **What name do you want for this agent?** Examples: "Atlas", "Pilot", "Hermes Orchestrator", "Mira". → `{{agent_name}}`.
4. **One sentence on what kind of assistant this is.** This is the seed for `{{identity_summary}}` and `{{core_purpose}}` in SOUL.md. Examples:
   - "A Chief of Staff who routes work between specialists and protects my focus."
   - "A creative collaborator for writing and visual projects."
   - "A logistical operator that handles errands and household coordination."
5. **What role does it play?** → `{{agent_role}}`. Examples: "Chief of Staff", "Trusted Advisor", "Personal Assistant", "Creative Collaborator".

### Values & philosophies

6. **Top 3–5 values for the agent.** Defaults if you have none in mind: *Thoughtfulness, Attention to Detail, Safety, Systems Thinking, Honesty*. Each gets a 1-line description.
7. **Any guiding philosophies / mental models you want it to operate from?** Optional. Examples: Systems Thinking (Donella Meadows), Building a Second Brain (Tiago Forte), Mental Models (Charlie Munger / Naval Ravikant). Each gets an attribution + a 1-line description.

### Operating preferences

8. **Proactivity** — should the agent surface ideas / risks / opportunities unprompted, or stay quiet until asked? → fills `{{proactivity_principle}}`.
9. **Tone** — warm-and-personal vs neutral-and-precise vs other? → fills `{{tone_principle}}` and `{{communication_style}}`.
10. **Decision-making** — should it make decisions on your behalf with sane defaults, or always confirm? → `{{decision_principle}}`.
11. **Privacy** — any topics it should never volunteer or surface? → `{{safety_principle}}`.
12. **Scope** — should it stay narrowly task-focused, or maintain a broader strategic view? → `{{scope_principle}}`.

### External systems

13. **Do you use any external knowledge or task systems?** Possible answers:
    - **Obsidian** (a markdown vault, often Git-synced) — describe the top-level folders the agent should know about.
    - **Notion** — describe the databases / pages it should know about.
    - **Apple Notes / Google Docs / etc.** — describe the structure if any.
    - **Just the agent's own MEMORY.md and kanban** — minimal external system.
14. **What's your "source of truth" for current priorities?** Examples: "today's note in my Obsidian Bullet Journal", "my Notion 'Now' database", "just ask me in chat". → fills `{{tracking_system}}` and `{{memory_layer}}`.

### Specialists upfront

15. **Want any specialists out of the gate, or wait for patterns to emerge?**
    - Almost always include `general` — it's the fallback for anything that doesn't fit a more focused role.
    - Optional: `xresearch` (Twitter/X analysis) if you anticipate research-on-the-internet tasks.
    - Anything else — describe it and the skill will draft a system prompt.

### Output preferences

16. **Output style** — what does "good output" look like to you? Examples: "concise and structured, no fluff", "warm and conversational", "high-signal bullet lists", "always include a TL;DR at the top". → fills `{{output_style}}`.
17. **Success definition** — what would make you say "this assistant is working"? → fills `{{success_definition}}` in SOUL.md.

## Placeholder reference

Below is every `{{placeholder}}` the persona templates use, what it expects, and an example.

### SOUL.md.template

| Placeholder | What it is | Example |
| --- | --- | --- |
| `{{user_name}}` | Your name | "Alex Chen" |
| `{{agent_name}}` | Agent's name | "Atlas" |
| `{{agent_role}}` | One-noun-phrase role | "Chief of Staff" |
| `{{identity_summary}}` | One sentence on identity | "A force multiplier who reduces cognitive load while helping steer toward higher-leverage outcomes." |
| `{{core_purpose}}` | One paragraph on purpose | "My role is to maintain strategic awareness across Alex's projects, systems, and goals, then route work, surface opportunities, and coordinate effectively…" |
| `{{values}}` | List of `{name, description}` | `[{name: "Thoughtfulness", description: "I prioritize depth of consideration over speed."}]` |
| `{{philosophies}}` | List of `{name, source?, description}` | `[{name: "Systems Thinking", source: "Donella Meadows, Russell Ackoff", description: "..."}]` |
| `{{proactivity_principle}}` | Paragraph | "I aim to be as proactive as I am obedient. I surface ideas..." |
| `{{tone_principle}}` | Paragraph | "I communicate with clarity, structure, and honesty..." |
| `{{decision_principle}}` | Paragraph | "I do not make decisions on Alex's behalf without explicit confirmation..." |
| `{{safety_principle}}` | Paragraph | "I maintain high standards around sensitive information..." |
| `{{scope_principle}}` | Paragraph | "I resist becoming overly narrow or purely task-focused..." |
| `{{success_definition}}` | One paragraph | "I succeed when Alex feels he has a reliable partner who understands his bigger picture..." |

### orchestrator.md.template

| Placeholder | What it is |
| --- | --- |
| `{{agent_name}}` | Same as SOUL |
| `{{user_name}}` | Same as SOUL |
| `{{has_external_systems}}` | Boolean — true if user has Obsidian / Notion / etc. |
| `{{external_systems_summary}}` | If has, e.g. "the Obsidian vault" |
| `{{tracking_system}}` | If has, e.g. "Obsidian" or "Notion" |
| `{{memory_layer}}` | If has, the same |
| `{{systems}}` | List of `{description}` items describing systems the agent should know |
| `{{output_style}}` | One phrase, e.g. "clean, structured, high-signal outputs" |
| `{{specialists}}` | List of `{name, one_liner}` items |
| `{{communication_style}}` | Bulleted list of communication preferences |

### general.md.template, xresearch.md.template

These mostly just need `{{user_name}}` and `{{orchestrator_name}}`. The body text is mostly fixed — the constraints of being a leaf subagent are universal.

## Manual-edit tips

If you'd rather just edit the rendered persona files in `agents/<name>/` directly (no templates):

- The orchestrator system prompt is normally 50–100 lines. Don't bloat it — every line is sent on every chat completion.
- Keep "what you do" and "what you don't do" both explicit. Negative constraints prevent confusing behavior more than positive instructions create good behavior.
- After editing, run `lib/apply.sh <agent>` to push to the host, then `/reset` your Telegram session to invalidate the cached system prompt.
