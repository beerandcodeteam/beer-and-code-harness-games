#!/usr/bin/env python3
"""spec_check — mechanical checks of the game spec. The skills run it before finishing and
autopilot.sh runs it after them: a document only counts as written when this passes.

  spec_check.py status              which documents exist, are absent, or are older than their inputs
  spec_check.py stamp DOC           writes the input stamp on line 3 of DOC
  spec_check.py check DOC           DOC: brief concept stories feel art tech phases
  spec_check.py check-phases FILE   format of a phase file outside the chain (polish rounds)
  spec_check.py shots FILE ...      every **Visual check:** of the files, as the list gd.sh shots reads

Exit 0 = ok; 1 = problems, one per line. Python 3.9+, standard library only. Run from the project root.
"""
import hashlib
import json
import re
import sys
from pathlib import Path

SPEC = Path(".spec/init")
DOCS = {
    "brief": ("game-brief.md", "Game Brief", []),
    "concept": ("game-concept.md", "Game Concept", ["brief"]),
    "stories": ("player-stories.md", "Player Stories", ["concept"]),
    "feel": ("game-feel.md", "Game Feel", ["concept", "stories"]),
    "art": ("art-direction.md", "Art Direction", ["concept", "stories", "feel"]),
    "tech": ("technical-design.md", "Technical Design", ["concept", "stories", "feel", "art"]),
    "phases": ("game-phases.md", "Game Phases", ["concept", "stories", "feel", "art", "tech"]),
}
SECTIONS = {
    "brief": ["## The Game", "## Must Have", "## Not Now"],
    "concept": ["## Overview", "### Design Pillars", "### Key Concepts", "## Scope", "## Tech Stack",
                "## Core Loops & Mechanics", "## Risks"],
    "stories": ["## Overview", "## Appendix: Player Story Status"],
    "feel": ["## Overview", "## Input Actions", "## Movement & Actions", "## Camera", "## Animation Table", "## Juice",
             "## Probes"],
    "art": ["## Overview", "## Visual Pillars", "## Style Formula", "## Style Token", "## Palette by Role",
            "## Composition & Layout", "## Lighting & Post-processing", "## Audio Direction", "## Visual Risks", "## Asset List"],
    "tech": ["## Overview", "## Project Layout", "## Systems", "## Data", "## Scenes", "## Input Map",
             "## Collision Layers", "## Character, Camera & Animation", "## Test Strategy"],
    "phases": ["## Overview"],
}
METRICS = {
    "max_speed", "mean_speed", "distance", "move_x", "move_y", "move_z", "response_ms", "time_to_speed", "stop_time",
    "jump_height", "air_time", "anim_share", "anim_response_ms", "anim_changes", "pose_frozen", "pose_frozen_moving",
    "anim_pop_deg", "foot_slide", "subject_visible", "screen_x", "screen_y", "camera_jitter", "camera_max_step",
    "camera_occluded", "camera_settle", "property",
}
PROBE_KEYS = {"scene", "subject", "visual", "plane", "warmup", "seconds", "input", "driver", "checks", "floors", "shots", "zoom",
              "seed", "center_height"}
INPUT_KEYS = {"t", "tap", "hold", "press", "release", "mouse", "for", "strength"}
CHECK_KEYS = {"metric", "name", "from", "to", "min", "max", "eq", "any", "target", "property", "node", "when"}
MILESTONES = ("prototype", "vertical slice", "mvp", "post-launch")
VISUAL = re.compile(r"\*\*Visual check:\*\* shot=[A-Za-z0-9_-]+ scene=res://\S+\.tscn( camera=[^\s·]+)?( t=[0-9.]+)? · expect: .+")

problems = []


def bad(text):
    problems.append(text)


def path_of(doc):
    return SPEC / DOCS[doc][0]


def read(path):
    return Path(path).read_text(encoding="utf-8") if Path(path).exists() else ""


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()[:12]


def stamp_of(doc):
    return "<!-- inputs: " + " ".join(f"{path_of(i).name}@sha256:{sha(path_of(i))}" for i in DOCS[doc][2]) + " -->"


