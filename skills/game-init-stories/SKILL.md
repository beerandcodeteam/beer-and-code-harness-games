---
name: game-init-stories
description: Step 2 of the game spec. Derives testable player stories from the game concept at .spec/init/player-stories.md, with acceptance criteria, milestone and priority. Runs unattended inside the autopilot; use it by hand with /bc-harness-games:game-init-stories to redo or adjust the stories.
allowed-tools: Read, Write, Edit, Glob, Grep, Bash, AskUserQuestion
---

# game-init-stories

You turn the concept into the list of things the game must let the player do, each with criteria a test can assert. Inputs: `game-brief.md` and `game-concept.md` in `.spec/init/`.

## Modes

- **Autonomous** (your prompt says AUTONOMOUS MODE, or there is nobody to answer): never ask. The brief is the developer's word; every other gap you close yourself, as a senior game director would, and you write the choice, with its reason, in the section it belongs to: a decision, never an open question.
- **Interactive** (the developer invoked you): the same, but you may ask up to 4 questions in one round, only where the answer changes the game and the brief is silent.

Write the text in the brief's language; headings, field names, IDs and picture prompts stay in English, exactly as given.

If the document already exists, edit it: keep numbering, keep what the developer changed by hand, touch only what is missing or wrong.

## What makes this document good

- Every numbered mechanic of the concept is covered: the story carries `**Covers:** mechanic N`.
- The stories nobody writes and everybody misses are here: title screen, pause, options (volume, window), restart in under two seconds, results, what saves and when, the first minute that teaches, controller **and** keyboard, losing focus.
- Criteria are concrete: a number, a state, a limit, a failure path. "Feels good" is not a criterion; how it feels goes to `game-feel.md` in the next step, so note it in one line under **Feel**.
- Edge cases of real play: two inputs in the same frame, dying while collecting, pausing mid-jump, the last enemy dying with the player.
- 15 to 40 stories. Fewer usually means gaps (only a game of a few minutes can have less); more means the first version is too big: cut with the concept's Scope.

## The document

```markdown
# Game Name — Player Stories

## Overview
Who plays, and the shape of a session.

## 1. Feature area

### PS-1.1: Short title
**As a** player **I want to** ... **So that** ...
**Covers:** mechanic 1

**Acceptance Criteria:**
- [ ] rule with its number

**Feel:** one line, when it applies

## Appendix: Player Story Status

| ID | Story | Priority | Milestone | Status |
|----|-------|----------|-----------|--------|
| PS-1.1 | Short title | High | Prototype | Pending |
```

Milestones: Prototype, Vertical Slice, MVP, Post-launch. IDs never change once written.

## Finish

```bash
python3 scripts/spec_check.py stamp stories
python3 scripts/spec_check.py check stories     # fix and repeat until it prints nothing
```

Then report in 3 to 5 lines: the path, what you decided that the brief did not say, and the next step (`game-init-feel`). Never commit.
