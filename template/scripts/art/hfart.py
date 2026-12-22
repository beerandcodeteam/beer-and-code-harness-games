#!/usr/bin/env python3
"""hfart — AI art and animation production for this Godot game, through the Higgsfield CLI.

Reads the asset list (ART-n) and the style contract from .spec/init/art-direction.md, generates each
asset, places it at its Target under assets/ and tracks the review in ArtSource/status.tsv.
Animated characters come out ready to play: SpriteFrames (2D) or a scene with an AnimationPlayer (3D).

Spending credits ALWAYS needs --yes, and never goes past **Art budget:** of .spec/init/game-brief.md
(ArtSource/ledger.tsv holds what was spent). Without --yes, gen and batch print the plan and the price.

Commands
  list                          every asset: kind, status, next stage, target
  show     ART-n                fields and the exact commands the next stage sends
  gen      ART-n [--yes]        run the next stage of one asset
  batch    [--yes] [--limit N] [--workers N]   next stage of every asset that is ready, in parallel
  reviewing                     what waits for a verdict, and which images to look at
  approve  ART-n                accept what is under review
  reject   ART-n --note "..."   send back; the note goes into the next prompt
           [--concept]          redo from the concept image
           [--clip NAME[=SRC]]  redo only this clip, optionally from another source
  remap    ART-n CLIP=ANIM ...  the file's animations were matched to the wrong clips (free)
  fallback ART-n --note "..."   give up on AI for this asset: the game draws it in code
  settle                        fallback for everything still open (end of the art stage)
  check    ART-n ...            exit 0 only if every asset is approved
  budget                        cap, spent, left
  catalog  WORDS                animation ids of the 3D library (free)
  build                         rebuild SpriteFrames and animated scenes from what is on disk (free)
  doctor                        CLI version, login, numpy/pillow

Stages
  character, character2d, prop, environment:  pending -> concept-review -> concept-ok -> review -> approved
  everything else:                            pending -> review -> approved
  any -> procedural (fallback)

Python 3.9+. Run from the project root.
"""

from __future__ import annotations

import argparse
import datetime as _dt
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import threading
import time
import urllib.request
import zipfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path.cwd()
SPEC = ROOT / ".spec/init/art-direction.md"
BRIEF = ROOT / ".spec/init/game-brief.md"
SRC_DIR = ROOT / "ArtSource"
STATUS = SRC_DIR / "status.tsv"
LEDGER = SRC_DIR / "ledger.tsv"
HERE = Path(__file__).resolve().parent
MIN_CLI = (1, 2, 5)  # older ones refuse rigged models ("Unsupported validation rules")
MAX_TRIES = 3
TICK = chr(96)

ANIMATED = {"character", "character2d"}
TWO_STAGE = {"character", "character2d", "prop", "environment"}
ONE_STAGE = {"sprite", "background", "texture", "ui", "concept", "sfx", "music", "voice"}
KINDS = TWO_STAGE | ONE_STAGE
AUDIO = {"sfx", "music", "voice"}

ART_ROOT = "assets/"
TARGET_EXT = {
    "character": {".tscn"}, "character2d": {".tres"}, "prop": {".glb"}, "environment": {".glb"},
    "sprite": {".png"}, "background": {".png"},
    "texture": {""},  # a prefix: <prefix>_basecolor.png, _normal, _roughness, _height
    "ui": {".png"}, "concept": {".png"},
    "sfx": {".wav", ".mp3", ".ogg"}, "music": {".wav", ".mp3", ".ogg"}, "voice": {".wav", ".mp3", ".ogg"},
}

# Default model per kind (the last stage for two-stage kinds). The asset's **Model:** wins.
DEFAULT_MODEL = {
    "character": "image_to_3d", "prop": "image_to_3d", "environment": "image_to_3d", "character2d": "autosprite",
    "sprite": "gpt_image_2", "background": "gpt_image_2", "texture": "gpt_image_2", "ui": "gpt_image_2",
    "concept": "gpt_image_2", "sfx": "seed_audio", "music": "elevenlabs_music_v2_5", "voice": "seed_audio",
}
DEFAULT_CONCEPT_MODEL = "gpt_image_2"
CLIP_MODEL_3D = "meshy_multi_animation"

# Default params per (kind, model). The asset's **Params:** line overrides them.
DEFAULT_PARAMS = {
    ("character", "image_to_3d"): {"should_texture": "true", "enable_rigging": "true", "pose_mode": "a-pose",
                                   "should_remesh": "true", "topology": "triangle", "target_polycount": "15000",
                                   "rigging_height_meters": "1.8"},
    ("prop", "image_to_3d"): {"should_texture": "true", "should_remesh": "true", "topology": "triangle",
                              "target_polycount": "3000"},
    ("environment", "image_to_3d"): {"should_texture": "true", "should_remesh": "true", "topology": "triangle",
                                     "target_polycount": "5000"},
    ("character2d", "autosprite"): {"frame_size": "256", "video_tier": "turbo", "is_humanoid": "true"},
    ("texture", "gpt_image_2"): {"aspect_ratio": "1:1", "quality": "high", "resolution": "1k"},
    ("sprite", "gpt_image_2"): {"background": "opaque", "quality": "high", "resolution": "1k"},  # keyed: chroma_key
    ("ui", "gpt_image_2"): {"background": "opaque", "quality": "high", "resolution": "1k"},
    ("background", "gpt_image_2"): {"aspect_ratio": "16:9", "quality": "high", "resolution": "2k"},
    ("concept", "gpt_image_2"): {"aspect_ratio": "16:9", "quality": "high", "resolution": "1k"},
    ("sfx", "seed_audio"): {"format": "wav", "sample_rate": "44100"},
    ("voice", "seed_audio"): {"format": "wav", "sample_rate": "44100"},
    ("music", "elevenlabs_music_v2_5"): {"duration": "60", "force_instrumental": "true"},
}
CONCEPT_PARAMS = {"aspect_ratio": "1:1", "quality": "high", "resolution": "1k", "background": "opaque"}

KEYED = ("on a solid flat pure magenta #FF00FF background that fills the whole image, no checkerboard, no shadow, "
         "no magenta inside the subject, no text")