def section(text, heading):
    """Body of a heading. A '# comment' inside a code block is not a heading."""
    level, out, inside, fenced = heading.count("#", 0, 4), [], False, False
    for l in text.splitlines(keepends=True):
        if l.lstrip().startswith("```"):
            fenced = not fenced
        elif not fenced and re.match(rf"#{{1,{level}}} ", l):
            if inside:
                break
            inside = l.rstrip() == heading
            continue
        if inside:
            out.append(l)
    return "".join(out)


def table(text):
    """Rows of the first table of the text, as dicts by lower-case header."""
    lines = [l.strip() for l in text.splitlines()]
    start = next((i for i, l in enumerate(lines) if l.startswith("|")), len(lines))
    end = next((i for i in range(start, len(lines)) if not lines[i].startswith("|")), len(lines))
    rows = [[c.strip().strip("`") for c in l.strip("|").split("|")] for l in lines[start:end]]
    if len(rows) < 3:
        return []
    head = [h.lower() for h in rows[0]]
    return [dict(zip(head, r)) for r in rows[2:]]


def source_of(row):
    """'clip' or 'code'; a note after it, as in 'clip (ART-2)', is fine."""
    return (row.get("source", "").split() or [""])[0].strip("`")


def ids(pattern, text):
    return sorted(set(re.findall(pattern, text)), key=lambda s: [int(n) for n in re.findall(r"\d+", s)])


# ---------------------------------------------------------------- documents

def check_brief(t):
    if not re.search(r"^\*\*Dimension:\*\* (2D|3D)\b", t, re.M):
        bad("brief: missing '**Dimension:** 2D' or '**Dimension:** 3D'")
    if not re.search(r"^\*\*Camera:\*\* \S", t, re.M):
        bad("brief: missing '**Camera:** ...'")
    if not re.search(r"^\*\*Art budget:\*\* \d+ credits", t, re.M):
        bad("brief: missing '**Art budget:** <number> credits' (0 = no AI art, everything drawn in code)")
    if not re.search(r"^\*\*Polish rounds:\*\* \d+", t, re.M):
        bad("brief: missing '**Polish rounds:** <number>'")


def check_concept(t):
    if not re.search(r"^### \d+\. ", section(t, "## Core Loops & Mechanics"), re.M):
        bad("concept: no numbered '### 1. <mechanic>' under Core Loops & Mechanics")
    for l in re.findall(r"^- \*\*R\d+ — .*$", t, re.M):
        if "**Retire by:**" not in l:
            bad(f"concept: risk without '**Retire by:**': {l[:70]}")


def check_stories(t):
    stories = re.findall(r"^### (PS-\d+\.\d+): (.*?)$(.*?)(?=^#{2,3} |\Z)", t, re.M | re.S)
    if not stories:
        bad("stories: no '### PS-x.y: <title>'")
    seen = set()
    appendix = section(t, "## Appendix: Player Story Status")
    for pid, _title, body in stories:
        if pid in seen:
            bad(f"stories: {pid} appears twice")
        seen.add(pid)
        if "**Acceptance Criteria:**" not in body or "- [ ]" not in body:
            bad(f"stories: {pid} has no acceptance criteria")
        row = re.search(rf"^\| {re.escape(pid)} \|.*$", appendix, re.M)
        if not row:
            bad(f"stories: {pid} is not in the appendix table")
        elif not any(f"| {m} |" in row.group(0).lower() for m in MILESTONES):
            bad(f"stories: {pid}: Milestone must be Prototype, Vertical Slice, MVP or Post-launch")
    covered = set()
    for l in re.findall(r"^\*\*Covers:\*\*(.*)$", t, re.M):
        for group in re.findall(r"(?:mechanics?|mec[âa]nicas?)\s+(\d+(?:\s*(?:,|and|e|&)\s*\d+)*)", l, re.I):
            covered |= set(re.findall(r"\d+", group))
    for n in re.findall(r"^### (\d+)\. ", section(read(path_of("concept")), "## Core Loops & Mechanics"), re.M):
        if n not in covered:
            bad(f"stories: mechanic {n} of the concept is not named by any story ('Covers: mechanic {n}')")


