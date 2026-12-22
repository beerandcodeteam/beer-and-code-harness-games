#!/usr/bin/env python3
"""Turns one picture into a tileable texture with PBR maps.

  texture.py picture.png -o assets/textures/wall

Writes <prefix>_seamless.png and <prefix>_basecolor, _normal (OpenGL, Y up, as Godot expects),
_roughness, _height. Needs numpy and pillow.

Seam: on each axis the end of the picture is laid over its beginning, and the two are joined along the
path where they differ least (Efros & Freeman, "Image Quilting", 2001), so details are not blurred.
"""
import argparse
from pathlib import Path

import numpy as np
from PIL import Image

LUMA = np.array([0.2126, 0.7152, 0.0722])


def blur(channel, sigma):
    """Gaussian blur that wraps around the edges."""
    fy = np.fft.fftfreq(channel.shape[0])[:, None]
    fx = np.fft.rfftfreq(channel.shape[1])[None, :]
    kernel = np.exp(-2 * (np.pi * sigma) ** 2 * (fx ** 2 + fy ** 2))
    return np.fft.irfft2(np.fft.rfft2(channel) * kernel, s=channel.shape)


def flatten_light(img, strength=0.9):
    """Evens out slow changes of light and tint: they are what gives a repeated tile away."""
    h, w = img.shape[:2]
    out = np.empty_like(img)
    for c in range(3):
        one = img[..., c] + 1e-3
        # mirrored, so opposite borders of the picture do not bleed into each other
        slow = blur(np.block([[one, one[:, ::-1]], [one[::-1], one[::-1, ::-1]]]), min(h, w) / 9)[:h, :w]
        out[..., c] = one * (one.mean() / np.maximum(slow, 1e-3)) ** strength
    return np.clip(out, 0, 1)


def best_overlap(img, share):
    """Bricks and planks repeat: overlap by the width at which both sides show the same thing."""
    width = img.shape[1]
    tries = range(max(8, int(width * share * 0.5)), max(9, int(width * share * 1.8)))
    return min(tries, key=lambda o: ((img[:, width - o:] - img[:, :o]) ** 2).mean())


def cheapest_path(cost, start=None):
    """One column per row, moving at most one column a row; with `start`, it begins and ends there."""
    rows, cols = cost.shape
    total = cost.copy()
    if start is not None:
        total[0] = np.inf
        total[0, start] = cost[0, start]
    for y in range(1, rows):
        up = np.pad(total[y - 1], 1, constant_values=np.inf)
        total[y] += np.minimum(np.minimum(up[:-2], up[1:-1]), up[2:])
    path = np.empty(rows, dtype=int)
    path[-1] = int(np.argmin(total[-1])) if start is None else start
    for y in range(rows - 2, -1, -1):
        low = max(0, path[y + 1] - 1)
        path[y] = low + int(np.argmin(total[y, low:min(cols, path[y + 1] + 2)]))
    return path


def join_sides(img, overlap):
    """Makes the right edge continue into the left one. The result is `overlap` pixels narrower."""
    width = img.shape[1] - overlap
    tail, head = img[:, width:], img[:, :overlap]
    cost = ((tail - head) ** 2).sum(axis=2) + 1e-6
    cost[:, [0, -1]] += 1e3  # the cut stays inside the overlap
    # same column at the top and at the bottom, so the cut itself also tiles
    path = cheapest_path(cost, start=int(cheapest_path(cost)[img.shape[0] // 2]))
    mask = np.clip((np.arange(overlap)[None, :] - path[:, None]) / 3 + 0.5, 0, 1)[..., None]
    out = img[:, :width].copy()
    out[:, :overlap] = tail * (1 - mask) + head * mask
    return out


def resize_wrapped(img, width, height):
    pad = 16
    big = np.pad(img, ((pad, pad), (pad, pad), (0, 0)), mode="wrap")
    pic = Image.fromarray((np.clip(big, 0, 1) * 255 + 0.5).astype(np.uint8))
    box = (pad, pad, pad + img.shape[1], pad + img.shape[0])
    return np.asarray(pic.resize((width, height), Image.LANCZOS, box=box)).astype(np.float64) / 255


def seamless(img, overlap):
    height, width = img.shape[:2]
    out = join_sides(img, best_overlap(img, overlap))
    turned = out.transpose(1, 0, 2)
    out = join_sides(turned, best_overlap(turned, overlap)).transpose(1, 0, 2)
    return resize_wrapped(out, width, height)


def maps(color, bump):
    luma = color @ LUMA
    height = 0.6 * blur(luma, 1.0) + 0.4 * blur(luma, 4.0)
    low, high = np.percentile(height, [1, 99])
    height = np.clip((height - low) / max(high - low, 1e-6), 0, 1)
    dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * bump
    dy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * bump
    normal = np.dstack([-dx, dy, np.ones_like(height)])
    normal /= np.linalg.norm(normal, axis=2, keepdims=True)
    # crevices are rougher than what sticks out, and nothing is a mirror
    return {"basecolor": color, "normal": normal * 0.5 + 0.5, "roughness": np.clip(0.9 - 0.3 * height, 0, 1), "height": height}


def save(array, path):
    Image.fromarray((np.clip(array, 0, 1) * 255 + 0.5).astype(np.uint8)).save(path)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("picture")
    p.add_argument("-o", "--out", required=True, help="prefix of the files written")
    p.add_argument("--trim", type=float, default=0.01, help="share of each border thrown away (default 0.01)")
    p.add_argument("--overlap", type=float, default=0.15, help="share of each side used to hide the seam, about (default 0.15)")
    p.add_argument("--bump", type=float, default=4.0, help="strength of the normal map (default 4)")
    a = p.parse_args()
    img = np.asarray(Image.open(a.picture).convert("RGB")).astype(np.float64) / 255
    size = img.shape[1], img.shape[0]
    cut = [int(s * a.trim) for s in img.shape[:2]]
    img = img[cut[0]:img.shape[0] - cut[0], cut[1]:img.shape[1] - cut[1]]
    color = resize_wrapped(seamless(flatten_light(img), a.overlap), *size)
    Path(a.out).parent.mkdir(parents=True, exist_ok=True)
    save(color, f"{a.out}_seamless.png")
    for name, array in maps(color, a.bump).items():
        save(array, f"{a.out}_{name}.png")


if __name__ == "__main__":
    main()
