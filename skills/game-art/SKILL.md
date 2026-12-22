---
name: game-art
description: Produces and reviews the game's AI art and animations (the ART-n assets of .spec/init/art-direction.md) through scripts/art/hfart.py and Higgsfield. The autopilot runs its review step alone; use it by hand with /bc-harness-games:game-art to generate, redo, approve or check assets.
argument-hint: "[ART-n ... | status | what to change]"
allowed-tools: Read, Bash, Glob, Grep, Edit, AskUserQuestion
---

# game-art

Request (may be empty):

```
$ARGUMENTS
```

Everything goes through `python3 scripts/art/hfart.py` (run it with `--help` for the commands). It writes the prompts from the art direction, quotes, generates, cuts out, assembles SpriteFrames and animated scenes, and keeps the state in `ArtSource/status.tsv`. Never call `higgsfield` directly and never edit `ArtSource/status.tsv` or `assets/` by hand.

## Review step

`hfart.py reviewing` lists what waits and which images to open. **Open every image with the Read tool**, next to the approved style probe, and give one verdict per asset:

- **Concepts of characters**: one figure, whole body, limbs apart from the torso, facing the way the asset asks, clean background. A defect here multiplies in every clip: be strict.
- **Clip sheets** (`clips.png`, one row per clip): the row shows the action it is named after; first and last frame of a loop match; the feet stay at the same height; same character and size in every frame; no extra limbs, no melting. A bad row: `reject ART-n --clip hurt --note "..."` redoes only it; `--clip hurt=173` takes another animation of the library (`hfart.py catalog hit`). Rows with swapped names: `remap`, free.
- **3D models** (`preview.png`): the silhouette of the concept, nothing fused, texture not smeared.
- **Sprites and UI**: cut-out without magenta fringe, readable at game size.
- **Textures**: no visible seam, no strong feature that would repeat.
- **Everything**: does it belong to the same game as the probe?
- **Audio** cannot be heard: approve if the file exists and has a sensible length (`ffprobe`), and say it was not listened to.

`approve ART-n`, or `reject ART-n --note "<what to change, in English, concrete>"`. The note goes into the next prompt: ask for one or two changes, not a list. Three tries per asset. Judge at the size and distance the game shows it: reject what a player would notice, not what a microscope would. After two rejections for the same reason the prompt is the problem: approve the usable, or `fallback ART-n --note "<how code draws it>"`.

**Autonomous mode**: do only this step, for every asset listed, and end. The verdicts are yours. Do not run `gen` or `batch`: the autopilot does.

## By hand

1. `hfart.py doctor`, `list`, `budget`.
2. Quote first: `gen ART-n` or `batch` without `--yes` is free. Show the developer what will be generated and the price, and ask. **Never pass `--yes` without a yes to that price.** `**Art budget:**` in the brief is the ceiling; raising it is the developer's edit.
3. Generate, run the review step, and show the developer the images with your honest reading. By hand, the final approval is theirs.
4. An asset that was `procedural` and now exists, or was replaced: the game picks it up only when code uses it. Suggest `bash scripts/autopilot.sh tune "use the new ART-n ..."`.