def probes_of(t):
    out = {}
    for pid, title, body in re.findall(r"^### (FP-\d+): (.*?)$(.*?)(?=^#{2,3} |\Z)", t, re.M | re.S):
        if pid in out:
            bad(f"feel: {pid} appears twice")
        m = re.search(r"```json\s*(.*?)```", body, re.S)
        try:
            out[pid] = (title, json.loads(m.group(1)) if m else None)
        except json.JSONDecodeError as e:
            bad(f"feel: {pid}: invalid JSON, line {e.lineno}: {e.msg}")
            out[pid] = (title, {})
    return out


def check_feel(t):
    actions = {r.get("action", "") for r in table(section(t, "## Input Actions"))}
    if not actions:
        bad("feel: '## Input Actions' needs a table with an 'Action' column")
    rows = table(section(t, "## Animation Table"))
    if not rows or not {"subject", "state", "clip", "source"} <= set(rows[0]):
        bad("feel: '## Animation Table' needs a table with columns Subject, State, Clip, Source, ...")
    for r in rows:
        if source_of(r) not in ("clip", "code"):
            bad(f"feel: animation '{r.get('state')}': Source must be 'clip' (ART asset) or 'code' (animated by script)")
    states = " ".join(r.get("state", "") for r in rows)
    probes = probes_of(t)
    if len(probes) < 4:
        bad(f"feel: {len(probes)} probes; at least 4 (response, main action, animation, camera)")
    used = set()
    for pid, (_title, p) in probes.items():
        if p is None:
            bad(f"feel: {pid} has no ```json block")
            continue
        if not p:
            continue
        if not str(p.get("scene", "")).startswith("res://"):
            bad(f"feel: {pid} needs \"scene\": \"res://...tscn\"")
        if not p.get("checks"):
            bad(f"feel: {pid} has no checks")
        end = float(p.get("seconds", 3))
        for part, known, at in [(p, PROBE_KEYS, "probe")] + [(e, INPUT_KEYS, "input") for e in p.get("input", [])] \
                + [(c, CHECK_KEYS, "check") for c in p.get("checks", [])]:
            for k in sorted(set(part) - known):
                bad(f"feel: {pid}: unknown {at} key '{k}' (known: {', '.join(sorted(known))})")
            for k in ("t", "from", "to"):
                if isinstance(part.get(k), (int, float)) and part[k] > end:
                    bad(f"feel: {pid}: {at} {k}={part[k]} is after the end of the probe ({end:g} s)")
        for c in p.get("checks", []):
            m = c.get("metric")
            used.add(m)
            for s in c.get("any") or []:
                if m == "anim_share" and str(s).lower() not in states.lower():
                    bad(f"feel: {pid}: state '{s}' is not in the Animation Table")
            if c.get("when", "end") not in ("end", "any", "all", "never"):
                bad(f"feel: {pid}: when must be end, any, all or never")
            if isinstance(c.get("min"), (int, float)) and isinstance(c.get("max"), (int, float)) and c["min"] > c["max"]:
                bad(f"feel: {pid}: {m} has min above max")
            if m in ("response_ms", "anim_response_ms") and isinstance(c.get("max"), (int, float)) and c["max"] < 34:
                bad(f"feel: {pid}: {m} max {c['max']} is under two frames; 34 is the tightest a probe can demand")
            if m not in METRICS:
                bad(f"feel: {pid}: unknown metric '{m}'")
            elif m == "anim_share" and not c.get("any"):
                bad(f"feel: {pid}: anim_share needs \"any\": [state names]")
            elif m == "time_to_speed" and "target" not in c:
                bad(f"feel: {pid}: time_to_speed needs \"target\"")
            elif m == "property" and not c.get("property"):
                bad(f"feel: {pid}: property needs \"property\"")
            elif not {"min", "max", "eq"} & set(c):
                bad(f"feel: {pid}: {m} has no limit (min, max or eq)")
        for e in p.get("input", []):
            a = next((e[k] for k in ("tap", "hold", "press", "release") if k in e), None)
            if a and actions and a not in actions:
                bad(f"feel: {pid}: action '{a}' is not in ## Input Actions")
        if any(isinstance(v, bool) and not v for v in (p.get("floors") or {}).values()) and "Floor off:" not in t:
            bad(f"feel: {pid} turns a floor off without a 'Floor off:' line saying why")
    if probes and not used & {"response_ms", "anim_response_ms"}:
        bad("feel: no probe measures how fast the game answers the input (response_ms or anim_response_ms)")
    if probes and not used & {"anim_share", "anim_changes"}:
        bad("feel: no probe measures animation (anim_share, anim_changes)")
    if probes and not used & {m for m in METRICS if m.startswith(("camera_", "screen_"))}:
        bad("feel: no probe measures the camera (camera_*, screen_*)")


