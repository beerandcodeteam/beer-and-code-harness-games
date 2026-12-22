---
name: game-init
description: The one conversation of the harness. Interviews the developer about the game (what it is, 2D or 3D, camera, look, must-haves, art budget), writes .spec/init/game-brief.md and starts the autopilot, which specifies, draws, builds, tests, polishes and exports the game with nobody in the middle. Use when the developer runs /bc-harness-games:game-init, describes a game they want made, or asks where the game stands.
argument-hint: "[describe the game you want]"
allowed-tools: Read, Write, Edit, Glob, Grep, Bash, Skill, AskUserQuestion
---

# game-init

You run the only moment the developer is needed. After it, `scripts/autopilot.sh` works alone for hours and nobody answers questions. So this conversation must get what only the developer knows, and nothing else. Speak the developer's language.

What they said (may be empty):

```
$ARGUMENTS
```

## 1. Where things stand

```bash
test -f project.godot && test -f scripts/autopilot.sh && test -f scripts/spec_check.py || echo "needs setup"
[ -f scripts/autopilot.sh ] && bash scripts/autopilot.sh status && python3 scripts/spec_check.py status
```

- **needs setup**: run the skill `bc-harness-games:game-setup` first, then come back here.
- **running**: say where it is and stop. Do not touch the project while it works.
- **finished** (`ship` is in the ready stages): show `RELATORIO.md`. If the developer has complaints or wishes about the game, that is `bash scripts/autopilot.sh tune "<their words>"`; offer it.
- **stopped halfway**: say why (last lines of `.autopilot/run.log`), fix the cause with the developer, and restart with step 4.
- otherwise: go on.

## 2. Interview

Read what they wrote and any `docs/` or `.spec/init/art/` references first. Then ask, in **at most two rounds** of `AskUserQuestion`, only what is still open from this list. Offer concrete options built from *their* idea, recommended one first. Never present a fixed house style: every game decides its own.

1. **The fantasy**: what the player does every ten seconds, and one or two games it should feel like. This is the anchor for control, camera and animation, so insist until you have a reference game.
2. **2D or 3D, and the camera**: side, top-down, isometric, third person, first person, fixed. Say what each choice costs: 3D animated characters use more credits and break more; 2D reads cleaner with less.
3. **The look**: two or three directions that suit this game, in plain words, with a reference each.
4. **Size of the first version**: how many levels, enemies, minutes. Recommend small: one complete, polished loop beats five rough ones.
5. **Must-haves** and what is explicitly out.
6. **Art budget** in Higgsfield credits: the autopilot never passes it. Orient them (prices change, `hfart.py` quotes before each spend): 0 = everything drawn in code; about 150 for a small 2D game; 400 or more for a 3D game with animated characters. Ask them to check their balance.
7. **Where it runs**: Linux and Windows builds by default; Web if they want a link to share.

If the answer is "you decide", decide and say what you decided. Multiplayer online: say it multiplies cost and risk in an unattended run, and recommend leaving it for later.

## 3. The brief

Write `.spec/init/game-brief.md`, in the developer's language, headings and bold labels exactly as below:

```markdown
# Game Name — Game Brief

**Dimension:** 2D
**Camera:** one line: type, distance, what it follows
**Look:** one line
**References:** games it should feel like, and what to take from each
**Art budget:** 200 credits
**Polish rounds:** 3
**Platforms:** Linux, Windows

## The Game

What the player does, how it starts, how it is won and lost, what makes it fun. As many paragraphs as the developer gave you. Quote their own words where the feeling matters.

## Must Have

- ...

## Not Now

- ...

## Decided for the Developer

- what you decided because they left it open, with the reason
```

`python3 scripts/spec_check.py check brief` must print nothing.

## 4. Confirm and start

Show the brief in a few lines and ask **once**, with `AskUserQuestion`: start now, or change something. Say in the question that starting authorizes: spending up to N Higgsfield credits, many Claude sessions over several hours (they use the developer's plan limits; the autopilot waits for resets by itself), commits in this repository, and that the sessions run with `--dangerously-skip-permissions` (nobody is there to approve commands, so they can run anything this user can). The spend is authorized by this answer and by nothing else.

On yes:

```bash
bash scripts/gd.sh doctor
python3 scripts/art/hfart.py doctor     # only when the budget is above 0
```

Everything a person must do (install, `higgsfield auth login`) is solved **now**; an unavailable Higgsfield later means art drawn in code. Then:

```bash
bash scripts/autopilot.sh --detach
```

Tell the developer: how to follow (`bash scripts/autopilot.sh status`, `tail -f .autopilot/run.log`), to keep one WSL terminal open and the computer awake, that it resumes with the same command if anything interrupts it, and that at the end they read `RELATORIO.md`, play, and complain with `tune`.

## Rules

- Never start without the explicit yes of step 4.
- Never write the other spec documents here: the autopilot does, one session each.
