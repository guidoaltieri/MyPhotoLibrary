// Raster minimale condiviso tra gli script Node (generazione asset) e il browser
// (editor del personaggio). Lavora su RGBA puri, nessuna dipendenza.

/** @param {string|number[]} c */
export function rgba(c) {
  if (Array.isArray(c)) return c.length === 4 ? c : [c[0], c[1], c[2], 255];
  let h = c.replace('#', '');
  if (h.length === 3) h = h.split('').map((x) => x + x).join('');
  const n = parseInt(h.slice(0, 6), 16);
  const a = h.length === 8 ? parseInt(h.slice(6, 8), 16) : 255;
  return [(n >> 16) & 255, (n >> 8) & 255, n & 255, a];
}
export function hex(c) {
  const [r, g, b, a] = rgba(c);
  const s = '#' + [r, g, b].map((v) => v.toString(16).padStart(2, '0')).join('');
  return a === 255 ? s : s + a.toString(16).padStart(2, '0');
}
/** schiarisce (t>0) o scurisce (t<0) con lieve spostamento di tinta, come nelle ombre dipinte a mano */
export function shade(c, t) {
  const [r, g, b, a] = rgba(c);
  if (t >= 0) {
    // luce calda
    return hex([r + (255 - r) * t, g + (240 - g) * t * 0.95, b + (200 - b) * t * 0.85, a].map((v) => Math.round(Math.max(0, Math.min(255, v)))));
  }
  const k = -t;
  // ombra fredda (verso il viola-blu)
  return hex([r * (1 - k) + 40 * k * 0.4, g * (1 - k) + 30 * k * 0.4, b * (1 - k * 0.8) + 70 * k * 0.4, a].map((v) => Math.round(Math.max(0, Math.min(255, v)))));
}
export function mix(a, b, t) {
  const A = rgba(a), B = rgba(b);
  return hex(A.map((v, i) => Math.round(v + (B[i] - v) * t)));
}
export function withAlpha(c, a) {
  const [r, g, b] = rgba(c);
  return hex([r, g, b, Math.round(a * 255)]);
}

