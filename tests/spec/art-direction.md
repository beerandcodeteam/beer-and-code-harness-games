# Fixture — Art Direction

## Overview

Toon.

## Visual Pillars

- **Readable:** the hero pops.

## Style Formula

```text
Chunky cartoon game art with flat shading, huge muscles, rounded exaggerated proportions and thick dark outlines. Muted green and brown environment base, warm orange characters that contrast with it, one signal yellow for everything the player can touch. Warm late afternoon light with a playful energetic mood. Strong contrast and clean shapes that stay readable at small size.
```

## Style Token

```text
chunky cartoon, flat shading, thick dark outlines, warm orange on muted green
```

## Palette by Role

| Role | Colors | Notes |
|---|---|---|
| Hero | #E8743B | pops |

## Composition & Layout

Side view, three parallax layers.

## Lighting & Post-processing

Warm.

## Audio Direction

Light.

## Visual Risks

- **VR1 — Blur:** small sprites. **Retire by:** look-dev.

## Asset List

### ART-1: Style probe
- **Kind:** concept
- **Target:** `assets/concepts/probe.png`
- **Prompt:** hero on a hill
- **Placeholder:** none
- **Milestone:** Prototype

### ART-2: Hero 3D
- **Kind:** character
- **Target:** `assets/characters/hero.tscn`
- **Prompt:** thin hero
- **Formula omit:** , huge muscles
- **Clips:** idle=0:loop walk=30:loop jump=86:once
- **Placeholder:** capsule with two legs
- **Milestone:** Prototype

### ART-3: Hero 2D
- **Kind:** character2d
- **Target:** `assets/characters/hero2d.tres`
- **Prompt:** thin hero, side view
- **Clips:** idle=idle:loop:8f run=run:loop:12f:14fps hurt=custom:once:6f
- **Clip prompts:** hurt: recoils backwards, eyes shut
- **Placeholder:** two rectangles
- **Milestone:** Prototype

### ART-4: Crate
- **Kind:** prop
- **Target:** `assets/props/crate.glb`
- **Prompt:** wooden crate
- **Placeholder:** box
- **Milestone:** MVP

### ART-5: Coin
- **Kind:** sprite
- **Target:** `assets/sprites/coin.png`
- **Prompt:** gold coin
- **Placeholder:** yellow circle
- **Milestone:** MVP

### ART-6: Jump sound
- **Kind:** sfx
- **Target:** `assets/audio/sfx/jump.wav`
- **Prompt:** short hop
- **Placeholder:** silence
- **Milestone:** MVP

### ART-7: Wall
- **Kind:** texture
- **Target:** `assets/textures/wall`
- **Prompt:** brick wall
- **Placeholder:** flat brown
- **Milestone:** MVP
