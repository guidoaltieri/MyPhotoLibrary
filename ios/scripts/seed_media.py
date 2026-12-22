#!/usr/bin/env python3
"""Foto e video di prova per i test nel simulatore: paesaggi disegnati, con data, luogo e fotocamera nell'EXIF.

Uso: seed_media.py CARTELLA   (servono Pillow, numpy e, per i video, imageio-ffmpeg)
"""
import datetime as dt
import math
import os
import subprocess
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

out = sys.argv[1]
os.makedirs(out, exist_ok=True)
W, H = 1440, 1080
SKIES = {"alba": ((255, 190, 140), (120, 120, 190)), "giorno": ((200, 228, 250), (60, 130, 215)), "tramonto": ((255, 150, 80), (90, 50, 120)),
         "sera": ((90, 90, 150), (18, 22, 60)), "nuvole": ((225, 230, 236), (150, 165, 185))}


def sky(kind, w, h):
    lo, hi = (np.array(c, float) for c in SKIES[kind])
    t = np.linspace(1, 0, h)[:, None, None]
    return Image.fromarray(np.broadcast_to(lo + (hi - lo) * t ** 1.2, (h, w, 3)).astype("uint8").copy())


def ridge(rng, w, base, amp, rough):
    x, y = np.arange(w), np.zeros(w)
    for o in range(1, 7):
        y += np.sin(x / w * math.pi * 2 * o * rough + rng.uniform(0, 7)) * rng.uniform(0.4, 1) / o ** 1.1
    return base - amp * (y - y.min()) / (np.ptp(y) + 1e-6)


def mix(a, b, t):
    return tuple(int(x + (y - x) * t) for x, y in zip(a, b))