export function rng(seed) {
  let s = typeof seed === 'string' ? [...seed].reduce((h, ch) => (Math.imul(h ^ ch.charCodeAt(0), 16777619) >>> 0), 2166136261) : seed >>> 0;
  const f = () => {
    s |= 0; s = (s + 0x6d2b79f5) | 0;
    let t = Math.imul(s ^ (s >>> 15), 1 | s);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
  f.int = (a, b) => a + Math.floor(f() * (b - a + 1));
  f.pick = (arr) => arr[Math.floor(f() * arr.length)];
  f.chance = (p) => f() < p;
  return f;
}

export class Bitmap {
  constructor(w, h) {
    this.w = w; this.h = h;
    this.data = new Uint8ClampedArray(w * h * 4);
  }
  inside(x, y) { return x >= 0 && y >= 0 && x < this.w && y < this.h; }
  get(x, y) {
    if (!this.inside(x, y)) return [0, 0, 0, 0];
    const i = (y * this.w + x) * 4; const d = this.data;
    return [d[i], d[i + 1], d[i + 2], d[i + 3]];
  }
  alpha(x, y) { return this.inside(x, y) ? this.data[(y * this.w + x) * 4 + 3] : 0; }
  set(x, y, c) {
    x = Math.floor(x); y = Math.floor(y);
    if (!this.inside(x, y) || c == null) return;
    const [r, g, b, a] = rgba(c);
    const i = (y * this.w + x) * 4; const d = this.data;
    if (a >= 255 || d[i + 3] === 0) { d[i] = r; d[i + 1] = g; d[i + 2] = b; d[i + 3] = a; return; }
    if (a === 0) return;
    const fa = a / 255, ba = d[i + 3] / 255, oa = fa + ba * (1 - fa);
    d[i] = (r * fa + d[i] * ba * (1 - fa)) / oa;
    d[i + 1] = (g * fa + d[i + 1] * ba * (1 - fa)) / oa;
    d[i + 2] = (b * fa + d[i + 2] * ba * (1 - fa)) / oa;
    d[i + 3] = oa * 255;
  }
  clear(x, y) { if (this.inside(x, y)) this.data.fill(0, (y * this.w + x) * 4, (y * this.w + x) * 4 + 4); }
  rect(x, y, w, h, c) {
    if (c == null) return;
    for (let j = Math.max(0, Math.floor(y)); j < Math.min(this.h, Math.floor(y + h)); j++)
      for (let i = Math.max(0, Math.floor(x)); i < Math.min(this.w, Math.floor(x + w)); i++) this.set(i, j, c);
  }
  hline(x0, x1, y, c) { for (let x = x0; x <= x1; x++) this.set(x, y, c); }
  vline(x, y0, y1, c) { for (let y = y0; y <= y1; y++) this.set(x, y, c); }
  line(x0, y0, x1, y1, c) {
    x0 = Math.round(x0); y0 = Math.round(y0); x1 = Math.round(x1); y1 = Math.round(y1);
    const dx = Math.abs(x1 - x0), dy = -Math.abs(y1 - y0), sx = x0 < x1 ? 1 : -1, sy = y0 < y1 ? 1 : -1;
    let err = dx + dy;
    for (;;) {
      this.set(x0, y0, c);
      if (x0 === x1 && y0 === y1) break;
      const e2 = 2 * err;
      if (e2 >= dy) { err += dy; x0 += sx; }
      if (e2 <= dx) { err += dx; y0 += sy; }
    }
  }
  /** riempimento poligono a scanline, centro pixel */
  poly(pts, c) {
    let minY = Infinity, maxY = -Infinity;
    for (const [, y] of pts) { minY = Math.min(minY, y); maxY = Math.max(maxY, y); }
    for (let y = Math.floor(minY); y <= Math.ceil(maxY); y++) {
      const yc = y + 0.5; const xs = [];
      for (let i = 0; i < pts.length; i++) {
        const [ax, ay] = pts[i], [bx, by] = pts[(i + 1) % pts.length];
        if ((ay <= yc && by > yc) || (by <= yc && ay > yc)) xs.push(ax + ((yc - ay) / (by - ay)) * (bx - ax));
      }
      xs.sort((a, b) => a - b);
      for (let k = 0; k + 1 < xs.length; k += 2) {
        for (let x = Math.ceil(xs[k] - 0.5); x <= Math.floor(xs[k + 1] - 0.5); x++) this.set(x, y, c);
      }
    }
  }
  ellipse(cx, cy, rx, ry, c) {
    for (let y = Math.floor(cy - ry); y <= Math.ceil(cy + ry); y++)
      for (let x = Math.floor(cx - rx); x <= Math.ceil(cx + rx); x++) {
        const dx = (x + 0.5 - cx) / rx, dy = (y + 0.5 - cy) / ry;
        if (dx * dx + dy * dy <= 1) this.set(x, y, c);
      }
  }
  /** rombo isometrico 2:1 inscritto nel rettangolo (x,y,w,h), w = 2h */
  diamond(x, y, w, h, c) {
    const hw = w / 2, hh = h / 2;
    for (let j = 0; j < h; j++) {
      const k = j < hh ? j : h - 1 - j;
      const half = Math.round(((k + 1) / hh) * hw);
      for (let i = Math.round(hw - half); i < Math.round(hw + half); i++) this.set(x + i, y + j, c);
    }
  }
  blit(src, dx, dy, opts = {}) {
    const { flipX = false, sx = 0, sy = 0, sw = src.w, sh = src.h, tint = null, alpha = 1 } = opts;
    for (let j = 0; j < sh; j++)
      for (let i = 0; i < sw; i++) {
        const p = src.get(sx + (flipX ? sw - 1 - i : i), sy + j);
        if (p[3] === 0) continue;
        let c = p;
        if (tint) c = rgba(tint).map((v, k) => (k < 3 ? Math.round((v * p[k]) / 255) : p[3]));
        if (alpha < 1) c = [c[0], c[1], c[2], Math.round(c[3] * alpha)];
        this.set(dx + i, dy + j, c);
      }
  }
  /** contorno esterno: colore fisso o "selettivo" (versione scura del pixel vicino) */
  outline(color = null, { diagonal = false, darken = -0.6 } = {}) {
    const add = [];
    const nb = diagonal ? [[1, 0], [-1, 0], [0, 1], [0, -1], [1, 1], [-1, -1], [1, -1], [-1, 1]] : [[1, 0], [-1, 0], [0, 1], [0, -1]];
    for (let y = 0; y < this.h; y++)
      for (let x = 0; x < this.w; x++) {
        if (this.alpha(x, y) > 0) continue;
        for (const [ox, oy] of nb) {
          if (this.alpha(x + ox, y + oy) > 200) {
            add.push([x, y, color ?? shade(hex(this.get(x + ox, y + oy)), darken)]);
            break;
          }
        }
      }
    for (const [x, y, c] of add) this.set(x, y, c);
    return this;
  }
  flipped() {
    const b = new Bitmap(this.w, this.h);
    b.blit(this, 0, 0, { flipX: true });
    return b;
  }
  sub(x, y, w, h) {
    const b = new Bitmap(w, h);
    b.blit(this, 0, 0, { sx: x, sy: y, sw: w, sh: h });
    return b;
  }
  /** converte in ImageData-like (browser) */
  toImageData(ctx) {
    const img = ctx.createImageData(this.w, this.h);
    img.data.set(this.data);
    return img;
  }
}

/** compone N bitmap di uguale dimensione in un atlas a griglia */
export function sheet(frames, cols) {
  const fw = frames[0].w, fh = frames[0].h;
  const rows = Math.ceil(frames.length / cols);
  const out = new Bitmap(fw * cols, fh * rows);
  frames.forEach((f, i) => out.blit(f, (i % cols) * fw, Math.floor(i / cols) * fh));
  return out;
}
