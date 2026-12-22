---
name: game-init-tech
description: Step 5 of the game spec. Designs the Godot project (systems, data, scenes, input, character/camera/animation architecture, tests) at .spec/init/technical-design.md. Runs unattended inside the autopilot; use it by hand with /bc-harness-games:game-init-tech to redo or adjust the design.
allowed-tools: Read, Write, Edit, Glob, Grep, Bash, AskUserQuestion, WebSearch
---

# game-init-tech

You design how the game is built in Godot, so that independent sessions, each seeing one phase, produce one coherent codebase. Inputs: every document in `.spec/init/`, plus `docs/TESTS.md` and the project as it is. Look up the current Godot documentation (Context7 when available, or docs.godotengine.org for the version in `scripts/godot.version`) before relying on an API you are not sure of.

## Modes

- **Autonomous** (your prompt says AUTONOMOUS MODE, or there is nobody to answer): never ask. The brief is the developer's word; every other gap you close yourself, as a senior game director would, and you write the choice, with its reason, in the section it belongs to: a decision, never an open question.
- **Interactive** (the developer invoked you): the same, but you may ask up to 4 questions in one round, only where the answer changes the game and the brief is silent.

Write the text in the brief's language; headings, field names, IDs and picture prompts stay in English, exactly as given.

If the document already exists, edit it: keep numbering, keep what the developer changed by hand, touch only what is missing or wrong.

## Fixed ground

- Godot of `scripts/godot.version`, GDScript with static types, renderer `gl_compatibility` (it is what the gates render and what runs everywhere, Web included), physics at 60 ticks.
- Everything is text and headless: scenes `.tscn`, resources `.tres`. No step needs the editor.
- Gates: `bash scripts/gd.sh test | feel | shots | soak`. `addons/harness/` and `scripts/` belong to the harness.

## What to decide

- **Project Layout**: folders and naming, one line each. Default: `scenes/`, `scripts/<system>/`, `data/` (tuning resources), `assets/` (generated, never edited), `tests/{unit,sim,e2e,feel}/`.
- **Systems** (`### SYS-n: Name`): responsibility, public API (signatures and signals), what it knows about and what it must not, the stories it serves. Few and cohesive. Autoloads only for what truly outlives scenes (save, audio, scene change).
- **Data** (`### DATA-n: Name`): each Resource class with fields, types, initial values. **Every number of `game-feel.md` is a field here**, so tuning is editing a `.tres`. Content (levels, waves, items) is data too.
- **Scenes**: the tree of each scene with node names and types, which one is `run/main_scene`, the flow title → game → results → title. Name every `tests/feel/*.tscn` scene the probes use, built from the real player and camera scenes, and the `tests/shots/*.tscn` scenes that put the game straight into a state no screenshot could reach alone (paused, results, boss, last level).
- **Input Map**: every action of the feel spec with its keyboard and gamepad events, dead zones. Godot's `ui_accept` and `ui_cancel` have no gamepad button by default: redeclare them with their keys plus A and B.
- **Collision layers**: a table of layers and who collides with whom (or one line saying the game needs none).
- **Test Strategy**: which rules get `unit` tests, which behaviours get `sim` tests, and at most five `e2e` flows (a bot wins, a bot loses and restarts, pause and resume...). Rules live in plain classes (`RefCounted`, `Resource`) so most tests are `unit` and take milliseconds.

## Character, Camera & Animation

This section makes or breaks the game. Specify it to the level of nodes and update order:

- **Body and visual apart**: `CharacterBody2D/3D` (state, physics) with a child `Visual` that holds the art. Facing, squash, tilt and recoil apply to `Visual`, never to the body.
- **State machine**: states, transitions, who may interrupt whom, taken from the Animation Table. The body exposes `var anim_state: String`; probes read it.
- **Animation driver**: 2D: `AnimatedSprite2D` with the SpriteFrames of the asset. 3D: the asset's `AnimationPlayer`, driven by an `AnimationTree` (state machine or blend space) or by `play(clip, blend)`. Locomotion clips scale with real speed (`speed / reference speed of the clip`), so feet do not slide. Contact events (hit, footstep) come from the animation time and fire once.
- **Procedural layer** for rows with Source `code`: tweens or springs on `Visual`, additive to the clip, always returning to rest. Characters drawn by code are built from nodes that move (`Polygon2D`, `Sprite2D`, `Line2D`, meshes): `_draw()` and shader-only motion are invisible to the probes.
- **Camera rig**: node tree and formula. Smoothing independent of frame rate (`1 - exp(-delta / time)`), updated after the target in the same step (physics follows physics), `SpringArm3D` or a cast against walls in 3D, shake as a separate offset that decays.
- **Order in a tick**: input → state → movement → animation → camera.
- **Fallback**: how a character is assembled when its asset ends up drawn in code, with the same `anim_state` names.

## The document

Headings exact and in this order: `# Game Name — Technical Design`, `## Overview`, `## Project Layout`, `## Systems`, `## Data`, `## Scenes`, `## Input Map`, `## Collision Layers`, `## Character, Camera & Animation`, `## Test Strategy`.

## Finish

```bash
python3 scripts/spec_check.py stamp tech
python3 scripts/spec_check.py check tech     # fix and repeat until it prints nothing
```

Then report in 3 to 5 lines: the path, what you decided that the brief did not say, and the next step (`game-init-phases`). Never commit.