# Kind suffix — framing rules appended after the per-asset prompt.
SUFFIX = {
    "character": ("Single character only, full body in frame, standing in a neutral A-pose with straight arms "
                  "angled about 45 degrees down from the shoulders, hands well clear of the hips, and legs slightly "
                  "apart, three-quarter isometric view, pure flat white background, "
                  "no shadow, no ground, no props overlapping the silhouette, no text."),
    "character2d": ("Single character only, full body in frame with empty margin above the head and below the feet, "
                    "neutral standing pose ready to move, plain flat white background, no shadow, no ground, no text."),
    "prop": ("Single object only, whole object in frame and centered, three-quarter isometric view, pure flat white "
             "background, no shadow, no ground, no text."),
    "environment": ("Single environment piece only, whole piece in frame, three-quarter isometric view, pure flat "
                    "white background, no shadow, no ground, no text."),
    "sprite": f"Single game sprite, whole subject in frame and centered, {KEYED}, crisp edges.",
    "background": "Wide game background layer, no characters, no interface, no text, calm area where the action happens.",
    "texture": ("Seamless tileable texture, the left edge continues into the right edge and the top edge into the "
                "bottom edge, orthographic top-down view, flat even lighting, no shadows, no vignette, no perspective, "
                "square 1:1."),
    "ui": f"Single isolated UI element, centered, {KEYED} unless specified, crisp edges.",
    "concept": "",
    "sfx": "Single isolated sound effect, dry studio recording, no music, no voice.",
    "music": "Instrumental, no vocals, seamless loop.",
    "voice": "",
}
SPRITE_KINDS = {"idle", "walk", "run", "attack", "jump", "custom"} | {
    f"iso_{m}_{d}" for m in ("idle", "walk", "run", "jump") for d in ("up", "northeast", "right", "southeast", "down")}
LOOPS = re.compile(r"idle|walk|run|swim|fly|hover|climb|crouch|crawl", re.I)
MILESTONES = ["prototype", "vertical slice", "mvp", "post-launch"]


# ---------------------------------------------------------------- spec parsing

class SpecError(Exception):
    pass


def fenced_block(text: str, heading: str) -> str:
    m = re.search(rf"^{re.escape(heading)}\s*$(.*?)(?=^## |\Z)", text, re.M | re.S)
    if not m:
        raise SpecError(f"missing section '{heading}' in {SPEC}")
    b = re.search(r"```[a-z]*\n(.*?)\n```", m.group(1), re.S)
    if not b or not b.group(1).strip():
        raise SpecError(f"section '{heading}' has no fenced block")
    return b.group(1).strip()


def parse_clips(aid: str, kind: str, line: str, prompts: str) -> dict:
    """**Clips:** name=source[:loop|:once][:<n>f][:<n>fps] ...  source: library id (3D) or autosprite kind (2D)."""
    said = {k.strip().lower(): v.strip() for k, v in
            (p.split(":", 1) for p in re.split(r"\s+·\s+", prompts) if ":" in p)}
    clips = {}
    for name, rest in re.findall(r"([a-z][a-z0-9_]*)=(\S+)", line.replace(TICK, " ")):
        source, *opts = rest.strip(",").split(":")
        c = {"source": source, "loop": bool(LOOPS.search(name)), "frames": 12, "fps": 12, "prompt": said.get(name, "")}
        for o in opts:
            if o in ("loop", "once"):
                c["loop"] = o == "loop"
            elif re.fullmatch(r"\d+f", o):
                c["frames"] = int(o[:-1])
            elif re.fullmatch(r"\d+fps", o):
                c["fps"] = int(o[:-3])
            else:
                raise SpecError(f"{aid}: clip {name}: unknown option '{o}' (loop, once, 12f, 12fps)")
        if kind == "character" and not source.isdigit():
            raise SpecError(f"{aid}: clip {name}: '{source}' must be a library id (hfart.py catalog <words>)")
        if kind == "character2d" and source == "custom" and not c["prompt"]:
            raise SpecError(f"{aid}: clip {name} is custom and needs a line in **Clip prompts:** ({name}: <motion>)")
        if kind == "character2d" and source not in SPRITE_KINDS:
            raise SpecError(f"{aid}: clip {name}: '{source}' is not one of {', '.join(sorted(SPRITE_KINDS))}")
        clips[name] = c
    if not clips:
        raise SpecError(f"{aid}: {kind} needs **Clips:** — a character without animation is a statue "
                        "(e.g. idle=0:loop run=14:loop)")
    return clips


def load_spec() -> dict:
    if not SPEC.exists():
        raise SpecError(f"{SPEC} not found — run /bc-harness-games:game-init-art first")
    text = SPEC.read_text(encoding="utf-8")
    formula = fenced_block(text, "## Style Formula")
    token = fenced_block(text, "## Style Token")
    has_texture_style = re.search(r"^## Texture Style\s*$", text, re.M)
    texture = fenced_block(text, "## Texture Style") if has_texture_style else ""
    assets = {}
    for m in re.finditer(r"^### (ART-\d+): (.+?)\s*$(.*?)(?=^### |^## |\Z)", text, re.M | re.S):
        aid, name, body = m.group(1), m.group(2), m.group(3)
        fields = {k.lower(): v.strip() for k, v in re.findall(r"^- \*\*([^*]+):\*\*[ \t]*(.*)$", body, re.M)}
        clean = lambda k: fields.get(k, "").strip(TICK + " ")
        kind = clean("kind").split()[0].lower() if clean("kind") else ""
        if kind not in KINDS:
            raise SpecError(f"{aid}: Kind '{fields.get('kind')}' must be one of {sorted(KINDS)}")
        model = clean("model") or DEFAULT_MODEL[kind]
        params = dict(DEFAULT_PARAMS.get((kind, model), {}))
        for k, v in re.findall(r"([a-z_][a-z0-9_]*)=(\S+)", fields.get("params", "")):
            params[k] = v.strip(TICK)
        target = clean("target")
        if not target.startswith(ART_ROOT):
            raise SpecError(f"{aid}: Target must live under {ART_ROOT} (got '{target}')")
        if target != target.lower() or " " in target:
            raise SpecError(f"{aid}: Target '{target}' must be lowercase without spaces")
        if Path(target).suffix not in TARGET_EXT[kind]:
            raise SpecError(f"{aid}: Target '{target}' — {kind} needs extension {sorted(TARGET_EXT[kind])}")
        if not fields.get("prompt"):
            raise SpecError(f"{aid}: missing **Prompt:**")
        assets[aid] = {
            "id": aid, "name": name, "kind": kind, "model": model, "params": params, "target": target,
            "concept_model": clean("concept model") or DEFAULT_CONCEPT_MODEL,
            "prompt": fields["prompt"], "used_by": fields.get("used by", ""), "milestone": clean("milestone").lower(),
            "placeholder": fields.get("placeholder", ""), "budget": fields.get("budget", ""),
            "reference": clean("reference") or None, "formula_omit": fields.get("formula omit", "").strip(TICK),
            "clips": parse_clips(aid, kind, fields.get("clips", ""), fields.get("clip prompts", ""))
            if kind in ANIMATED else {},
        }
    if not assets:
        raise SpecError("no '### ART-n: <name>' asset blocks found")
    for a in assets.values():
        if a["formula_omit"] and a["formula_omit"] not in formula:
            raise SpecError(f"{a['id']}: **Formula omit:** is not a verbatim clause of the Style Formula")
        if a["reference"]:
            if a["reference"] not in assets:
                raise SpecError(f"{a['id']}: references unknown asset {a['reference']}")
            if assets[a["reference"]]["kind"] not in TWO_STAGE:
                raise SpecError(f"{a['id']}: {a['reference']} must have a concept (character/character2d/prop/environment)")
        for name, src in load_meta(a["id"]).get("clip_source", {}).items():
            if name in a["clips"]:
                a["clips"][name]["source"] = src
    return {"formula": formula, "token": token, "texture_style": texture, "assets": assets}


