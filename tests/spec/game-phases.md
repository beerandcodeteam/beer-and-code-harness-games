# Fixture — Game Phases

## Overview

Two phases.

## Phase 1: Hero, camera and animation

**Goal:** the hero runs · **Milestone:** Prototype
**Critical:** yes

- [ ] **Task:** the hero runs and jumps
  - **Acceptance criteria:**
    - speeds live in DATA-1
  - **Tests:** sim test_player.gd
  - **Feel check:** FP-1, FP-2, FP-3, FP-4
  - **Traces:** PS-1.1, PS-1.2, SYS-1, DATA-1

## Phase 2: Level

**Goal:** the level · **Milestone:** MVP
**Milestone gate:** yes
**Requires art:** ART-1, ART-2, ART-3, ART-4, ART-5, ART-6, ART-7

- [ ] **Task:** the level is dressed
  - **Acceptance criteria:**
    - the crate is in the scene
  - **Visual check:** shot=level scene=res://scenes/good_2d.tscn camera=main t=1 · expect: the hero in the middle · ref: ArtSource/ART-3/concept.png
  - **Traces:** ART-4

- [ ] **Task:** the attempt is recorded
  - **Acceptance criteria:**
    - attempts.txt exists
  - **Traces:** SYS-1

## Open Questions

- none
