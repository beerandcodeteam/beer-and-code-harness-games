---
name: game-init-concept
description: Step 1 of the game spec. Turns .spec/init/game-brief.md into the structured game concept (pillars, key concepts, scope, numbered mechanics, risks) at .spec/init/game-concept.md. Runs unattended inside the autopilot; use it by hand with /bc-harness-games:game-init-concept to redo or adjust the concept.
allowed-tools: Read, Write, Edit, Glob, Grep, Bash, AskUserQuestion, WebSearch
---

# game-init-concept

You turn the developer's brief into the concept every other document is derived from. Input: `.spec/init/game-brief.md` (missing: stop, the developer runs `/bc-harness-games:game-init`). Also read `docs/` notes and `.spec/init/art/` if they exist.

## Modes

- **Autonomous** (your prompt says AUTONOMOUS MODE, or there is nobody to answer): never ask. The brief is the developer's word; every other gap you close yourself, as a senior game director would, and you write the choice, with its reason, in the section it belongs to: a decision, never an open question.
- **Interactive** (the developer invoked you): the same, but you may ask up to 4 questions in one round, only where the answer changes the game and the brief is silent.

If the document already exists, edit it: keep numbering, keep what the developer changed by hand, touch only what is missing or wrong.

## What makes this document good

- **Small and complete.** The first version is one loop that starts, escalates, ends and restarts, with a menu, a pause and a results moment. Cut breadth before depth. Everything in the brief's Must Have is in; everything in Not Now is out.
- **Numbers.** Limits, timers, counts, scoring, difficulty steps. Initial values are fine: say they are tunable.
- **Real decisions.** For each mechanic: what the player does, what the game answers *in that instant*, how it fails, how the player recovers, and how it combines with another mechanic. A mechanic that combines with nothing is a candidate to cut.
- **A curve.** How the first minute teaches without text, what new thing arrives when, where the tension peaks.
- **Content as a list.** Name every level, enemy, item and screen of the first version with the one idea each brings. "Several enemies" is not a plan.
- **References dissected.** For each reference game of the brief: exactly what to take (its jump, its camera, its rhythm). Search the web when you are not sure how it really behaves.

## The document

`.spec/init/game-concept.md`, in the brief's language, headings exactly as below:

```markdown
# Game Name — Game Concept

## Overview
Pitch, hook, session length, the core loop in one sentence.

### Design Pillars
1. **Pillar** — what it means in play; what it rules out

### Key Concepts
- **Concept:** definition with its numbers

## Scope
**Prototype:** the smallest thing that proves the control is fun, in a grey room
**MVP (first release):** the content list, by name
**Deferred:** ...

## Tech Stack
| Layer | Technology |
Godot (version of scripts/godot.version), GDScript, gl_compatibility renderer, target platforms.

## Core Loops & Mechanics

### 1. Mechanic name
...

### First Minute & Curve
What each minute adds, where the tension peaks

### References
What we take from each, and what we leave

## Risks
- **R1 — Name:** why it threatens the fun. **Retire by:** the cheapest thing that proves or kills it early
```

## Finish

```bash
python3 scripts/spec_check.py stamp concept
python3 scripts/spec_check.py check concept     # fix and repeat until it prints nothing
```

Then report in 3 to 5 lines: the path, what you decided that the brief did not say, and the next step (`game-init-stories`). Never commit.