# ---------------------------------------------------------------- stores

COLS = ["id", "status", "files", "jobs", "updated", "tries", "note"]
_lock = threading.RLock()


def load_status() -> dict:
    rows = {}
    if STATUS.exists():
        lines = STATUS.read_text(encoding="utf-8").splitlines()
        cols = lines[0].split("\t") if lines else COLS
        for line in lines[1:]:
            if line.strip():
                f = line.split("\t") + [""] * len(cols)
                rows[f[0]] = {**dict.fromkeys(COLS, ""), **dict(zip(cols, f))}
    return rows


def save_status(rows: dict) -> None:
    SRC_DIR.mkdir(exist_ok=True)
    (SRC_DIR / ".gdignore").touch()  # raw material: Godot must not import it
    out = ["\t".join(COLS)] + ["\t".join(rows[i].get(c, "").replace("\t", " ").replace("\n", " ") for c in COLS)
                               for i in sorted(rows, key=lambda i: int(i.split("-")[1]))]
    STATUS.write_text("\n".join(out) + "\n", encoding="utf-8", newline="\n")


def row(rows: dict, aid: str) -> dict:
    return rows.setdefault(aid, {**dict.fromkeys(COLS, ""), "id": aid, "status": "pending"})


def touch(r: dict, **kw) -> None:
    r.update(kw)
    r["updated"] = _dt.datetime.now().strftime("%Y-%m-%d %H:%M")


def tries(r: dict) -> int:
    return int(r["tries"] or 0)


def load_meta(aid: str) -> dict:
    p = SRC_DIR / aid / "meta.json"
    return json.loads(p.read_text(encoding="utf-8")) if p.exists() else {}


