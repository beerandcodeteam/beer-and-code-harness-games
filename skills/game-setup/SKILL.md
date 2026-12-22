---
name: game-setup
description: Prepares a folder to make a Godot game with this harness - creates or detects the project, installs the tooling (autopilot, ralph, gates, art tool), downloads Godot and a virtual display without root, and checks what is missing. Use when the developer runs /bc-harness-games:game-setup, starts a new game, updates the plugin, or game-init reports missing tooling.
argument-hint: "[name of the game]"
allowed-tools: Read, Bash, Glob, Grep, AskUserQuestion
---

# game-setup

Request (may be empty):

```
$ARGUMENTS
```

## 1. Project

From the root of the game's folder:

- `project.godot` exists: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/install.sh" --dry-run .`
- empty or new folder: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/install.sh" --dry-run --new "Game Name" .` (ask for the name if you do not have it; a codename is fine)
- a folder with something else in it: say what is there and ask where the game should live. Never turn an unrelated project into a game.

On WSL the folder must be in the Linux file system (`~/...`), not under `/mnt/c`: there every gate is many times slower.

Show in one line what will be installed, then run it without `--dry-run`. Exit 2 means files of the harness were changed in the project (`DIFERENTE`): say what differs, and use `--force` only with a yes and with those files committed.

## 2. Tools

```bash
bash scripts/gd.sh setup --python --templates    # Godot, virtual display, Python for art, export templates (~1.2 GB download)
bash scripts/gd.sh doctor
python3 scripts/art/hfart.py doctor
```

All of it goes to `~/.local/share/`, without root. What needs the developer, with the exact command to type after `!`:

- Higgsfield absent or old: `npm install -g @higgsfield/cli@latest`; not logged in: `higgsfield auth login`. Only needed for AI art; without it the game is drawn in code.
- Virtual display failed: `sudo apt-get install -y xvfb`. Without it the gates still run, but crawl when the Windows screen turns off.
- Git LFS (optional): `sudo apt-get install -y git-lfs && git lfs install`. Without it the images are committed as ordinary files and the repository grows faster.

## 3. Close

Say what is ready and what is missing. If the developer came to make a game, continue with the skill `bc-harness-games:game-init`.

## Rules

- Do not commit, except the first commit of a project created here with `--new`, which the installer makes.
- Never spend Higgsfield credits here.