def scene(kind, light, seed, w=W, h=H):
    rng = np.random.default_rng(seed)
    im = sky(light, w, h)
    lo, hi = SKIES[light]
    glow = Image.new("L", (w, h))
    sx, sy, r = rng.uniform(0.2, 0.8) * w, h * rng.uniform(0.18, 0.45), h * 0.05
    ImageDraw.Draw(glow).ellipse([sx - r * 5, sy - r * 5, sx + r * 5, sy + r * 5], fill=110)
    im.paste(Image.new("RGB", (w, h), (255, 240, 205)), mask=glow.filter(ImageFilter.GaussianBlur(h * 0.09)))
    d = ImageDraw.Draw(im)
    if light != "nuvole":
        d.ellipse([sx - r, sy - r, sx + r, sy + r], fill=(255, 247, 220))
    if kind == "monti":
        for k in range(4):
            t, y = k / 3, ridge(rng, w, h * (0.62 + 0.11 * k), h * (0.34 - 0.06 * k), 1.2 + k * 0.6)
            d.polygon([(0, h), *zip(range(0, w, 3), y[::3]), (w, h)], fill=mix(mix(lo, (110, 130, 160), 0.6), (28, 52, 44), t))
            if k == 0:
                snow = [(x, y[x]) for x in range(0, w, 3) if y[x] < h * 0.42]
                for x, v in snow:
                    d.line([(x, v), (x, v + 10 + 22 * abs(math.sin(x / 17)))], fill=(245, 248, 252), width=3)
    elif kind == "mare":
        y0 = int(h * 0.56)
        sea = np.array(im.crop((0, y0 - (h - y0) if y0 >= h - y0 else 0, w, y0)).resize((w, h - y0)))[::-1] * 0.55 + np.array([10, 60, 85]) * 0.6
        im.paste(Image.fromarray(sea.clip(0, 255).astype("uint8")), (0, y0))
        d = ImageDraw.Draw(im)
        for _ in range(420):
            y = y0 + (h - y0) * rng.random() ** 1.6
            l = 8 + 90 * (y - y0) / (h - y0)
            x = rng.normal(sx, w * 0.16) if rng.random() < 0.55 else rng.uniform(0, w)
            d.line([(x, y), (x + l, y)], fill=mix(lo, (255, 255, 255), 0.5), width=1 + int(l / 34))
        if rng.random() < 0.6:
            y = ridge(rng, w, y0 + 2, h * 0.13, 0.8)
            a = int(w * rng.uniform(0, 0.5))
            d.polygon([(a, y0 + 2), *[(x, y[x]) for x in range(a, min(w, a + w // 2), 3)], (min(w, a + w // 2), y0 + 2)], fill=mix(hi, (40, 50, 70), 0.55))
        if rng.random() < 0.7:
            bx, by, s = rng.uniform(0.2, 0.8) * w, h * rng.uniform(0.6, 0.72), h * 0.09
            d.polygon([(bx, by), (bx, by - s * 1.7), (bx + s, by - s * 0.15)], fill=(250, 250, 245))
            d.polygon([(bx - s * 0.8, by), (bx + s * 1.1, by), (bx + s * 0.7, by + s * 0.3), (bx - s * 0.5, by + s * 0.3)], fill=(140, 50, 45))
        else:
            d.polygon([(0, h), (0, h * 0.93), (w * 0.5, h * 0.88), (w, h * 0.95), (w, h)], fill=(226, 200, 158))
    elif kind == "citta":
        for k in range(3):
            x = -20
            while x < w:
                bw, bh = rng.uniform(0.05, 0.11) * w, rng.uniform(0.14, 0.42) * h * (1 - k * 0.22)
                c, top = mix(mix(lo, hi, 0.5), (40, 38, 58), 0.35 + 0.3 * k), h * (0.82 + 0.09 * k) - bh
                d.rectangle([x, top, x + bw, h], fill=c)
                for wy in np.arange(top + 14, h, 26):
                    for wx in np.arange(x + 9, x + bw - 10, 20):
                        if rng.random() < (0.55 if light in ("sera", "tramonto") else 0.25):
                            d.rectangle([wx, wy, wx + 8, wy + 12], fill=(255, 220, 140) if light in ("sera", "tramonto") else mix(c, (255, 255, 255), 0.35))
                x += bw + rng.uniform(0, 14)
    elif kind == "prato":
        for k in range(3):
            y = ridge(rng, w, h * (0.6 + 0.12 * k), h * 0.1, 0.7)
            d.polygon([(0, h), *zip(range(0, w, 3), y[::3]), (w, h)], fill=mix((140, 180, 110), (52, 105, 52), k / 2))
        cols = [(238, 80, 80), (250, 205, 60), (245, 245, 240), (170, 100, 210)]
        for _ in range(420):
            y = h * (0.75 + 0.25 * rng.random())
            s, x, c = 2 + 11 * (y / h - 0.74) * 4, rng.uniform(0, w), cols[rng.integers(4)]
            d.ellipse([x - s, y - s * 0.8, x + s, y + s * 0.8], fill=c)
    elif kind == "piatto":
        im = Image.new("RGB", (w, h), tuple(int(v) for v in rng.integers(90, 170, 3)))
        d = ImageDraw.Draw(im)
        for y in range(0, h, 90):
            d.rectangle([0, y, w, y + 86], fill=mix((128, 88, 58), (165, 118, 80), rng.random()))
        cx, cy, R = w / 2, h / 2, h * 0.38
        d.ellipse([cx - R, cy - R + 14, cx + R, cy + R + 14], fill=(70, 48, 34))
        d.ellipse([cx - R, cy - R, cx + R, cy + R], fill=(246, 244, 238))
        d.ellipse([cx - R * .78, cy - R * .78, cx + R * .78, cy + R * .78], fill=(214, 75, 50))
        for _ in range(60):
            a, q, s = rng.uniform(0, 7), R * 0.68 * rng.random() ** 0.5, rng.uniform(12, 34)
            d.ellipse([cx + q * math.cos(a) - s, cy + q * math.sin(a) - s, cx + q * math.cos(a) + s, cy + q * math.sin(a) + s], fill=[(250, 236, 190), (70, 130, 60), (240, 150, 60)][rng.integers(3)])
    im = im.filter(ImageFilter.GaussianBlur(0.9))
    noise = rng.normal(0, 3.2, (h, w, 1))
    vig = 1 - 0.22 * (np.hypot(*np.meshgrid(np.linspace(-1, 1, w), np.linspace(-1, 1, h))) / 1.41)[..., None] ** 2.2
    return Image.fromarray(((np.array(im) + noise) * vig).clip(0, 255).astype("uint8"))


count = 0


def rational(v):
    d = int(abs(v)); m = int((abs(v) - d) * 60)
    return (d, m, round(((abs(v) - d) * 60 - m) * 60, 2))


def save(im, when, place=None, name=None, model="iPhone 15 Pro", front=False):
    global count
    count += 1
    e = Image.Exif()
    if model:
        e[0x010F], e[0x0110], e[0x0131] = "Apple", model, "18.5"
        x = e.get_ifd(0x8769)
        x[0x9003] = x[0x9004] = when.strftime("%Y:%m:%d %H:%M:%S")
        x[0x8827], x[0x829A], x[0x829D], x[0x920A], x[0xA405] = 64 + 16 * (count % 9), 1 / (120 + 40 * (count % 5)), 1.8, 6.9, 24
        x[0xA434] = f"{model} {'front camera 2.69mm f/1.9' if front else 'back camera 6.9mm f/1.78'}"
    if place:
        g, j = e.get_ifd(0x8825), 0.004
        la, lo = place[0] + j * math.sin(count * 2.3), place[1] + j * math.cos(count * 1.7)
        g[1], g[2], g[3], g[4] = "N" if la >= 0 else "S", rational(la), "E" if lo >= 0 else "W", rational(lo)
    p = os.path.join(out, name or f"IMG_{1000 + count}.JPG")
    im.save(p, quality=88, exif=e)
    t = when.timestamp()
    os.utime(p, (t, t))
    return p


MILANO, CEFALU, DOLOMITI, PARIGI = (45.4642, 9.19), (38.0385, 14.0225), (46.41, 11.84), (48.8606, 2.3376)
now = dt.datetime.now().replace(minute=0, second=0, microsecond=0)
year = now.year
lights = ["giorno", "alba", "tramonto", "nuvole", "sera"]

for i in range(28):   # vita di tutti i giorni a Milano
    y = year - 3 + i // 8
    when = dt.datetime(y, 1 + (i * 5) % 11, 3 + (i * 7) % 24, 9 + i % 11, (i * 13) % 60)
    if when > now:
        when = when.replace(year=year - 1)
    k = ["citta", "prato", "piatto", "citta", "prato"][i % 5]
    save(scene(k, lights[(i * 3) % 5], 100 + i, *((W, H) if i % 4 else (H, W))), when, MILANO)
for i in range(18):   # viaggio in Sicilia
    save(scene(["mare", "mare", "piatto", "mare", "citta", "mare"][i % 6], lights[(i * 2) % 4], 200 + i, *((W, H) if i % 5 else (H, W))), dt.datetime(year - 1, 8, 9 + i // 5, 9 + i % 11, 7 * i % 60), CEFALU)
for i in range(16):   # Dolomiti
    save(scene(["monti", "monti", "prato", "monti"][i % 4], lights[i % 4], 300 + i), dt.datetime(year - 2, 9, 12 + i // 6, 8 + i % 10, 11 * i % 60), DOLOMITI)
for i in range(8):    # in questi giorni, negli anni passati
    save(scene(["citta", "monti", "mare"][i % 3], ["sera", "tramonto", "alba"][i % 3], 400 + i), now.replace(year=year - 1 - i % 3, day=min(now.day, 28), hour=10 + i), PARIGI if i % 3 == 2 else MILANO)
dup = scene("mare", "tramonto", 500)
for n in range(2):    # duplicati
    save(dup if n == 0 else dup.resize((W // 2, H // 2)), dt.datetime(year - 1, 8, 11, 20, 5), CEFALU)
shot = Image.new("RGB", (1179, 2556), (250, 250, 252))
d = ImageDraw.Draw(shot)
for i in range(9):
    d.rounded_rectangle([60, 260 + i * 240, 1119, 460 + i * 240], 40, fill=[(230, 240, 255), (255, 238, 228), (232, 250, 236)][i % 3])
shot.save(os.path.join(out, "Screenshot.PNG"))

try:
    import imageio_ffmpeg
    big = scene("mare", "giorno", 600, 2200, 1080)
    p = subprocess.Popen([imageio_ffmpeg.get_ffmpeg_exe(), "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", "1280x720", "-r", "30", "-i", "-", "-f", "lavfi", "-i", "sine=frequency=330:duration=6",
                          "-shortest", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", "-metadata", f"creation_time={year - 1}-08-10T16:30:00Z", os.path.join(out, "VID_2001.MP4")], stdin=subprocess.PIPE)
    for f in range(180):
        p.stdin.write(big.crop((f * 4, 100, f * 4 + 1440, 910)).resize((1280, 720)).tobytes())
    p.stdin.close()
    p.wait()
except ImportError:
    print("imageio-ffmpeg non installato: nessun video")
print(count, "foto")
