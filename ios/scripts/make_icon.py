#!/usr/bin/env python3
"""Icona dell'app: gli otto petali dell'app per Android, su bianco e su nero (icona scura di iOS 18)."""
import os
import sys

import numpy as np
from PIL import Image, ImageDraw

out = sys.argv[1]
os.makedirs(out, exist_ok=True)
COLORS = [0xFFB300, 0xFF7043, 0xEC407A, 0xAB47BC, 0x5C6BC0, 0x29B6F6, 0x26A69A, 0x9CCC65]
N, S = 1024, 3
M = N * S


def petals(dark):
    img = np.full((M, M, 3), 0.07 if dark else 1.0)
    for k, c in enumerate(COLORS):
        m = Image.new("L", (M, M))
        w, h, r0 = M * 0.185, M * 0.315, M * 0.075
        ImageDraw.Draw(m).rounded_rectangle([M / 2 - w / 2, M / 2 - r0 - h, M / 2 + w / 2, M / 2 - r0], w / 2, fill=255)
        a = np.array(m.rotate(-45 * k, resample=Image.BICUBIC), float)[..., None] / 255
        rgb = np.array([(c >> 16 & 255), (c >> 8 & 255), c & 255]) / 255
        # i petali si sovrappongono come vetri colorati: moltiplicati sul bianco, sommati sul nero
        img = img * (1 - a) + (1 - (1 - img) * (1 - rgb * 0.92) if dark else img * (rgb * 0.93 + 0.07)) * a
    return Image.fromarray((img.clip(0, 1) * 255).astype("uint8")).resize((N, N), Image.LANCZOS)


petals(False).save(os.path.join(out, "icona.png"))
petals(True).save(os.path.join(out, "icona-scura.png"))