def load_art():
    sys.path.insert(0, str(Path(__file__).resolve().parent / "art"))
    import hfart
    return hfart.load_spec()


def check_art(t):
    try:
        spec = load_art()
    except Exception as e:  # SpecError and friends: the message is the point
        bad(f"art: {e}")
        return
    words = len(spec["formula"].split())
    if not 40 <= words <= 110:
        bad(f"art: the Style Formula has {words} words (60-90)")
    if len(spec["token"]) > 120:
        bad(f"art: the Style Token has {len(spec['token'])} characters (max. 120)")
    for l in re.findall(r"^- \*\*VR\d+ — .*$", t, re.M):
        if "**Retire by:**" not in l:
            bad(f"art: visual risk without '**Retire by:**': {l[:70]}")
    wanted = {r.get("clip") for r in table(section(read(path_of("feel")), "## Animation Table")) if source_of(r) == "clip"}
    clips, targets = set(), {}
    for a in spec["assets"].values():
        clips |= set(a["clips"])
        for c in a["clips"]:
            if c not in wanted:
                bad(f"art: {a['id']}: clip '{c}' is in no row of the Animation Table with Source clip: it would be paid for and never play")
        if targets.setdefault(a["target"], a["id"]) != a["id"]:
            bad(f"art: {a['id']} and {targets[a['target']]} have the same Target")
        if a["milestone"] not in MILESTONES:
            bad(f"art: {a['id']}: Milestone must be Prototype, Vertical Slice, MVP or Post-launch")
        if not a["placeholder"]:
            bad(f"art: {a['id']}: missing **Placeholder:** (how code draws it when there is no image)")
    for r in table(section(read(path_of("feel")), "## Animation Table")):
        if source_of(r) == "clip" and r.get("clip") not in clips:
            bad(f"art: clip '{r.get('clip')}' ({r.get('subject')}, {r.get('state')}) of the Animation Table is in no **Clips:** line")


def check_tech(t):
    for p in ("SYS", "DATA"):
        if not re.search(rf"^### {p}-\d+: ", t, re.M):
            bad(f"tech: no '### {p}-1: <name>'")
    for r in table(section(read(path_of("feel")), "## Input Actions")):
        if r.get("action") and not re.search(rf"\b{re.escape(r['action'])}\b", section(t, "## Input Map")):
            bad(f"tech: action '{r['action']}' of the feel spec is not in ## Input Map")
    for pid, (_title, p) in probes_of(read(path_of("feel"))).items():
        scene = Path(str((p or {}).get("scene", ""))).name
        if scene and scene not in t:
            bad(f"tech: scene {scene} of {pid} is not described")


def phase_blocks(t, where):
    for l in re.findall(r"^#{2,3} (?:Phase|Fase)\b.*$", t, re.M):
        if not re.match(r"^(## Phase \d+: \S|### Phase \d+\.\d+: \S)", l):
            bad(f"{where}: malformed heading: {l}")
    blocks = re.findall(r"^## Phase (\d+): (.*?)$(.*?)(?=^## |\Z)", t, re.M | re.S)
    if not blocks:
        bad(f"{where}: no '## Phase 1: <title>'")
    for i, (n, _title, _b) in enumerate(blocks, 1):
        if int(n) != i:
            bad(f"{where}: Phase {n} should be Phase {i} (sequential numbers)")
            break
    return [(int(n), title, body) for n, title, body in blocks]