def save_meta(aid: str, meta: dict) -> None:
    p = SRC_DIR / aid / "meta.json"
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(json.dumps(meta, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")


def budget_cap() -> float | None:
    """Credits the developer authorized up front, or None when there is no brief (every spend is asked)."""
    if not BRIEF.exists():
        return None
    m = re.search(r"^\*\*Art budget:\*\*\s*([0-9]+)", BRIEF.read_text(encoding="utf-8"), re.M)
    return float(m.group(1)) if m else 0.0


def spent() -> float:
    if not LEDGER.exists():
        return 0.0
    return sum(float(l.split("\t")[3]) for l in LEDGER.read_text(encoding="utf-8").splitlines()[1:] if l.strip())


class OverBudget(SystemExit):
    pass


class NotCreated(SystemExit):
    """The service refused or did not answer: no job exists, no credit was spent."""


def reserve(aid: str, stage: str, credits: float | None) -> None:
    """Books the price before the job exists: parallel jobs can never overshoot the cap together."""
    with _lock:
        cap = budget_cap()
        if cap is not None:
            if credits is None:
                raise NotCreated("price unknown, and nothing is spent without knowing it")
            if spent() + credits > cap:
                raise OverBudget(f"{aid}: {credits:g} credits would pass the cap ({spent():g} of {cap:g} spent)")
        SRC_DIR.mkdir(exist_ok=True)
        if not LEDGER.exists():
            LEDGER.write_text("when\tid\tstage\tcredits\n", encoding="utf-8")
        with open(LEDGER, "a", encoding="utf-8", newline="\n") as f:
            f.write(f"{_dt.datetime.now():%Y-%m-%d %H:%M}\t{aid}\t{stage}\t{credits or 0:g}\n")


# ---------------------------------------------------------------- prompts

def stage_of(asset: dict, status: str) -> str | None:
    """What gen produces next: 'concept' or 'final' (None when nothing to do)."""
    if asset["kind"] in TWO_STAGE:
        return {"pending": "concept", "concept-ok": "final"}.get(status)
    return {"pending": "final"}.get(status)


def build_prompt(spec: dict, asset: dict, stage: str, note: str) -> str:
    kind = asset["kind"]
    parts = [asset["prompt"].rstrip(".") + "."]
    if note:
        parts.append(f"Revision request: {note.rstrip('.')}.")
    if kind in AUDIO:
        # audio has no visual style; the formula's mood travels through the asset prompt itself
        parts.append(SUFFIX[kind])
        return " ".join(p for p in parts if p)
    if stage == "final" and kind in TWO_STAGE:
        return spec["token"]  # texture_prompt of image_to_3d: compressed style, <=600 chars
    parts.append(SUFFIX[kind])
    # **Formula omit:** drops one clause that fights this asset (e.g. "huge muscles" on a thin body); every other
    # word of the formula stays verbatim.
    formula = spec["formula"]
    if asset["formula_omit"]:
        formula = formula.replace(asset["formula_omit"], "")
    if kind == "texture":
        # A full formula makes the model fill an empty surface with its characters. Textures get the formula's
        # sentences that do not describe figures, kept byte-identical, so material, palette and light still match.
        parts.append(texture_style(formula, spec["texture_style"]))
        return " ".join(p for p in parts if p)
    parts.append(formula)  # byte-identical style contract, always last
    return " ".join(p for p in parts if p)


FIGURE_WORDS = re.compile(r"\b(figures?|characters?|limbs?|hands?|heads?|faces?|eyes|mouth|muscles?|silhouettes?)\b", re.I)


def texture_style(formula: str, material: str = "") -> str:
    """Material-only lead, the optional ## Texture Style of the spec, then the formula sentences with no
    figure/character vocabulary, verbatim."""
    kept = [s for s in re.split(r"(?<=\.)\s+", formula.strip()) if s and not FIGURE_WORDS.search(s)]
    lead = "Material surface only: no characters, no figures, no people, no objects, no props."
    return " ".join(p for p in [lead, material, *kept] if p)


def flags(params: dict) -> list:
    out = []
    for k, v in params.items():
        out += [f"--{k}", v]
    return out


def build_commands(spec: dict, asset: dict, stage: str, note: str, redo: set | None = None) -> list:
    """[(label, command)] of one stage. Labels: concept, final, model, clips (3D), clip:<name> (2D)."""
    src = SRC_DIR / asset["id"]
    concept = (src / "concept.png").relative_to(ROOT).as_posix()
    if stage == "concept":
        cmd = [asset["concept_model"], "--prompt", build_prompt(spec, asset, stage, note)]
        if asset["reference"]:
            # Same character, another body or outfit: drawn from the referenced asset's approved concept.
            ref = SRC_DIR / asset["reference"] / "concept.png"
            if not ref.exists():
                raise SystemExit(f"{asset['id']}: reference {ref} missing — generate {asset['reference']}'s concept first")
            cmd += ["--image-references", ref.relative_to(ROOT).as_posix()]
        return [("concept", cmd + flags(CONCEPT_PARAMS))]
    if asset["kind"] == "character2d":
        out = []
        for name, c in asset["clips"].items():
            if redo and name not in redo:
                continue
            p = {**asset["params"], "kind": c["source"], "frame_count": str(c["frames"]), "with_sound": "false"}
            if c["source"] == "custom":
                p["name"] = name
                p["prompt"] = c["prompt"] + (f". {note}" if note else "")
            out.append((f"clip:{name}", [asset["model"], "--image", concept, *flags(p)]))
        return out
    if asset["kind"] in TWO_STAGE:
        out = []
        url = load_meta(asset["id"]).get("model_url") if redo else None
        if not url:
            params = dict(asset["params"])
            if params.get("should_texture") == "true":
                params.setdefault("texture_prompt", build_prompt(spec, asset, stage, note)[:600])
            out.append(("model", [asset["model"], "--image", concept, *flags(params)]))
        if asset["kind"] == "character":
            ids = "[" + ",".join(c["source"] for c in asset["clips"].values()) + "]"
            out.append(("clips", [CLIP_MODEL_3D, "--model_url", url or "https://example.com/model.glb",
                                  "--animation_action_ids", ids, "--height_meters",
                                  asset["params"].get("rigging_height_meters", "1.8")]))
        return out
    return [("final", [asset["model"], "--prompt", build_prompt(spec, asset, stage, note), *flags(asset["params"])])]


# ---------------------------------------------------------------- tools

def hf_bin() -> str:
    b = os.environ.get("HIGGSFIELD_BIN") or shutil.which("higgsfield") or shutil.which("hf")
    if not b:
        raise SystemExit("higgsfield CLI not found — npm install -g @higgsfield/cli@latest")
    return b


def hf(args: list, timeout: int = 120) -> str:
    p = subprocess.run([hf_bin(), *args, "--json"], capture_output=True, text=True, encoding="utf-8",
                       errors="replace", timeout=timeout)
    if p.returncode != 0:
        raise SystemExit(f"higgsfield {' '.join(args[:2])} failed ({p.returncode}):\n{p.stderr.strip() or p.stdout.strip()}")
    return p.stdout


def parse_json_loose(out: str):
    out = out.strip()
    try:
        return json.loads(out)
    except json.JSONDecodeError:
        return [json.loads(l) for l in out.splitlines() if l.strip().startswith(("{", "["))]


def find_key(obj, key: str) -> list:
    found = []
    if isinstance(obj, dict):
        for k, v in obj.items():
            if k == key and isinstance(v, (str, int, float)) and v:
                found.append(v)
            found += find_key(v, key)
    elif isinstance(obj, list):
        for v in obj:
            found += find_key(v, key)
    return found


def find_urls(obj) -> list:
    blob = json.dumps(obj)
    return re.findall(r"https?://[^\"\s]+?\.(?:png|jpe?g|webp|glb|gltf|fbx|obj|zip|wav|mp3|ogg)(?=[\"?])", blob)


def download(url: str, dest: Path) -> Path:
    dest.parent.mkdir(parents=True, exist_ok=True)
    with urllib.request.urlopen(url, timeout=300) as r, open(dest, "wb") as f:
        shutil.copyfileobj(r, f)
    return dest


def job_ids(created) -> list:
    """Job ids from `generate create --json`: objects with "id", or a bare list of id strings."""
    ids = find_key(created, "id")
    if isinstance(created, str):
        ids.append(created)
    elif isinstance(created, list):
        ids += [v for v in created if isinstance(v, str)]
    return [str(i) for i in ids if re.fullmatch(r"[0-9a-f-]{36}", str(i))]


def price(cmd: list) -> float | None:
    got = find_key(parse_json_loose(hf(["generate", "cost", *cmd], timeout=300)), "credits")
    return float(got[0]) if got else None


def run_job(cmd: list) -> tuple[str, list]:
    """Creates a job, waits for it, returns (job_id, result urls)."""
    try:
        out = hf(["generate", "create", *cmd], timeout=600)
    except SystemExit as e:
        raise NotCreated(str(e))
    created = parse_json_loose(out)
    ids = job_ids(created)
    if not ids:
        raise SystemExit(f"could not read the job id from:\n{json.dumps(created)[:1500]}")
    job = ids[0]
    print(f"  job {job} — waiting…", flush=True)
    for left in (3, 2, 1, 0):  # the job is paid for: a network blip must not lose it
        try:
            hf(["generate", "wait", job, "--timeout", "45m", "--quiet"], timeout=2900)
            got = parse_json_loose(hf(["generate", "get", job]))
            break
        except SystemExit:
            if not left:
                raise
            time.sleep(15)
    status = (find_key(got, "status") or ["?"])[0]
    if status != "completed":
        raise SystemExit(f"job {job} ended with status '{status}'")
    urls = list(dict.fromkeys([str(u) for u in find_key(got, "result_url")] + find_urls(got)))
    if not urls:
        raise SystemExit(f"job {job} completed without a result URL:\n{json.dumps(got)[:1500]}")
    return job, urls


def ext_of(url: str) -> str:
    return Path(url.split("?")[0]).suffix.lower()


def chroma_key(src: Path, dst: Path) -> None:
    """Magenta background -> alpha. Keyed on magenta-ness min(R,B)-G, so purple/pink UI colors survive."""
    import numpy as np
    from PIL import Image
    rgb = np.asarray(Image.open(src).convert("RGB")).astype(np.float32)
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    k = np.minimum(r, b) - g
    alpha = 1.0 - np.clip((k - 100.0) / 100.0, 0.0, 1.0)
    spill = np.clip(k, 0, None) * (1.0 - alpha)  # pull the magenta fringe out of soft edges
    rgb[..., 0] -= spill
    rgb[..., 2] -= spill
    out = np.dstack([np.clip(rgb, 0, 255), alpha * 255.0]).astype(np.uint8)
    Image.fromarray(out, "RGBA").save(dst)


def trim(path: Path, margin: int = 4) -> None:
    """Cuts the transparent border, so the sprite's size in the game is the size of the drawing."""
    from PIL import Image
    img = Image.open(path)
    box = img.getchannel("A").point(lambda a: 255 if a > 16 else 0).getbbox()
    if box:
        l, t, r, b = box
        img.crop((max(0, l - margin), max(0, t - margin), min(img.width, r + margin), min(img.height, b + margin))).save(path)


def to_png(src: Path, dst: Path) -> None:
    dst.parent.mkdir(parents=True, exist_ok=True)
    if src.suffix == ".png":
        shutil.copyfile(src, dst)
    else:
        from PIL import Image
        Image.open(src).convert("RGBA").save(dst)


def read_grid(sheet: Path, cell: int, frames: int) -> dict:
    """Columns, rows and used cells of a sprite sheet made of square cells."""
    import numpy as np
    from PIL import Image
    img = Image.open(sheet).convert("RGBA")
    w, h = img.size
    if w % cell or h % cell:
        # the service may scale the sheet: accept the square grid that holds the frames
        fits = [c for c in range(1, frames + 1)
                if w % c == 0 and h % -(-frames // c) == 0 and w // c == h // -(-frames // c)]
        if not fits:
            raise SystemExit(f"{sheet.name}: {w}x{h} is not a grid of {frames} square frames")
        cell = w // fits[0]
    cols, rows = w // cell, h // cell
    alpha = np.asarray(img)[..., 3]
    used = [i for i in range(cols * rows)
            if alpha[i // cols * cell:(i // cols + 1) * cell, i % cols * cell:(i % cols + 1) * cell].max() > 16]
    if not used:
        raise SystemExit(f"{sheet.name}: empty sheet")
    return {"cols": cols, "rows": rows, "frames": min(max(used) + 1, max(frames, 1))}


def glb_animations(path: Path) -> list:
    data = path.read_bytes()
    if data[:4] != b"glTF":
        raise SystemExit(f"{path.name} is not a GLB")
    size = struct.unpack_from("<I", data, 12)[0]
    doc = json.loads(data[20:20 + size])
    return [a.get("name") or f"Animation_{i}" for i, a in enumerate(doc.get("animations", []))]


def fetch_glbs(urls: list, folder: Path, stem: str) -> list:
    """Downloads every GLB of a job result (or the ones inside its zip)."""
    out = [download(u, folder / f"{stem}_{i}.glb") for i, u in enumerate(u for u in urls if ext_of(u) == ".glb")]
    if not out:
        for i, u in enumerate(u for u in urls if ext_of(u) == ".zip"):
            z = download(u, folder / f"{stem}_{i}.zip")
            with zipfile.ZipFile(z) as f:
                for n in sorted(x for x in f.namelist() if x.lower().endswith(".glb")):
                    p = folder / f"{stem}_{len(out)}.glb"
                    p.write_bytes(f.read(n))
                    out.append(p)
            z.unlink()
    return out


def catalog_names(ids: list) -> dict:
    """{id: name} of the 3D animation library. Empty when it cannot be read: then clips map by order."""
    out = {}
    for one in ids:
        try:
            got = parse_json_loose(hf(["preset", "list", "animation-action", "--query", one, "--limit", "100", "--json"]))
            out.update({str(i["id"]): i["name"] for i in got.get("items", []) if str(i["id"]) == one})
        except (SystemExit, Exception):
            return {}
    return out


def map_clips(files: list, clips: dict, catalog: dict) -> tuple:
    """({clip: (file, animation)}, certain). By name first: files list animations in any order. When the
    names say nothing it falls back to the order asked, and the reviewer is told to check."""
    plain = lambda s: re.sub(r"[^a-z0-9]", "", s.lower())
    pool = [(f, a) for f in files for a in glb_animations(f)]
    pool = [p for p in pool if not re.search(r"t-?pose|\brest\b|\bbind\b", p[1], re.I)] or pool
    if len(pool) < len(clips):
        raise SystemExit(f"asked for {len(clips)} clips ({', '.join(clips)}), got {len(pool)}: {', '.join(a for _f, a in pool)}")
    found = {}
    for name, c in clips.items():
        wanted = [plain(w) for w in (catalog.get(c["source"], ""), name) if w]
        for test in (lambda a, w: a == w, lambda a, w: w in a):
            hits = [p for w in wanted for p in pool if test(plain(p[1]), w)]
            if hits:
                found[name] = hits[0]
                break
    if len(found) == len(clips) and len(set(found.values())) == len(clips):
        return found, True
    if len(pool) != len(clips):
        raise SystemExit(f"cannot tell which animation is which: asked {', '.join(clips)}; got {', '.join(a for _f, a in pool)}")
    return dict(zip(clips, pool)), len(clips) == 1


# ---------------------------------------------------------------- production

def produce(spec: dict, asset: dict, stage: str, note: str, redo: set) -> dict:
    """Runs one stage (already booked). Returns the new status fields. Touches only this asset's files."""
    aid, kind = asset["id"], asset["kind"]
    src = SRC_DIR / aid
    src.mkdir(parents=True, exist_ok=True)
    target = ROOT / asset["target"]
    target.parent.mkdir(parents=True, exist_ok=True)
    meta = load_meta(aid)
    jobs = []
    rel = lambda p: p.relative_to(ROOT).as_posix()

    def go(label: str, cmd: list) -> list:
        try:
            job, urls = run_job(cmd)
        except NotCreated as e:
            e.first = not jobs
            raise
        jobs.append(f"{label}:{job}")
        return urls

    commands = build_commands(spec, asset, stage, note, redo)
    if stage == "concept":
        url = go(*commands[0])[0]
        to_png(download(url, src / f"concept_raw{ext_of(url) or '.png'}"), src / "concept.png")
        return {"status": "concept-review", "files": f"ArtSource/{aid}/concept.png", "jobs": jobs, "note": ""}

    if kind == "character2d":
        done = meta.setdefault("clips", {})
        for label, cmd in commands:
            name = label.split(":", 1)[1]
            c = asset["clips"][name]
            urls = [u for u in go(label, cmd) if ext_of(u) in (".png", ".webp")]
            if not urls:
                raise SystemExit(f"{aid}: clip {name}: no image in the result")
            raw = download(urls[0], src / f"{name}{ext_of(urls[0])}")
            sheet = target.with_name(f"{target.stem}_{name}.png")
            to_png(raw, sheet)
            done[name] = {"sheet": rel(sheet), "fps": c["fps"], "loop": c["loop"],
                          **read_grid(sheet, int(asset["params"].get("frame_size", "256")), c["frames"])}
            save_meta(aid, meta)
        files = [asset["target"]] + [v["sheet"] for v in done.values()]
    elif kind in TWO_STAGE:
        model = target if kind != "character" else target.with_name(target.stem + "_model.glb")
        for label, cmd in commands:
            if label == "model":
                urls = [u for u in go(label, cmd) if ext_of(u) == ".glb"]
                if not urls:
                    raise SystemExit(f"{aid}: no GLB in the result")
                download(urls[0], model)
                meta["model_url"] = urls[0]
            else:
                cmd[cmd.index("--model_url") + 1] = meta["model_url"]
                for old in target.parent.glob(f"{target.stem}_clips_*.glb*"):
                    old.unlink()
                got = fetch_glbs(go(label, cmd), target.parent, f"{target.stem}_clips")
                sources = {n: {**c, "source": meta.get("clip_source", {}).get(n, c["source"])} for n, c in asset["clips"].items()}
                mapped, certain = map_clips(got, sources, catalog_names([c["source"] for c in sources.values()]))
                meta["clips"] = {n: {"file": rel(f), "anim": a, "loop": asset["clips"][n]["loop"]} for n, (f, a) in mapped.items()}
                meta["clips_by_order"] = not certain
            save_meta(aid, meta)
        files = [asset["target"]] + ([rel(model)] if model != target else [])
    elif kind == "texture":
        url = go(*commands[0])[0]
        raw = download(url, src / f"raw{ext_of(url)}")
        p = subprocess.run([sys.executable, str(HERE / "vendor" / "pipeline.py"), str(raw), "-o", str(target)],
                           capture_output=True, text=True, encoding="utf-8", errors="replace")
        if p.returncode != 0:
            raise SystemExit(f"texture post-process failed:\n{(p.stdout + p.stderr)[-2000:]}")
        Path(str(target) + "_seamless.png").replace(src / "seamless.png")  # assets/ keeps engine maps only
        files = [rel(f) for f in sorted(target.parent.glob(target.name + "_*.png"))]
    else:
        url = go(*commands[0])[0]
        raw = download(url, src / f"raw{ext_of(url)}")
        if kind in ("ui", "sprite"):
            # gpt_image_2 paints a checkerboard for "transparent": generate on magenta and key it out
            chroma_key(raw, target)
            trim(target)
        elif kind in ("concept", "background"):
            to_png(raw, target)
        elif raw.suffix != target.suffix and shutil.which("ffmpeg"):
            subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", str(raw), str(target)], check=True)
        elif raw.suffix != target.suffix:
            raise SystemExit(f"{aid}: result is {raw.suffix} but Target is {target.suffix} — saved {raw}")
        else:
            shutil.copyfile(raw, target)
        files = [asset["target"]]
    meta.pop("redo", None)
    save_meta(aid, meta)
    return {"status": "review", "files": ";".join(files), "jobs": jobs, "note": ""}


def write_build(spec: dict) -> list:
    """ArtSource/build.json: what build_assets.gd turns into SpriteFrames and animated scenes."""
    res = lambda p: "res://" + p
    out = {"sprites": [], "models": []}
    for aid, a in spec["assets"].items():
        meta = load_meta(aid)
        if a["kind"] == "character2d" and meta.get("clips"):
            out["sprites"].append({"id": aid, "target": res(a["target"]),
                                   "clips": {n: {**c, "sheet": res(c["sheet"])} for n, c in meta["clips"].items()}})
        elif a["kind"] == "character" and meta.get("clips"):
            out["models"].append({"id": aid, "target": res(a["target"]),
                                  "model": res(a["target"][:-len(".tscn")] + "_model.glb"),
                                  "clips": {n: {**c, "file": res(c["file"])} for n, c in meta["clips"].items()}})
        elif a["kind"] in ("prop", "environment") and (ROOT / a["target"]).exists():
            out["models"].append({"id": aid, "target": res(a["target"]), "model": res(a["target"]), "clips": {}})
    SRC_DIR.mkdir(exist_ok=True)
    (SRC_DIR / "build.json").write_text(json.dumps(out, indent=1) + "\n", encoding="utf-8", newline="\n")
    return [x["id"] for x in out["sprites"] + out["models"]]


def assemble(spec: dict, only: list) -> None:
    """Builds in Godot and renders the previews the reviewer looks at."""
    built = write_build(spec)
    wanted = [i for i in only if i in built]
    if not wanted:
        return
    p = subprocess.run(["bash", "scripts/gd.sh", "assets", "--preview", "--only=" + ",".join(wanted)],
                       capture_output=True, text=True, encoding="utf-8", errors="replace")
    print("\n".join(l for l in p.stdout.splitlines() if l.startswith("[assets]")))
    if p.returncode != 0:
        print(f"build in Godot failed:\n{(p.stdout + p.stderr)[-2500:]}")


def images_of(aid: str, r: dict) -> list:
    if r["status"] == "concept-review":
        return [f"ArtSource/{aid}/concept.png"]
    own = [f"ArtSource/{aid}/{n}" for n in ("concept.png", "preview.png", "clips.png") if (SRC_DIR / aid / n).exists()]
    return own or [f for f in r["files"].split(";") if f.endswith(".png") and "_normal" not in f]


# ---------------------------------------------------------------- commands

def cmd_list(spec, rows, _a):
    print(f"{'ID':<8} {'KIND':<12} {'STATUS':<15} {'NEXT':<8} {'MILESTONE':<15} TARGET")
    for aid, a in spec["assets"].items():
        st = row(rows, aid)["status"]
        print(f"{aid:<8} {a['kind']:<12} {st:<15} {stage_of(a, st) or '-':<8} {a['milestone'] or '-':<15} {a['target']}")


def redo_of(aid: str) -> set:
    return set(load_meta(aid).get("redo", []))


def cmd_show(spec, rows, a):
    asset, r = spec["assets"][a.id], row(rows, a.id)
    stage = stage_of(asset, r["status"])
    print(json.dumps(asset, indent=2, ensure_ascii=False))
    print(f"\nstatus: {r['status']} · tries: {tries(r)} · files: {r['files'] or '-'} · note: {r['note'] or '-'}")
    if stage:
        for label, cmd in build_commands(spec, asset, stage, r["note"], redo_of(a.id)):
            print(f"\n{label}: higgsfield generate create " + " ".join(f'"{c}"' if " " in c else c for c in cmd))


def quote(spec, asset, r) -> tuple:
    stage = stage_of(asset, r["status"])
    if stage == "final" and asset["kind"] in TWO_STAGE and not (SRC_DIR / asset["id"] / "concept.png").exists():
        raise SystemExit(f"{asset['id']}: concept.png missing — reject it with --concept")
    prices = [price(cmd) for _l, cmd in build_commands(spec, asset, stage, r["note"], redo_of(asset["id"]))]
    return stage, None if None in prices else sum(prices)


def make(spec, rows, aid) -> str | None:
    """Books and produces the next stage of one asset. Returns the problem, or None."""
    asset = spec["assets"][aid]
    with _lock:
        r = row(rows, aid)
    try:
        stage, credits = quote(spec, asset, r)
        reserve(aid, stage, credits)
        print(f"{aid} [{asset['kind']}] {stage}: {credits if credits is not None else '?'} credits", flush=True)
        got = produce(spec, asset, stage, r["note"], redo_of(aid))
    except OverBudget as e:
        return str(e)
    except NotCreated as e:
        if getattr(e, "first", False):
            refund(aid, stage, credits)
        return f"{aid}: not created: {e}"
    except (SystemExit, Exception) as e:  # one asset never takes the batch down
        with _lock:
            touch(r, tries=str(tries(r) + 1))
            save_status(rows)
        return f"{aid}: {e}"
    with _lock:
        got["jobs"] = ",".join([j for j in [r["jobs"]] if j] + got["jobs"])
        touch(r, **got)
        save_status(rows)
    print(f"{aid}: {r['status']} -> {r['files']}", flush=True)
    return None


def cmd_gen(spec, rows, a):
    asset, r = spec["assets"][a.id], row(rows, a.id)
    if not stage_of(asset, r["status"]):
        raise SystemExit(f"{a.id} is '{r['status']}' — nothing to generate (approve or reject it first)")
    if not a.yes:
        stage, credits = quote(spec, asset, r)
        print(f"{a.id} [{asset['kind']}] stage={stage} cost={credits if credits is not None else '?'} credits\n"
              "dry run — nothing generated. Re-run with --yes to spend.")
        return
    problem = make(spec, rows, a.id)
    if problem:
        raise SystemExit(problem)
    assemble(spec, [a.id])


def ready(spec, rows) -> list:
    """Assets whose next stage can run now. Style probes (kind concept) go first and alone: every other
    prompt depends on the style they prove."""
    out = []
    for aid, a in spec["assets"].items():
        r = row(rows, aid)
        if not stage_of(a, r["status"]) or tries(r) >= MAX_TRIES or a["milestone"] == "post-launch":
            continue
        if a["reference"] and r["status"] == "pending" and row(rows, a["reference"])["status"] in ("pending", "concept-review"):
            continue
        out.append(aid)
    probes = [i for i, a in spec["assets"].items()
              if a["kind"] == "concept" and tries(row(rows, i)) < MAX_TRIES and row(rows, i)["status"] in ("pending", "review")]
    if probes:
        return [i for i in out if i in probes]
    rank = {m: i for i, m in enumerate(MILESTONES)}
    return sorted(out, key=lambda i: (rank.get(spec["assets"][i]["milestone"], 9), int(i.split("-")[1])))


def cmd_batch(spec, rows, a):
    todo = ready(spec, rows)[:a.limit]
    if not todo:
        print("batch: nothing ready")
        sys.exit(5)
    if not a.yes:
        total = 0.0
        for aid in todo:
            stage, credits = quote(spec, spec["assets"][aid], row(rows, aid))
            total += credits or 0
            print(f"{aid:<8} {spec['assets'][aid]['kind']:<12} {stage:<8} {credits if credits is not None else '?'}")
        print(f"total: {total:g} credits (dry run — re-run with --yes to spend)")
        return
    with ThreadPoolExecutor(max_workers=a.workers) as pool:
        problems = [p for p in pool.map(lambda i: make(spec, rows, i), todo) if p]
    assemble(spec, [i for i in todo if row(rows, i)["status"] == "review"])
    for p in problems:
        print("PROBLEM " + p)
    refused = [p.split(":")[0] for p in problems if ": not created: " in p]
    if refused and len(problems) == len(todo):
        sys.exit(6)  # nothing went through: the service, not the asset. Nobody loses a try
    for aid in refused:
        touch(row(rows, aid), tries=str(tries(row(rows, aid)) + 1))
        save_status(rows)
    if len([p for p in problems if "would pass the cap" in p]) == len(todo):
        sys.exit(4)  # the budget is over


def cmd_reviewing(spec, rows, _a):
    for aid, asset in spec["assets"].items():
        r = row(rows, aid)
        if r["status"] in ("concept-review", "review"):
            print(f"{aid} · {asset['name']} · {asset['kind']} · {r['status']} · try {tries(r) + 1}/{MAX_TRIES}")
            print(f"  asked: {asset['prompt']}")
            if asset["clips"] and r["status"] == "review":
                print("  clips: " + ", ".join(f"{n}{' (loop)' if c['loop'] else ''}" for n, c in asset["clips"].items()))
                if load_meta(aid).get("clips_by_order"):
                    names = ", ".join(f"{n}={c['anim']}" for n, c in load_meta(aid)["clips"].items())
                    print(f"  CHECK EACH ROW: clips were matched by order, not by name ({names}). "
                          f"Swapped? hfart.py remap {aid} CLIP=ANIMATION ... (free)")
            images = images_of(aid, r)
            print("  look at: " + " ".join(images) if images else f"  audio, cannot be seen: {r['files']}")


def cmd_approve(spec, rows, a):
    asset, r = spec["assets"][a.id], row(rows, a.id)
    nxt = {"concept-review": "concept-ok", "review": "approved"}.get(r["status"])
    if not nxt:
        raise SystemExit(f"{a.id} is '{r['status']}' — nothing under review")
    gone = [f for f in r["files"].split(";") if f and not (ROOT / f).exists()]
    if gone:
        raise SystemExit(f"{a.id}: missing {', '.join(gone)} — run hfart.py build, or reject it")
    touch(r, status=nxt, note="", tries="0" if nxt == "concept-ok" else r["tries"])
    save_status(rows)
    print(f"{a.id} ({asset['kind']}): {nxt}")


def cmd_reject(spec, rows, a):
    asset, r = spec["assets"][a.id], row(rows, a.id)
    if r["status"] in ("pending", "procedural"):
        raise SystemExit(f"{a.id} is '{r['status']}' — nothing to reject")
    back = "pending" if a.concept or asset["kind"] not in TWO_STAGE or r["status"] == "concept-review" else "concept-ok"
    meta = load_meta(a.id)
    meta.pop("redo", None)
    if a.clip:
        if back != "concept-ok" or not asset["clips"]:
            raise SystemExit(f"{a.id}: --clip is for animated characters whose clips are under review")
        for one in a.clip:
            name, _, source = one.partition("=")
            if name not in asset["clips"]:
                raise SystemExit(f"{a.id} has no clip '{name}' ({', '.join(asset['clips'])})")
            meta.setdefault("redo", []).append(name)
            if source:
                meta.setdefault("clip_source", {})[name] = source
    save_meta(a.id, meta)
    touch(r, status=back, note=a.note or "", tries=str(tries(r) + 1))
    save_status(rows)
    print(f"{a.id}: back to {back}, try {tries(r)}/{MAX_TRIES}" + (f" (note: {a.note})" if a.note else ""))
    if tries(r) >= MAX_TRIES:
        print(f"{a.id}: out of tries — hfart.py fallback {a.id} --note \"<how the game draws it>\"")


def cmd_remap(spec, rows, a):
    meta = load_meta(a.id)
    clips = meta.get("clips", {})
    known = {c["anim"]: c["file"] for c in clips.values() if "anim" in c}
    if not known:
        raise SystemExit(f"{a.id} has no 3D clips")
    for one in a.pairs:
        name, _, anim = one.partition("=")
        if name not in clips or anim not in known:
            raise SystemExit(f"'{one}': clips are {', '.join(clips)}; animations are {', '.join(known)}")
        clips[name].update(anim=anim, file=known[anim])
    meta["clips_by_order"] = False
    save_meta(a.id, meta)
    assemble(spec, [a.id])


def cmd_fallback(spec, rows, a):
    touch(row(rows, a.id), status="procedural", note=a.note)
    save_status(rows)
    print(f"{a.id}: procedural — {a.note}")


def cmd_settle(spec, rows, _a):
    for aid, asset in spec["assets"].items():
        r = row(rows, aid)
        if r["status"] not in ("approved", "procedural") and asset["milestone"] != "post-launch":
            touch(r, status="procedural", note=f"not produced ({r['status']}, {tries(r)} tries); draw it in code, from: {asset['placeholder']}")
            print(f"{aid}: procedural")
    save_status(rows)


def cmd_check(spec, rows, a):
    missing = []
    for aid in a.ids:
        r = row(rows, aid)
        if aid not in spec["assets"]:
            missing.append(f"{aid} (not declared in art-direction.md)")
        elif r["status"] != "approved":
            missing.append(f"{aid} ({r['status']}) — {spec['assets'][aid]['name']}" + (f": {r['note']}" if r["note"] else ""))
    for m in missing:
        print(m)
    sys.exit(1 if missing else 0)


def cmd_build(spec, rows, _a):
    assemble(spec, list(spec["assets"]))


def refund(aid: str, stage: str, credits: float | None) -> None:
    with _lock, open(LEDGER, "a", encoding="utf-8", newline="\n") as f:
        f.write(f"{_dt.datetime.now():%Y-%m-%d %H:%M}\t{aid}\t{stage} (not created)\t{-(credits or 0):g}\n")


def cmd_budget(_spec, _rows, _a):
    cap = budget_cap()
    print(f"cap: {'none (every spend is asked)' if cap is None else f'{cap:g}'} · spent: {spent():g}"
          + ("" if cap is None else f" · left: {cap - spent():g}"))


def cmd_catalog(_spec, _rows, a):
    p = subprocess.run([hf_bin(), "preset", "list", "animation-action", "--query", " ".join(a.words), "--no-color"],
                       capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=120)
    print(re.sub(r"\s*https://\S+", "", p.stdout).strip() or p.stderr.strip() or "nothing found")


def cmd_doctor(_spec, _rows, _a):
    ok = True

    def line(name, good, detail):
        nonlocal ok
        ok &= good
        print(f"{'OK ' if good else 'NO '} {name}: {detail}")
    b = os.environ.get("HIGGSFIELD_BIN") or shutil.which("higgsfield") or shutil.which("hf")
    line("higgsfield", bool(b), b or "npm install -g @higgsfield/cli@latest")
    if b:
        out = subprocess.run([b, "version"], capture_output=True, text=True).stdout
        m = re.search(r"(\d+)\.(\d+)\.(\d+)", out)
        v = tuple(int(x) for x in m.groups()) if m else (0, 0, 0)
        line("higgsfield version", v >= MIN_CLI, ".".join(map(str, v)) + ("" if v >= MIN_CLI else
             f" — rigged characters need {'.'.join(map(str, MIN_CLI))}+: npm install -g @higgsfield/cli@latest"))
        p = subprocess.run([b, "auth", "token"], capture_output=True, text=True)
        line("higgsfield auth", p.returncode == 0, "logged in" if p.returncode == 0 else "run: higgsfield auth login")
    try:
        import numpy  # noqa: F401
        import PIL  # noqa: F401
        line("numpy+pillow", True, sys.executable)
    except ImportError:
        line("numpy+pillow", False, "bash scripts/gd.sh setup --python")
    print(f"{'OK ' if SPEC.exists() else '-- '} spec: {SPEC.relative_to(ROOT)}")
    sys.exit(0 if ok else 1)


def use_venv() -> None:
    """numpy and pillow live in the harness venv (gd.sh setup --python): switch to it when it exists."""
    base = os.environ.get("BC_GAMES_HOME") or os.path.join(
        os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"), "bc-harness-games")
    py = os.path.join(base, "venv", "bin", "python")
    if os.path.exists(py) and not os.environ.get("HFART_VENV"):
        os.environ["HFART_VENV"] = "1"
        os.execv(py, [py, *sys.argv])


def main():
    use_venv()
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)
    for name in ("list", "doctor", "reviewing", "budget", "build", "settle"):
        sub.add_parser(name)
    for name in ("show", "approve"):
        sub.add_parser(name).add_argument("id")
    g = sub.add_parser("gen")
    g.add_argument("id")
    g.add_argument("--yes", action="store_true", help="spend the credits")
    b = sub.add_parser("batch")
    b.add_argument("--yes", action="store_true", help="spend the credits")
    b.add_argument("--limit", type=int, default=12)
    b.add_argument("--workers", type=int, default=4)
    rj = sub.add_parser("reject")
    rj.add_argument("id")
    rj.add_argument("--note", default="", help="what to change; added to the next prompt")
    rj.add_argument("--concept", action="store_true", help="redo the concept image too")
    rj.add_argument("--clip", action="append", default=[], help="NAME or NAME=SOURCE: redo only this clip (repeatable)")
    fb = sub.add_parser("fallback")
    fb.add_argument("id")
    fb.add_argument("--note", required=True)
    rm = sub.add_parser("remap")
    rm.add_argument("id")
    rm.add_argument("pairs", nargs="+", metavar="CLIP=ANIMATION")
    sub.add_parser("check").add_argument("ids", nargs="+")
    sub.add_parser("catalog").add_argument("words", nargs="+")
    a = p.parse_args()

    free = {"doctor": cmd_doctor, "budget": cmd_budget, "catalog": cmd_catalog}
    if a.cmd in free:
        return free[a.cmd](None, None, a)
    try:
        spec = load_spec()
    except SpecError as e:
        raise SystemExit(f"art-direction.md: {e}")
    if getattr(a, "id", None) and a.id not in spec["assets"]:
        raise SystemExit(f"{a.id} is not declared in {SPEC.relative_to(ROOT)}")
    {"list": cmd_list, "show": cmd_show, "gen": cmd_gen, "batch": cmd_batch, "reviewing": cmd_reviewing,
     "approve": cmd_approve, "reject": cmd_reject, "fallback": cmd_fallback, "settle": cmd_settle,
     "check": cmd_check, "build": cmd_build, "remap": cmd_remap}[a.cmd](spec, load_status(), a)


if __name__ == "__main__":
    main()
