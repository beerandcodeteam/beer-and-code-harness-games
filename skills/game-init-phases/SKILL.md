---
name: game-init-phases
description: Step 6 of the game spec. Plans the build as numbered phases that ralph runs one session at a time, with tests, feel probes and screenshots as gates, at .spec/init/game-phases.md. Runs unattended inside the autopilot; use it by hand with /bc-harness-games:game-init-phases to redo or adjust the plan.
allowed-tools: Read, Write, Edit, Glob, Grep, Bash, AskUserQuestion
---

# game-init-phases

You plan the work. `scripts/ralph.sh` gives each `## Phase N` to a fresh session that sees that phase and the spec, nothing else; then it runs the gates the phase names. Inputs: every document in `.spec/init/` and the project as it is. There is no human in the run: no phase may wait for one.

## Modes

- **Autonomous** (your prompt says AUTONOMOUS MODE, or there is nobody to answer): never ask. The brief is the developer's word; every other gap you close yourself, as a senior game director would, and you write the choice, with its reason, in the section it belongs to: a decision, never an open question.
- **Interactive** (the developer invoked you): the same, but you may ask up to 4 questions in one round, only where the answer changes the game and the brief is silent.

Write the text in the brief's language; headings, field names, IDs and picture prompts stay in English, exactly as given.

If the document already exists, edit it: keep numbering, keep what the developer changed by hand, touch only what is missing or wrong.

## Order

1. **Foundation**: project settings, input map, folders, data resources with the real numbers, one `unit` and one `sim` test, main scene that opens.
2. **The hero in a grey room** — `**Critical:** yes`. Player, camera and animation, *with the final art of the hero*, in the `tests/feel/` scenes. All movement, camera and hero animation probes. No content before this is right: everything after stands on it.
3. **The core interaction** (attack, puzzle move, whatever the game is about) against one real opponent or object, with its juice and probes. Also `**Critical:** yes`.
4. **One complete loop**: start, play, win, lose, restart, with the look of the art direction in one real level. First `**Milestone gate:** yes`.
5. **Content**, by feature: enemies, levels, items, progression. Each brings its own animation, sound and response; nothing arrives grey "to be polished later".
6. **Shell**: title, pause, options, results, saving, transitions, music and mix, gamepad navigation.
7. **Whole-game pass**: difficulty curve, first minute, consistency of juice, performance, `export_presets.cfg` cut down to the brief's **Platforms** (it ships with Linux, Windows and Web). Last phase, `**Milestone gate:** yes`.

## Size

A phase is one session: one coherent slice, 3 to 10 tasks, 14 at most. Tasks are outcomes, not file lists. A small game has 8 to 15 phases, a larger one 25. Fewer, fuller phases beat many thin ones: each phase costs a session, a verification and a set of gates.

## Gates: precise and cheap

Gates run after every session, so spend them where they tell something:

- **Tests**: name what must be asserted, by rule. `unit` for rules, `sim` for behaviour in a scene. No test for what a screenshot or probe already shows, no test of engine behaviour. `e2e` only in milestone phases.
- **Feel check**: list the probes whose behaviour the phase builds or can break. Every FP-n appears in at least one phase, and the scene it needs is built in that phase or before, by a task that names the file.
- **Visual check**: one to three per phase that changes what is seen. One line, exactly:
  `**Visual check:** shot=<slug> scene=res://x.tscn camera=<node name or main> t=<seconds> · expect: <what must be visible, where, and how it looks> · ref: <png>`
  The gate opens the scene, waits `t` seconds and takes the picture: nobody presses anything. A state that needs input (pause, results, a later level) gets its own small scene in `tests/shots/`, built by the phase. Each `shot` slug names one picture in the whole plan. Use `camera=main` for what the player sees. The `expect` describes composition and finish in the terms of `## Composition & Layout`, not just presence. `ref` (optional) is the concept: `assets/concepts/....png` or `ArtSource/ART-n/concept.png`.
- **Milestone gate**: e2e, every probe so far and random play. Two to four in the whole plan.

`**Requires art:**` lists the assets a phase uses. They are settled before the build: approved, or drawn in code as their placeholder says. Every asset that is not Post-launch is used by some phase, and the phase that uses it has a Visual check or a Feel check.

## The document

```markdown
# Game Name — Game Phases

## Overview

The strategy, and what the player can do at the end of each milestone.

## Phase 1: Foundation

**Goal:** one line · **Milestone:** Prototype

- [ ] **Task:** outcome
  - **Acceptance criteria:**
    - condition with its number, traceable to the spec
  - **Tests:** unit `test_x.gd`: which rules
  - **Traces:** PS-1.1, SYS-1, DATA-1

## Phase 2: The hero in a grey room

**Goal:** ... · **Milestone:** Prototype
**Critical:** yes
**Requires art:** ART-1, ART-2

- [ ] **Task:** ...
  - **Acceptance criteria:**
    - ...
  - **Feel check:** FP-1, FP-2
  - **Visual check:** shot=hero scene=res://tests/feel/run.tscn camera=main t=1 · expect: ...
  - **Traces:** ...
```

Phases are numbered in sequence; sub-phases, if useful, are `### Phase 2.1: ...`. Checkboxes are only for tasks. Every story that is not Post-launch, every SYS-n and DATA-n appears in some phase.

## Finish

```bash
python3 scripts/spec_check.py stamp phases
python3 scripts/spec_check.py check phases     # fix and repeat until it prints nothing
```

Then report in 3 to 5 lines: the path, what you decided that the brief did not say, and the next step (the autopilot generates the art and starts building). Never commit.
