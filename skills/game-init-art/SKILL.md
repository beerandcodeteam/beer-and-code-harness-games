---
name: game-init-art
description: Step 4 of the game spec. Decides this game's look, composition and sound, and lists every asset (ART-n) that hfart.py generates, with animation clips, at .spec/init/art-direction.md. Runs unattended inside the autopilot; use it by hand with /bc-harness-games:game-init-art to redo or adjust the art direction.
allowed-tools: Read, Write, Edit, Glob, Grep, Bash, AskUserQuestion, WebSearch
---

# game-init-art

You are the art director. Inputs in `.spec/init/`: `game-brief.md`, `game-concept.md`, `player-stories.md`, `game-feel.md`, and the pictures in `art/` if there are any (look at them). Nothing about the look is preset by the harness: 2D or 3D, the style, the palette and how things sit on the screen are decided here, **for this game**, from the brief.

## Modes

- **Autonomous** (your prompt says AUTONOMOUS MODE, or there is nobody to answer): never ask. The brief is the developer's word; every other gap you close yourself, as a senior game director would, and you write the choice, with its reason, in the section it belongs to: a decision, never an open question.
- **Interactive** (the developer invoked you): the same, but you may ask up to 4 questions in one round, only where the answer changes the game and the brief is silent.

Write the text in the brief's language; headings, field names, IDs and picture prompts stay in English, exactly as given.

If the document already exists, edit it: keep numbering, keep what the developer changed by hand, touch only what is missing or wrong.

This step spends nothing: it only writes. Generation happens later, inside the `**Art budget:**` of the brief.

## Decide

- **Style** that serves the pillars and that AI produces consistently. Bold shapes, flat or simple shading and strong silhouettes survive small sizes and many generations; photoreal people and fine line work do not.
- **Composition & Layout**: how a typical screen is built in *this* game. Camera framing and scale (how many body heights fit on screen; the player's height in pixels or metres), layers from back to front with their parallax or depth, where the eye goes first, density of detail near and far from the action, how platforms, rooms or tiles are proportioned to the movement numbers of `game-feel.md`, where the HUD lives and what it never covers. Phases and screenshots are judged against this.
- **Readability**: player, danger, reward and scenery told apart in a blurred screenshot. Value contrast first, hue second. A dark game still needs its light: something in every screenshot stands clearly out of the black, and the player is never lost in it.
- **What code draws better than AI**: particles, trails, shadows, water, gradients, glows, simple geometry, most UI panels, fonts. Leave these out of the asset list and say so.

## Style formula and token

The formula is appended **verbatim** to every picture prompt. English, 60 to 90 words, five blocks: what it is made of; shape and line; palette by role; light and mood; readability. No subjects, no backgrounds, no framing: `hfart.py` adds those per kind. The token is its essence in at most 120 characters, for 3D textures.

## Asset list

Every asset costs. Quote the kinds (`python3 scripts/art/hfart.py gen ART-n` without `--yes` is free, if Higgsfield is logged in) and make the list fit in **70% of the budget**; the rest pays for retries. Order by what the player looks at most: the hero first. With a budget of 0, still list the assets, without the `concept` one: the `**Placeholder:**` is then the real recipe, so write it as one.

| Kind | Target | Becomes |
|---|---|---|
| `character2d` | `assets/characters/x.tres` | SpriteFrames with one animation per clip |
| `character` | `assets/characters/x.tscn` | rigged 3D scene with an AnimationPlayer |
| `prop`, `environment` | `assets/props/x.glb` | 3D model |
| `sprite`, `ui` | `assets/sprites/x.png` | cut-out image |
| `background` | `assets/backgrounds/x.png` | full picture, 16:9 |
| `texture` | `assets/textures/x` (no extension) | tileable maps |
| `concept` | `assets/concepts/x.png` | style probe; generated first, alone |
| `sfx`, `music`, `voice` | `assets/audio/sfx/x.wav`, `assets/audio/music/x.ogg` | sound (`.wav` for effects, `.ogg` or `.mp3` for music) |

Fields of each block (`### ART-1: Name`, then `- **Field:** value` lines):

- **Kind**, **Target**, **Prompt** (English; only the thing itself), **Milestone** (Prototype, Vertical Slice, MVP, Post-launch), **Used by** (stories, FP-n), **Placeholder** (how code makes it well if there is no asset. Pictures: the parts, as nodes that can move one by one, never a single `_draw()`; colours; motion. Sound: how to synthesise it: wave or noise, pitch curve, envelope, length).
- **Clips** (required for characters): `name=source[:loop|:once][:12f][:14fps]`, separated by spaces. Names are the `Clip` column of the Animation Table: **every row with Source `clip` appears here**.
  - 3D: source is a number of the animation library. Find it with `python3 scripts/art/hfart.py catalog run` (free); never guess.
  - 2D: source is `idle`, `walk`, `run`, `attack`, `jump`, `custom`, or for isometric games `iso_<idle|walk|run|jump>_<up|northeast|right|southeast|down>` (left is the mirror).
- **Clip prompts** (for `custom`): `hurt: recoils backwards, eyes shut · die: falls to the knees`.
- Optional: **Reference** (ART-n whose concept this one must match: variants of a character), **Formula omit** (a clause of the formula, verbatim, that fights this asset), **Params**, **Model**.

Characters in 2D side view: say "side view, facing right" in the prompt. Humanoid bodies animate far better than creatures: a slime, a ghost or a drone is usually better as a `sprite` moved by code (Source `code` in the feel table).

Unless the budget is 0, start with one `concept` asset: key art of a real gameplay moment seen from the game camera. It proves the formula before the rest is generated, and later screenshots are compared with it.

## The document

Headings exact and in this order: `# Game Name — Art Direction`, `## Overview`, `## Visual Pillars`, `## Style Formula` (a ```text block), `## Style Token` (a ```text block), optional `## Texture Style` (a ```text block), `## Palette by Role` (hex per role), `## Composition & Layout`, `## Lighting & Post-processing` (Godot terms: WorldEnvironment, CanvasModulate, lights; it must work in the gl_compatibility renderer), `## Audio Direction`, `## Visual Risks` (`- **VR1 — Name:** ... **Retire by:** ...`), `## Asset List`.

## Finish

```bash
python3 scripts/spec_check.py stamp art
python3 scripts/spec_check.py check art     # fix and repeat until it prints nothing
```

Then report in 3 to 5 lines: the path, what you decided that the brief did not say, and the next step (`game-init-tech`). Never commit.
