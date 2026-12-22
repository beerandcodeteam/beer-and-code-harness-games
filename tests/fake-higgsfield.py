#!/usr/bin/env python3
"""Stand-in for the higgsfield CLI in tests: same commands, no network, no credits.
Env: FAKE_HF_DIR (state), FIXTURE_GLB / FIXTURE_CLIPS_GLB (files returned by 3D models),
FAKE_HF_PRICE (credits per job, default 5), FAKE_HF_FAIL (job type that fails)."""
import json
import os
import sys
import uuid
from pathlib import Path

D = Path(os.environ["FAKE_HF_DIR"])
D.mkdir(parents=True, exist_ok=True)
a = [x for x in sys.argv[1:] if x not in ("--json", "--no-color")]


def opt(name, default=""):
    return a[a.index(name) + 1] if name in a else default


def draw(path, model):
    from PIL import Image, ImageDraw
    if model == "autosprite":
        n, s = int(opt("--frame_count", "12")), int(opt("--frame_size", "256"))
        cols = 4
        img = Image.new("RGBA", (cols * s, -(-n // cols) * s), (0, 0, 0, 0))
        d = ImageDraw.Draw(img)
        for i in range(n):
            x, y = i % cols * s, i // cols * s
            d.rectangle([x + 80 + i * 4, y + 60, x + 160 + i * 4, y + 240], fill=(220, 90, 60, 255))
    else:
        img = Image.new("RGB", (512, 512), (255, 0, 255))
        ImageDraw.Draw(img).ellipse([120, 100, 400, 420], fill=(60, 160, 90))
    img.save(path)


if a[:1] == ["version"]:
    print("higgsfield 1.2.5 (fake) built now")
elif a[:2] == ["auth", "token"]:
    print("token")
elif a[:2] == ["preset", "list"]:
    names = {0: "Idle", 14: "Run_02", 30: "Casual_Walk", 86: "Regular_Jump"}
    hit = {i: n for i, n in names.items() if opt("--query").lower() in f"{i} {n}".lower()}
    if "--json" in sys.argv:
        print(json.dumps({"items": [{"id": i, "name": n} for i, n in hit.items()]}))
    else:
        print("\n".join(f"{i}   {n}   WalkAndRun   https://example.com/x.gif" for i, n in hit.items()))
elif a[:2] == ["generate", "cost"]:
    print(json.dumps({"credits": float(os.environ.get("FAKE_HF_PRICE", "5"))}))
elif a[:2] == ["generate", "create"]:
    if (D / "down").exists():  # out of service for the next N requests
        left = int((D / "down").read_text() or 0) - 1
        (D / "down").write_text(str(left)) if left > 0 else (D / "down").unlink()
        sys.exit("503 service unavailable")
    model, job = a[2], str(uuid.uuid4())
    with open(D / "created.log", "a") as f:
        f.write(" ".join(a[2:]) + "\n")
    status, url = "completed", ""
    if model == os.environ.get("FAKE_HF_FAIL"):
        status = "failed"
    elif model == "meshy_multi_animation":
        url = "file://" + os.environ["FIXTURE_CLIPS_GLB"]
    elif "to_3d" in model:
        url = "file://" + os.environ["FIXTURE_GLB"]
    elif model in ("seed_audio", "elevenlabs_music_v2_5"):
        import wave
        p = D / f"{job}.wav"
        with wave.open(str(p), "w") as w:
            w.setnchannels(1), w.setsampwidth(2), w.setframerate(8000), w.writeframes(b"\0\0" * 800)
        url = f"file://{p}"
    else:
        p = D / f"{job}.png"
        draw(p, model)
        url = f"file://{p}"
    (D / f"{job}.json").write_text(json.dumps({"id": job, "status": status, "result_url": url}))
    print(json.dumps([job]))
elif a[:2] == ["generate", "wait"]:
    pass
elif a[:2] == ["generate", "get"]:
    print((D / f"{a[2]}.json").read_text())
else:
    sys.exit(f"fake higgsfield: unknown command {a}")