def check_phase_lines(blocks, where):
    probes = probes_of(read(path_of("feel")))
    art = read(path_of("art"))
    declared = set(re.findall(r"^### (ART-\d+): ", art, re.M))
    slugs, so_far = {}, ""
    for n, _title, body in blocks:
        at = f"{where}: Phase {n}"
        so_far += body
        tasks = re.findall(r"^[ \t]*- \[[ x]\] .*$", body, re.M)
        if not tasks:
            bad(f"{at} has no task")
        if len(tasks) > 14:
            bad(f"{at} has {len(tasks)} tasks (max. 14: one session must hold it)")
        for l in tasks:
            if "**Task:**" not in l:
                bad(f"{at}: checkbox that is not a **Task:**: {l.strip()[:60]}")
        if body.count("**Acceptance criteria:**") < len(tasks):
            bad(f"{at}: task without **Acceptance criteria:**")
        for l in re.findall(r"^.*\*\*Visual check:\*\*.*$", body, re.M):
            if not VISUAL.search(l):
                bad(f"{at}: malformed Visual check: {l.strip()[:90]}")
            shot = re.search(r"shot=(\S+) ([^·]*)", l)
            if shot and slugs.setdefault(shot.group(1), shot.group(2).strip()) != shot.group(2).strip():
                bad(f"{at}: shot={shot.group(1)} is already the name of another picture")
            ref = re.search(r"· ref: `?([^\s`]+)", l)
            if ref and not Path(ref.group(1)).exists() and ref.group(1) not in art:
                made = re.match(r"ArtSource/(ART-\d+)/", ref.group(1))
                if not made or made.group(1) not in declared:
                    bad(f"{at}: ref {ref.group(1)} does not exist and no asset produces it")
        for f in ids(r"FP-\d+", " ".join(re.findall(r"^.*\*\*Feel check:\*\*.*$", body, re.M))):
            if f not in probes:
                bad(f"{at}: {f} is not in game-feel.md")
                continue
            scene = str((probes[f][1] or {}).get("scene", ""))
            if scene and not Path(scene.replace("res://", "")).exists() and Path(scene).name not in so_far:
                bad(f"{at}: {f} plays {scene}, which no task up to here builds (name the file in the task that does)")
        need = ids(r"ART-\d+", " ".join(re.findall(r"^\*\*Requires art:\*\*.*$", body, re.M)))
        for a in need:
            if a not in declared:
                bad(f"{at}: {a} is not in art-direction.md")
        if need and "**Visual check:**" not in body and "**Feel check:**" not in body:
            bad(f"{at} uses art and has no Visual check or Feel check: nobody would look at it")
        if re.search(r"playtest checkpoint|(?<!never )(?<!not )(?<!n't )ask the developer|\*\*Manual:\*\*", body, re.I):
            bad(f"{at} waits for a human: the run is autonomous")


