---
name: game-init-feel
description: Step 3 of the game spec. Decides how the game feels in numbers - control, camera, animation per action, juice - and writes the probes (FP-n) that measure it in the running game, at .spec/init/game-feel.md. Runs unattended inside the autopilot; use it by hand with /bc-harness-games:game-init-feel to redo or adjust the feel.
allowed-tools: Read, Write, Edit, Glob, Grep, Bash, AskUserQuestion, WebSearch
---

# game-init-feel

A game that works and feels bad is a failed game. This document is why ours will not: control, camera and animation are specified before any code exists, and **measured** in the running game by `scripts/gd.sh feel`. Inputs: `game-brief.md`, `game-concept.md`, `player-stories.md` in `.spec/init/`. Read `docs/FEEL-PROBES.md` before writing probes.

## Modes

- **Autonomous** (your prompt says AUTONOMOUS MODE, or there is nobody to answer): never ask. The brief is the developer's word; every other gap you close yourself, as a senior game director would, and you write the choice, with its reason, in the section it belongs to: a decision, never an open question.
- **Interactive** (the developer invoked you): the same, but you may ask up to 4 questions in one round, only where the answer changes the game and the brief is silent.

Write the text in the brief's language; headings, field names, IDs and picture prompts stay in English, exactly as given.

If the document already exists, edit it: keep numbering, keep what the developer changed by hand, touch only what is missing or wrong.

Start from the reference games of the brief: how fast is that character, how high does it jump, how does that camera lag? Search the web when you do not know. Then adapt; the tables below are starting points, not house rules.

## Control

Give every value of **every** action of the stories, in world units (pixels in 2D, metres in 3D), with the reason. Typical ranges:

| | Snappy platformer | Heavy platformer | Top-down action | Third person | First person |
|---|---|---|---|---|---|
| Time to top speed | 0.05–0.10 s | 0.15–0.25 s | 0.05–0.10 s | 0.10–0.20 s | 0.05–0.12 s |
| Time to stop | 0.04–0.08 s | 0.10–0.20 s | 0.05–0.08 s | 0.10–0.20 s | 0.05–0.10 s |
| Jump apex | 2–3.5 body heights | 1.5–2 | — | 1–1.5 | 0.6–0.8 |
| Rise / fall time | 0.32 / 0.24 s | 0.40 / 0.30 s | — | 0.40 / 0.32 s | 0.35 / 0.30 s |

- Falling is faster than rising; releasing jump cuts it (variable height); there is a terminal speed.
- Forgiveness: coyote time 0.08–0.12 s, input buffer 0.10–0.15 s, generous hurtboxes for the player and generous hitboxes against enemies.
- Attacks: anticipation 0.05–0.12 s, active 0.06–0.12 s, recovery 0.12–0.25 s, and *when it can be cancelled*. Damage lands on the contact frame, not when the button goes down.
- The first visible reaction to any input comes within 50 ms, always. If the action needs wind-up, the pose starts at once.
- Games without a body (puzzle, cards, builder): the same care for the cursor, selection, drag, snap and the time each piece takes to move.

## Camera

What it follows and with which offset; dead zone; look-ahead and how long it takes to turn; smoothing as a time in seconds, for each axis; FOV or zoom and what changes it; limits; what happens near walls (3D), on landing, on hit, at a boss, at a checkpoint. State where on the screen the player normally is. A camera attached rigidly to the player is almost never the answer, and one that drifts late is worse.

## Animation Table

One row for each state of each thing that moves: the player, each enemy, each interactive object. If it can happen in the stories it has a row, including hurt, death, land, turn, interact, celebrate, wait.

| Column | Means |
|---|---|
| Subject | Hero, Slime, Door... |
| State | the name code exposes in `anim_state`; one at a time |
| Clip | clip name in the art asset, or the technique for code |
| Source | `clip` (a full-body pose or cycle, from an ART asset) or `code` (tween, squash, tilt, particles) |
| Timing | length, loop, contact frame, how it follows speed |
| Leaves to | which states can interrupt it, blend time |

Be economical with `clip`: each costs credits, and generated clips are at their best in idle, walk, run, jump, attack, hurt, death. Short moments such as landing and turning are states of their own with Source `code`. What happens *on top of* any state (leaning into the run, breathing, blinking, recoil) has no row: list it in bullets under the table. Nothing that moves is ever a rigid picture sliding.

With an art budget of 0, `clip` still marks the full-body poses: code draws the character from separate parts and animates them under the same names.

## Juice

For each important event (land, hit, be hit, collect, die, win, press a button): what moves, what flashes, which particles, which sound, how much the screen shakes, how long time stops. Restrained and consistent: small events get one response, big ones three. Give durations.

## Probes

Each probe plays scripted input in a scene and measures. Write 8 to 20, covering:

1. every movement action: `response_ms`, `time_to_speed`, `stop_time`, `jump_height`, `air_time`
2. every row of the Animation Table that matters: `anim_share` with the state name, `anim_response_ms`; for 3D characters `foot_slide` max 0.35 on walk and run, `anim_pop_deg` max 60 on transitions
3. the camera: `screen_x`/`screen_y` where the player should be, `camera_settle`, and in 3D `camera_occluded` max 0 with a wall behind the player
4. combat or the core interaction: `property` on what must change, at the time it must change
5. a **combined** probe that plays five seconds the way a person would

Rules:

- Scenes are dedicated and small: `res://tests/feel/<name>.tscn` (a floor, the subject, the real player and the real camera). Phases build them, always at the final numbers of this document. The player node is called `Player`, its art child `Visual`.
- Limits come from the numbers above with 10–20% of tolerance: tight enough to fail a sloppy implementation, loose enough not to demand a perfect frame. One frame is 17 ms: `response_ms` and `anim_response_ms` never under 34, normally 50.
- The floors every probe has for free (subject visible, no camera jitter, no frozen pose while moving) stay on. Turning one off needs a line `Floor off: FP-n, why`.
- Coyote time and input buffer are rules: they go to tests, not to probes.

## The document

Sections in this order, headings exact: `# Game Name — Game Feel`, `## Overview` (three sentences: what the hands should feel, and the reference), `## Input Actions` (table with columns Action, Keyboard, Gamepad, Does; Action is the InputMap name in snake_case), `## Movement & Actions` (table Parameter, Value, Why), `## Camera`, `## Animation Table`, `## Juice`, `## Probes`, and in it one block per probe:

````markdown
### FP-1: Run answers at once

```json
{"scene": "res://tests/feel/run.tscn", "subject": "Player", "plane": "x", "seconds": 3,
 "input": [{"t": 0.5, "hold": "move_right", "for": 1.5}],
 "checks": [{"metric": "response_ms", "from": 0.5, "to": 1.0, "max": 50},
            {"metric": "time_to_speed", "target": 220, "from": 0.5, "max": 0.12},
            {"metric": "stop_time", "from": 2.0, "max": 0.1},
            {"metric": "anim_share", "any": ["run"], "from": 0.7, "to": 1.9, "min": 0.95}]}
```
````

## Finish

```bash
python3 scripts/spec_check.py stamp feel
python3 scripts/spec_check.py check feel     # fix and repeat until it prints nothing
```

Then report in 3 to 5 lines: the path, what you decided that the brief did not say, and the next step (`game-init-art`). Never commit.