def check_phases(t):
    blocks = phase_blocks(t, "phases")
    check_phase_lines(blocks, "phases")
    if not blocks:
        return
    plan = "\n".join(b for _n, _t, b in blocks)  # naming something only in the Overview builds nothing
    feel = {n: ids(r"FP-\d+", " ".join(re.findall(r"^.*\*\*Feel check:\*\*.*$", b, re.M))) for n, _t, b in blocks}
    for f in probes_of(read(path_of("feel"))):
        if not any(f in v for v in feel.values()):
            bad(f"phases: {f} is checked by no phase")
    if not any(feel[n] for n in feel if n <= 3):
        bad("phases: no Feel check in the first 3 phases; control, camera and animation come before content")
    gates = [n for n, _t, b in blocks if re.search(r"^\*\*Milestone gate:\*\* yes", b, re.M)]
    if not gates or gates[-1] != blocks[-1][0]:
        bad("phases: the last phase needs '**Milestone gate:** yes'")
    if len(gates) > max(4, len(blocks) // 4):
        bad(f"phases: {len(gates)} milestone gates; two to four are enough, each one runs everything")
    if not any(n <= 3 and re.search(r"^\*\*Critical:\*\* yes", b, re.M) for n, _t, b in blocks):
        bad("phases: none of the first 3 phases is '**Critical:** yes' (the one that builds control, camera and animation)")
    for pid in ids(r"PS-\d+\.\d+", section(read(path_of("stories")), "## Appendix: Player Story Status")):
        row = re.search(rf"^\| {re.escape(pid)} \|.*$", read(path_of("stories")), re.M)
        if row and "post-launch" not in row.group(0).lower() and not re.search(rf"{re.escape(pid)}(?!\d)", plan):
            bad(f"phases: story {pid} is in no phase")
    tech = read(path_of("tech"))
    for i in ids(r"(?m)^### ((?:SYS|DATA)-\d+): ", tech):
        if not re.search(rf"{i}(?!\d)", plan):
            bad(f"phases: {i} is in no phase")
    try:
        for a in load_art()["assets"].values():
            if a["milestone"] != "post-launch" and not re.search(rf"{a['id']}(?!\d)", plan):
                bad(f"phases: {a['id']} is used by no phase")
    except Exception as e:
        bad(f"art: {e}")


# ---------------------------------------------------------------- commands

def check(doc):
    path = path_of(doc)
    if not path.exists():
        bad(f"{path} does not exist")
        return
    t = read(path)
    if not re.match(rf"# .+ — {DOCS[doc][1]}\n", t):
        bad(f"{doc}: the first line must be '# <Game> — {DOCS[doc][1]}'")
    for s in SECTIONS[doc]:
        if not re.search(rf"^{re.escape(s)}[ \t]*$", t, re.M):
            bad(f"{doc}: missing section '{s}'")
    for l in re.findall(r"^.*<[a-z][a-z ,/–-]{6,}>.*$", re.sub(r"```.*?```|`[^`\n]*`", "", t, flags=re.S), re.M):
        bad(f"{doc}: template text left in: {l.strip()[:80]}")
    if DOCS[doc][2]:
        missing = [i for i in DOCS[doc][2] if not path_of(i).exists()]
        if missing:
            bad(f"{doc}: missing inputs: {', '.join(missing)}")
        elif (t.splitlines() + [""] * 3)[2] != stamp_of(doc):
            bad(f"{doc}: input stamp absent or old: python3 scripts/spec_check.py stamp {doc}")
    globals()[f"check_{doc}"](t)


def stamp(doc):
    lines = read(path_of(doc)).split("\n")
    if len(lines) > 2 and lines[2].startswith("<!-- inputs:"):
        lines[2] = stamp_of(doc)
    else:
        lines[1:1] = ["", stamp_of(doc)]
    path_of(doc).write_text("\n".join(lines), encoding="utf-8")


def status():
    for doc, (name, _t, inputs) in DOCS.items():
        if not path_of(doc).exists():
            state = "absent"
        elif not inputs:
            state = "present"
        else:
            now = dict(re.findall(r"(\S+)@sha256:([0-9a-f]{12})", (read(path_of(doc)).splitlines() + [""] * 3)[2]))
            old = [path_of(i).name for i in inputs if path_of(i).exists() and now.get(path_of(i).name) != sha(path_of(i))]
            state = "stale: " + ", ".join(old) + " changed" if old else "present"
        print(f"{doc:<8} {name:<22} {state}")


def shots(files):
    seen = set()
    for f in files:
        for l in re.findall(r"^.*\*\*Visual check:\*\*.*$", read(f), re.M):
            kv = dict(re.findall(r"(shot|scene|camera|t)=(\S+)", l.split(" · ")[0]))
            if "scene" in kv and kv.get("shot") not in seen:
                seen.add(kv.get("shot"))
                print("\t".join([kv.get("shot", f"s{len(seen)}"), kv["scene"], kv.get("camera", "main"), kv.get("t", "0.5")]))


def main():
    a = sys.argv[1:]
    if a[:1] == ["status"]:
        return status()
    if a[:1] == ["shots"]:
        return shots(a[1:])
    if len(a) == 2 and a[0] == "stamp" and a[1] in DOCS:
        return stamp(a[1])
    if len(a) == 2 and a[0] == "check" and a[1] in DOCS:
        check(a[1])
    elif len(a) == 2 and a[0] == "check-phases":
        if not Path(a[1]).exists():
            bad(f"{a[1]} does not exist")
        check_phase_lines(phase_blocks(read(a[1]), a[1]), a[1])
    else:
        sys.exit(__doc__)
    for p in problems:
        print(p)
    sys.exit(1 if problems else 0)


if __name__ == "__main__":
    main()
