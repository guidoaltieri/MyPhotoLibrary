// Oggetti di scena: alberi, arredo urbano romano, monumenti piccoli, mobili e animali.
// Ogni prop restituisce { frames: Bitmap[], ox, oy, fw, fd } dove (ox,oy) è il vertice
// superiore della sua impronta (fw x fd tile) a quota 0.
import { Bitmap, rng, shade, mix } from './raster.js';
import { drawBox, drawPlane, proj } from './iso3d.js';

function canvas(fw, fd, maxZ, margin = 8) {
  const w = (fw + fd) * 32 + margin * 2, h = (fw + fd) * 16 + maxZ + margin * 2;
  return { bmp: new Bitmap(w, h), ox: fd * 32 + margin, oy: maxZ + margin };
}
const P = (c, X, Y, Z) => { const [x, y] = proj(X, Y, Z); return [c.ox + x, c.oy + y]; };
const box = (c, X, Y, Z, w, d, h, col, opts) => drawBox(c.bmp, c.ox, c.oy, X, Y, Z, w, d, h,
  typeof col === 'string' ? { top: shade(col, 0.15), left: col, right: shade(col, -0.25) } : col, opts);
function blob(bmp, cx, cy, rx, ry, cols, r, density = 1) {
  // chioma a grappoli con luce da sinistra-alto
  const n = Math.round(rx * ry * 0.5 * density);
  for (let k = 0; k < n; k++) {
    const a = r() * Math.PI * 2, d = Math.sqrt(r());
    const x = cx + Math.cos(a) * d * rx, y = cy + Math.sin(a) * d * ry;
    const lit = (x - cx) / rx * -0.6 + (y - cy) / ry * -0.8;
    const col = lit > 0.45 ? cols[0] : lit > 0 ? cols[1] : lit > -0.5 ? cols[2] : cols[3];
    const s = r() < 0.5 ? 2 : 3;
    bmp.ellipse(x, y, s, s * 0.8, col);
  }
}
const one = (c, fw = 1, fd = 1, extra = {}) => ({ frames: [c.bmp], ox: c.ox, oy: c.oy, fw, fd, ...extra });

export const PROPS = {
  pino(seed = 'p') {
    const r = rng('pino' + seed);
    const c = canvas(1, 1, 120, 30);
    const [bx, by] = P(c, 0.5, 0.5, 0);
    // tronco inclinato tipico del pino domestico
    const lean = r.int(-8, 8);
    for (let z = 0; z < 78; z++) {
      const x = bx + Math.round((lean * z) / 78);
      c.bmp.rect(x - 2, by - z, 4, 1, z % 7 === 0 ? '#5a3e2c' : '#7a5236');
      c.bmp.set(x - 2, by - z, '#9a6a44');
    }
    const tx = bx + lean, ty = by - 84;
    for (let k = 0; k < 3; k++) { c.bmp.line(tx, ty + 8, tx + (k - 1) * 14, ty, '#6a4630'); }
    blob(c.bmp, tx, ty - 2, 34, 13, ['#7aa850', '#4f8a3a', '#3a6e2e', '#2a5226'], r, 1.6);
    blob(c.bmp, tx - 10, ty - 8, 16, 7, ['#8ab858', '#5a9440', '#3e7230', '#2a5226'], r, 1.2);
    c.bmp.outline(null, { darken: -0.55 });
    return one(c);
  },
  albero(seed = 'a') {
    const r = rng('albero' + seed);
    const c = canvas(1, 1, 90, 20);
    const [bx, by] = P(c, 0.5, 0.5, 0);
    c.bmp.rect(bx - 2, by - 40, 4, 40, '#6e5040');
    c.bmp.rect(bx - 2, by - 40, 1, 40, '#9a7a60');
    blob(c.bmp, bx, by - 56, 22, 26, ['#9ac060', '#68a040', '#4a8034', '#335e28'], r, 1.5);
    c.bmp.outline(null, { darken: -0.55 });
    return one(c);
  },
  fico(seed = 'f') {
    const r = rng('fico' + seed);
    const c = canvas(1, 1, 60, 16);
    const [bx, by] = P(c, 0.5, 0.5, 0);
    for (let k = -1; k <= 1; k++) c.bmp.line(bx, by, bx + k * 8, by - 22, '#8a7a6a');
    blob(c.bmp, bx, by - 32, 20, 15, ['#a0c868', '#70a448', '#4c8436', '#365e2a'], r, 1.4);
    for (let k = 0; k < 6; k++) c.bmp.rect(bx - 14 + r.int(0, 28), by - 40 + r.int(0, 16), 2, 2, '#6a3a6a');
    c.bmp.outline(null, { darken: -0.55 });
    return one(c);
  },
  cespuglio(seed = 'c') {
    const r = rng('cesp' + seed);
    const c = canvas(1, 1, 24, 6);
    const [bx, by] = P(c, 0.5, 0.5, 0);
    blob(c.bmp, bx, by - 8, 16, 9, ['#8ab858', '#5a9440', '#3e7230', '#2a5226'], r, 1.6);
    if (r.chance(0.5)) for (let k = 0; k < 6; k++) c.bmp.set(bx - 12 + r.int(0, 24), by - 14 + r.int(0, 10), r.pick(['#f06a8a', '#ffffff', '#f4d040']));
    c.bmp.outline(null, { darken: -0.55 });
    return one(c);
  },
  limone() {
    const r = rng('lim');
    const c = canvas(1, 1, 50, 8);
    box(c, 0.3, 0.3, 0, 0.4, 0.4, 10, '#b8603a');
    const [bx, by] = P(c, 0.5, 0.5, 10);
    c.bmp.rect(bx, by - 12, 2, 12, '#6a5040');
    blob(c.bmp, bx, by - 22, 12, 11, ['#90c060', '#5a9a40', '#3e7a30', '#2a5a26'], r, 1.5);
    for (let k = 0; k < 7; k++) c.bmp.rect(bx - 9 + r.int(0, 18), by - 30 + r.int(0, 16), 2, 2, '#f4d830');
    c.bmp.outline(null, { darken: -0.55 });
    return one(c);
  },
  panchina() {
    const c = canvas(1, 1, 20);
    const wood = { top: '#b07a44', left: '#9a6a3a', right: '#7a522c' };
    box(c, 0.1, 0.35, 0, 0.08, 0.3, 6, '#3a3a40'); box(c, 0.82, 0.35, 0, 0.08, 0.3, 6, '#3a3a40');
    box(c, 0.05, 0.3, 6, 0.9, 0.4, 2, wood);
    box(c, 0.05, 0.25, 8, 0.9, 0.06, 8, wood);
    c.bmp.outline('#2a1e1a');
    return one(c);
  },
  lampione() {
    const c = canvas(1, 1, 80);
    const [bx, by] = P(c, 0.5, 0.5, 0);
    c.bmp.rect(bx - 2, by - 4, 5, 4, '#2a2e34');
    c.bmp.rect(bx - 1, by - 64, 3, 62, '#3a4048'); c.bmp.rect(bx - 1, by - 64, 1, 62, '#5a6068');
    c.bmp.rect(bx - 1, by - 66, 10, 2, '#3a4048');
    c.bmp.rect(bx + 6, by - 64, 6, 3, '#2a2e34');
    c.bmp.rect(bx + 7, by - 61, 4, 3, '#f4e8b0');
    c.bmp.outline('#1a1418');
    const glow = new Bitmap(c.bmp.w, c.bmp.h);
    for (let y = -10; y <= 10; y++) for (let x = -10; x <= 10; x++) { const d = Math.sqrt(x * x + y * y); if (d < 10) glow.set(bx + 9 + x, by - 59 + y, mix('#ffe8a0', '#ffe8a0', 0).slice(0, 7) + Math.round((1 - d / 10) * 200).toString(16).padStart(2, '0')); }
    return { frames: [c.bmp], glow, ox: c.ox, oy: c.oy, fw: 1, fd: 1 };
  },
  nasone() {
    const c = canvas(1, 1, 30);
    const [bx, by] = P(c, 0.5, 0.5, 0);
    box(c, 0.4, 0.45, 0, 0.25, 0.2, 2, '#8a8a84');
    // la classica fontanella romana in ghisa
    c.bmp.rect(bx - 3, by - 22, 7, 20, '#4a5a52'); c.bmp.rect(bx - 3, by - 22, 2, 20, '#6a7a70');
    c.bmp.rect(bx - 4, by - 24, 9, 3, '#3a4a42');
    c.bmp.rect(bx - 7, by - 14, 4, 2, '#4a5a52');
    c.bmp.rect(bx - 8, by - 12, 1, 9, '#a8dcf0'); c.bmp.set(bx - 8, by - 3, '#ffffff');
    c.bmp.outline('#1e2420');
    return one(c);
  },
  cassonetti() {
    const c = canvas(2, 1, 30);
    box(c, 0.1, 0.15, 0, 0.55, 0.7, 18, '#4a7a4a');
    box(c, 0.75, 0.15, 0, 0.55, 0.7, 18, '#3a5a8a');
    box(c, 1.4, 0.15, 0, 0.55, 0.7, 18, '#d8b030');
    c.bmp.outline('#1a1a1a');
    return one(c, 2, 1);
  },
  vespa(seed = 'v') {
    const r = rng('vespa' + seed);
    const col = r.pick(['#5aa0c8', '#c83a3a', '#e8e0c8', '#8ab870', '#f0b830']);
    const c = canvas(1, 1, 30);
    const [bx, by] = P(c, 0.5, 0.5, 0);
    c.bmp.ellipse(bx - 8, by - 3, 3, 3, '#222'); c.bmp.ellipse(bx + 8, by + 1, 3, 3, '#222');
    c.bmp.poly([[bx - 12, by - 6], [bx + 2, by - 2], [bx + 6, by - 4], [bx + 4, by - 12], [bx - 6, by - 14], [bx - 12, by - 12]], col);
    c.bmp.poly([[bx + 6, by - 4], [bx + 11, by - 2], [bx + 10, by - 18], [bx + 7, by - 18]], shade(col, -0.15));
    c.bmp.rect(bx - 8, by - 16, 9, 3, '#3a2a24');
    c.bmp.rect(bx + 6, by - 22, 7, 2, '#3a3a3a'); c.bmp.rect(bx + 10, by - 20, 2, 2, '#f4f0c0');
    c.bmp.rect(bx - 10, by - 11, 6, 2, shade(col, 0.3));
    c.bmp.outline('#1a1418');
    return one(c);
  },
  auto(seed = 'auto') {
    const r = rng('auto' + seed);
    const col = r.pick(['#c84a3a', '#e8e4da', '#4a6a9a', '#8a9a3a', '#3a3a40', '#d8c050']);
    const c = canvas(2, 1, 30);
    box(c, 0.15, 0.2, 3, 1.7, 0.6, 9, col);
    box(c, 0.55, 0.25, 12, 0.95, 0.5, 8, { top: shade(col, 0.2), left: '#3a4a5a', right: '#2a3440' });
    for (const [X, Y] of [[0.45, 0.8], [1.45, 0.8]]) { const [x, y] = P(c, X, Y, 3); c.bmp.ellipse(x, y, 4, 3, '#1a1a1a'); }
    const [hx, hy] = P(c, 1.85, 0.6, 8); c.bmp.rect(hx - 1, hy - 1, 2, 2, '#f8f0c0');
    c.bmp.outline('#1a1418');
    return one(c, 2, 1);
  },
  stenditoio() {
    const frames = [];
    for (let f = 0; f < 3; f++) {
      const r = rng('panni');
      const c = canvas(2, 1, 40);
      const [x0, y0] = P(c, 0.1, 0.5, 0), [x1, y1] = P(c, 1.9, 0.5, 0);
      c.bmp.rect(x0, y0 - 30, 2, 30, '#6a6a6a'); c.bmp.rect(x1, y1 - 30, 2, 30, '#6a6a6a');
      for (const off of [0, 4]) c.bmp.line(x0 + 1, y0 - 28 + off, x1, y1 - 28 + off, '#e0dcd4');
      const cols = ['#f4f0ea', '#e05a5a', '#5a7ae0', '#f0d050', '#80c080', '#f4a8c0', '#ffffff', '#c890e0'];
      const n = 10;
      for (let k = 1; k < n; k++) {
        const t = k / n; const px = x0 + (x1 - x0) * t, py = y0 - 27 + (y1 - y0) * t;
        const col = r.pick(cols), hgt = r.int(6, 11), wd = r.int(3, 5);
        const sway = Math.round(Math.sin(f * 2.1 + k) * 1.5);
        for (let j = 0; j < hgt; j++) c.bmp.rect(px + Math.round((sway * j) / hgt), py + j, wd, 1, j === hgt - 1 ? shade(col, -0.25) : (j < 2 ? shade(col, 0.1) : col));
        r();
      }
      c.bmp.outline('#2a2228');
      frames.push(c.bmp);
    }
    const c = canvas(2, 1, 40);
    return { frames, ox: c.ox, oy: c.oy, fw: 2, fd: 1 };
  },
  lavatoio() {
    const c = canvas(2, 1, 24);
    const st = { top: '#d8d0c0', left: '#c4baa8', right: '#9a9284' };
    box(c, 0.1, 0.15, 0, 1.8, 0.7, 12, st);
    drawPlane(c.bmp, c.ox, c.oy, [0.25, 0.25, 12], [1.5, 0, 0], [0, 0.5, 0], (a, b) => (Math.sin(a * 20 + b * 6) > 0.7 ? '#bfe4f0' : '#6aacc8'));
    box(c, 0.85, 0.05, 12, 0.1, 0.1, 10, '#6a6a6a');
    c.bmp.outline('#2a2228');
    return one(c, 2, 1);
  },
  carlotta() {
    // Fontana della Carlotta: orcio su pilastro bugnato a punta di diamante
    const c = canvas(2, 2, 100);
    const st = '#cfc6b4';
    box(c, 0.1, 0.1, 0, 1.8, 1.8, 6, { top: '#bfb5a0', left: '#a89e8a', right: '#8a8070' });
    drawPlane(c.bmp, c.ox, c.oy, [0.25, 0.25, 6], [1.5, 0, 0], [0, 1.5, 0], (a, b) => (Math.sin(a * 22 + b * 9) > 0.75 ? '#c8ecf4' : '#5aa4c4'));
    const diam = (base) => (a, b) => {
      const u = (a * 4) % 1, v = (b * 5) % 1;
      const du = u - 0.5, dv = v - 0.5;
      if (Math.abs(du) + Math.abs(dv) > 0.48) return shade(base, -0.3);
      return du < 0 && dv > 0 ? shade(base, 0.2) : du > 0 && dv < 0 ? shade(base, -0.2) : base;
    };
    drawBox(c.bmp, c.ox, c.oy, 0.65, 0.65, 0, 0.7, 0.7, 46, { top: '#ddd4c0', left: st, right: shade(st, -0.25) }, { left: diam(st), right: diam(shade(st, -0.25)) });
    box(c, 0.6, 0.6, 46, 0.8, 0.8, 4, '#d8d0bc');
    const [bx, by] = P(c, 1, 1, 50);
    // orcio
    const terra = '#c8784a';
    for (let y = 0; y < 30; y++) {
      const t = y / 30; const rx = 4 + Math.sin(t * Math.PI) * 9 + (t < 0.15 ? 2 : 0);
      for (let x = -rx; x <= rx; x++) c.bmp.set(bx + x, by - y, x < -rx * 0.3 ? shade(terra, 0.15) : x > rx * 0.5 ? shade(terra, -0.25) : terra);
    }
    c.bmp.rect(bx - 6, by - 32, 12, 3, shade(terra, -0.1));
    c.bmp.ellipse(bx, by - 32, 5, 1.5, '#3a2018');
    // cannella e getto
    const [sx, sy] = P(c, 1, 1.4, 30);
    c.bmp.rect(sx, sy, 2, 2, '#8a8a8a');
    for (let k = 0; k < 18; k++) c.bmp.set(sx + 1 + Math.round(k * 0.15), sy + 2 + k, k % 4 === 0 ? '#ffffff' : '#a8dcf0');
    c.bmp.outline('#2a2228');
    return one(c, 2, 2);
  },
  lapide() {
    const c = canvas(1, 1, 40);
    box(c, 0.25, 0.35, 0, 0.5, 0.3, 4, '#bcb2a0');
    drawBox(c.bmp, c.ox, c.oy, 0.3, 0.42, 4, 0.4, 0.12, 26, { top: '#e8e0d0', left: '#e0d8c8', right: '#b0a898' }, {
      left: (a, b) => (b > 0.2 && b < 0.85 && a > 0.12 && a < 0.88 && Math.floor(b * 26) % 3 === 0 && ((a * 40) | 0) % 5 !== 0 ? '#6a6050' : '#e0d8c8'),
    });
    c.bmp.outline('#3a3028');
    return one(c);
  },
  murale(seed = '1') {
    const r = rng('murale' + seed);
    const c = canvas(2, 1, 50);
    const pal = [['#e84a5a', '#f4c040', '#3ab0c8', '#2a2a5a'], ['#7a3ac8', '#40d0a0', '#f48a30', '#1a1a2a'], ['#f4e04a', '#e8508a', '#4a8ae0', '#1a2a1a']][(+seed - 1) % 3];
    const circles = Array.from({ length: 5 }, () => [r() * 1, r() * 1, 0.1 + r() * 0.25, r.pick(pal)]);
    drawBox(c.bmp, c.ox, c.oy, 0.05, 0.6, 0, 1.9, 0.25, 44, { top: '#c8bca8', left: '#d8ccb4', right: '#a89c88' }, {
      left: (a, b) => {
        if (b < 0.08 || b > 0.94) return '#c8bca8';
        for (const [cx, cy, rr, col] of circles) if ((a - cx) ** 2 * 3 + (b - cy) ** 2 < rr * rr) return col;
        // volto stilizzato
        const fx = (a - 0.55) * 3, fy = (b - 0.5) * 2;
        if (fx * fx + fy * fy < 0.35) return Math.abs(fx) < 0.15 && fy > 0.1 && fy < 0.3 ? pal[3] : pal[1];
        return (Math.floor(a * 12 + b * 6) % 2) ? pal[2] : shade(pal[2], -0.2);
      },
    });
    c.bmp.outline('#2a2228');
    return one(c, 2, 1);
  },
  tavolino() {
    const c = canvas(1, 1, 50);
    box(c, 0.42, 0.42, 0, 0.16, 0.16, 12, '#4a4a50');
    box(c, 0.2, 0.2, 12, 0.6, 0.6, 2, { top: '#e8e4dc', left: '#c8c4bc', right: '#a8a49c' });
    box(c, 0.05, 0.4, 0, 0.12, 0.25, 8, '#8a5a30'); box(c, 0.75, 0.75, 0, 0.25, 0.12, 8, '#8a5a30');
    const [bx, by] = P(c, 0.5, 0.5, 14);
    c.bmp.rect(bx, by - 26, 1, 26, '#e8e4dc');
    c.bmp.poly([[bx - 20, by - 18], [bx, by - 32], [bx + 20, by - 18], [bx, by - 12]], '#e8e2d0');
    c.bmp.poly([[bx, by - 32], [bx + 20, by - 18], [bx, by - 12]], '#c8c0ac');
    c.bmp.hline(bx - 19, bx + 19, by - 17, '#2a6a3a');
    c.bmp.outline('#2a2228');
    return one(c);
  },
  bancarella() {
    const c = canvas(2, 1, 50);
    box(c, 0.1, 0.2, 0, 1.8, 0.6, 12, { top: '#b08050', left: '#9a6a3a', right: '#7a5230' });
    const r = rng('banc');
    for (let k = 0; k < 18; k++) { const [x, y] = P(c, 0.2 + r() * 1.6, 0.3 + r() * 0.4, 12); c.bmp.ellipse(x, y - 1, 2, 2, r.pick(['#e84a3a', '#f4a030', '#8ac040', '#f4e040', '#7a3a8a'])); }
    for (const X of [0.15, 1.8]) { const [x, y] = P(c, X, 0.25, 0); c.bmp.rect(x, y - 36, 1, 36, '#5a4030'); }
    drawPlane(c.bmp, c.ox, c.oy, [0, 0.9, 34], [2, 0, 0], [0, -0.9, 6], (a) => (Math.floor(a * 10) % 2 ? '#e8e4dc' : '#c83a3a'));
    c.bmp.outline('#2a2228');
    return one(c, 2, 1);
  },
  spaventapasseri() {
    const c = canvas(1, 1, 50);
    const [bx, by] = P(c, 0.5, 0.5, 0);
    c.bmp.rect(bx, by - 40, 2, 40, '#7a5a3a'); c.bmp.rect(bx - 10, by - 30, 22, 2, '#7a5a3a');
    c.bmp.rect(bx - 5, by - 31, 12, 12, '#8a4a3a'); c.bmp.ellipse(bx + 1, by - 36, 4, 4, '#e8d8a0');
    c.bmp.rect(bx - 4, by - 42, 10, 2, '#6a5a2a'); c.bmp.rect(bx - 2, by - 45, 6, 3, '#6a5a2a');
    c.bmp.outline('#2a2228');
    return one(c);
  },
  canne() {
    const c = canvas(1, 1, 40);
    const r = rng('canne');
    for (let k = 0; k < 7; k++) { const [x, y] = P(c, 0.2 + r() * 0.6, 0.2 + r() * 0.6, 0); c.bmp.line(x, y, x + r.int(-3, 3), y - r.int(24, 34), '#c8b878'); }
    for (let k = 0; k < 14; k++) { const [x, y] = P(c, 0.2 + r() * 0.6, 0.2 + r() * 0.6, r.int(4, 24)); c.bmp.ellipse(x, y, 2, 1, r.pick(['#5a9a3a', '#3a7a2a'])); c.bmp.set(x, y - 1, '#d84a3a'); }
    c.bmp.outline('#2a2228');
    return one(c);
  },
  metro() {
    const c = canvas(2, 2, 70);
    box(c, 0.1, 0.1, 0, 1.8, 1.8, 3, '#8a8a84');
    drawPlane(c.bmp, c.ox, c.oy, [0.3, 0.3, 3], [1.4, 0, 0], [0, 1.4, 0], (a, b) => (Math.floor(b * 8) % 2 ? '#3a3438' : '#2a2428'));
    box(c, 0.1, 0.1, 3, 1.8, 0.12, 10, '#9a9a94'); box(c, 0.1, 0.1, 3, 0.12, 1.8, 10, '#9a9a94');
    const [bx, by] = P(c, 1.9, 1.9, 0);
    c.bmp.rect(bx - 1, by - 56, 3, 56, '#4a4a50');
    c.bmp.rect(bx - 8, by - 70, 17, 15, '#c8202a'); c.bmp.rect(bx - 7, by - 69, 15, 13, '#d8303a');
    // M bianca
    for (let y = 0; y < 9; y++) { c.bmp.set(bx - 4, by - 66 + y, '#fff'); c.bmp.set(bx + 4, by - 66 + y, '#fff'); }
    for (let k = 0; k < 4; k++) { c.bmp.set(bx - 3 + k, by - 65 + k, '#fff'); c.bmp.set(bx + 3 - k, by - 65 + k, '#fff'); }
    c.bmp.outline('#1a1418');
    return one(c, 2, 2);
  },
  transenna() {
    const c = canvas(1, 1, 24);
    for (const Y of [0.2, 0.8]) { const [x, y] = P(c, 0.5, Y, 0); c.bmp.rect(x, y - 14, 1, 14, '#4a4a4a'); }
    drawPlane(c.bmp, c.ox, c.oy, [0.5, 0.15, 8], [0, 0.7, 0], [0, 0, 6], (a) => (Math.floor(a * 6) % 2 ? '#f4f4f4' : '#d83a3a'));
    c.bmp.outline('#2a2228');
    return one(c);
  },
  sacchi() { const c = canvas(1, 1, 24); for (const [X, Y, Z] of [[0.2, 0.2, 0], [0.5, 0.3, 0], [0.3, 0.3, 8]]) box(c, X, Y, Z, 0.35, 0.35, 8, '#e8e0cc'); c.bmp.outline('#4a4030'); return one(c); },
  poltrona() { const c = canvas(1, 1, 30); box(c, 0.1, 0.1, 0, 0.8, 0.8, 8, '#8a4a5a'); box(c, 0.1, 0.1, 8, 0.8, 0.2, 12, '#7a3a4a'); box(c, 0.1, 0.1, 8, 0.15, 0.8, 6, '#7a3a4a'); box(c, 0.75, 0.1, 8, 0.15, 0.8, 6, '#7a3a4a'); c.bmp.outline('#2a1418'); return one(c); },
  cancello_chiuso() { return gate(false); },
  cancello_aperto() { return gate(true); },
  vaso() {
    const r = rng('vaso');
    const c = canvas(1, 1, 24);
    box(c, 0.35, 0.35, 0, 0.3, 0.3, 7, '#b8603a');
    const [bx, by] = P(c, 0.5, 0.5, 7);
    blob(c.bmp, bx, by - 5, 7, 6, ['#90c060', '#5a9a40', '#3e7a30', '#2a5a26'], r, 2);
    for (let k = 0; k < 4; k++) c.bmp.set(bx - 5 + r.int(0, 10), by - 9 + r.int(0, 6), r.pick(['#f06a8a', '#ffffff', '#f4d040']));
    c.bmp.outline('#2a2228');
    return one(c);
  },
  targa(text = '') {
    const c = canvas(1, 1, 50);
    const [bx, by] = P(c, 0.5, 0.5, 0);
    c.bmp.rect(bx, by - 40, 2, 40, '#4a4a50');
    c.bmp.rect(bx - 12, by - 46, 26, 9, '#f0ece0'); c.bmp.rect(bx - 11, by - 45, 24, 7, '#e8e2d2');
    c.bmp.hline(bx - 9, bx + 10, by - 42, '#4a3a30');
    c.bmp.outline('#2a2228');
    return one(c);
  },
  stendardo(seed = '1') {
    // bandierine tra i balconi (solo sogno)
    const r = rng('stend' + seed);
    const bmp = new Bitmap(140, 40);
    const cols = ['#d83a3a', '#f4c030', '#3a8ad8', '#f4f0e8', '#8a3ad8', '#3ac87a'];
    for (let x = 0; x < 140; x++) {
      const y = Math.round(6 + Math.sin((x / 139) * Math.PI) * 14);
      bmp.set(x, y, '#5a4a40');
      if (x % 10 === 2) { const col = r.pick(cols); for (let k = 0; k < 7; k++) for (let j = 0; j <= Math.min(k, 6 - k) * 1.4; j++) bmp.set(x + k, y + 1 + j, col); }
    }
    return { frames: [bmp], ox: 70, oy: 0, fw: 1, fd: 1 };
  },
  // ---- arredi di casa ----
  letto(seed = 'd') {
    const c = canvas(2, 1, 30);
    box(c, 0.05, 0.05, 0, 1.9, 0.9, 8, '#7a4a2a');
    box(c, 0.1, 0.1, 8, 1.8, 0.8, 4, { top: '#f4f0e8', left: '#e0dcd2', right: '#c4c0b6' });
    box(c, 0.6, 0.08, 9, 1.35, 0.84, 4, { top: seed === 'blu' ? '#5a7ac0' : '#c85a5a', left: seed === 'blu' ? '#4a68a8' : '#a84a4a', right: seed === 'blu' ? '#3a5488' : '#883a3a' });
    box(c, 0.15, 0.15, 12, 0.35, 0.7, 3, { top: '#ffffff', left: '#e8e8e8', right: '#cfcfcf' });
    box(c, 0.0, 0.0, 0, 0.08, 1.0, 22, '#6a3e22');
    c.bmp.outline('#2a1e1a');
    return one(c, 2, 1);
  },
  lettino() {
    const c = canvas(1, 1, 24);
    box(c, 0.05, 0.1, 0, 0.9, 0.8, 7, '#d8a060');
    box(c, 0.1, 0.15, 7, 0.8, 0.7, 3, { top: '#a8e0a0', left: '#88c080', right: '#68a060' });
    box(c, 0.1, 0.18, 10, 0.25, 0.6, 2, '#ffffff');
    c.bmp.outline('#2a1e1a');
    return one(c);
  },
  comodino() { const c = canvas(1, 1, 24); box(c, 0.2, 0.2, 0, 0.6, 0.6, 12, '#8a5a32'); const [x, y] = P(c, 0.5, 0.5, 12); c.bmp.rect(x - 2, y - 6, 5, 5, '#e8c070'); c.bmp.outline('#2a1e1a'); return one(c); },
  armadio() {
    const c = canvas(1, 1, 64);
    drawBox(c.bmp, c.ox, c.oy, 0.1, 0.1, 0, 0.6, 0.85, 56, { top: '#9a6a3a', left: '#8a5a30', right: '#6a4424' }, {
      right: (a, b) => (Math.abs(a - 0.5) < 0.02 ? '#3a2414' : (b > 0.5 && b < 0.54 && Math.abs(a - 0.5) < 0.12 ? '#d8b048' : '#6a4424')),
    });
    c.bmp.outline('#2a1e1a');
    return one(c);
  },
  tavolo() {
    const c = canvas(2, 1, 30);
    for (const [X, Y] of [[0.2, 0.2], [1.7, 0.2], [0.2, 0.7], [1.7, 0.7]]) box(c, X, Y, 0, 0.1, 0.1, 13, '#6a4424');
    box(c, 0.1, 0.1, 13, 1.8, 0.8, 2, { top: '#e8d8c0', left: '#9a6a3a', right: '#7a5230' });
    c.bmp.outline('#2a1e1a');
    return one(c, 2, 1);
  },
  sedia() { const c = canvas(1, 1, 30); box(c, 0.3, 0.3, 0, 0.4, 0.4, 9, '#8a5a30'); box(c, 0.3, 0.25, 9, 0.4, 0.06, 10, '#8a5a30'); c.bmp.outline('#2a1e1a'); return one(c); },
  cucina() {
    const c = canvas(2, 1, 40);
    drawBox(c.bmp, c.ox, c.oy, 0.05, 0.1, 0, 1.9, 0.8, 18, { top: '#d8d4cc', left: '#e8e4dc', right: '#c4c0b8' }, {
      left: (a, b) => (Math.floor(a * 4) !== Math.floor((a + 0.01) * 4) || b < 0.08 ? '#9a968e' : b > 0.7 && b < 0.76 ? '#8a8680' : '#e8e4dc'),
    });
    for (const X of [0.4, 0.75]) { const [x, y] = P(c, X, 0.5, 18); c.bmp.ellipse(x, y, 4, 2, '#2a2a2a'); c.bmp.ellipse(x, y, 2, 1, '#4a4a4a'); }
    // moka
    const [mx, my] = P(c, 0.75, 0.5, 18);
    c.bmp.rect(mx - 2, my - 7, 5, 7, '#b8b8bc'); c.bmp.rect(mx - 2, my - 7, 1, 7, '#e0e0e4'); c.bmp.rect(mx - 3, my - 9, 7, 2, '#3a3a3a'); c.bmp.rect(mx + 3, my - 6, 2, 3, '#3a3a3a');
    const [sx, sy] = P(c, 1.5, 0.5, 18); c.bmp.ellipse(sx, sy, 6, 3, '#9ab0b8');
    c.bmp.outline('#2a1e1a');
    return one(c, 2, 1);
  },
  frigo() { const c = canvas(1, 1, 64); drawBox(c.bmp, c.ox, c.oy, 0.15, 0.15, 0, 0.7, 0.7, 50, { top: '#f0f0f0', left: '#e8e8ec', right: '#c8c8d0' }, { left: (a, b) => (b > 0.62 && b < 0.65 ? '#9a9aa0' : a > 0.85 && (b > 0.7 || (b > 0.3 && b < 0.55)) ? '#8a8a90' : '#e8e8ec') }); c.bmp.outline('#2a2228'); return one(c); },
  divano() {
    const c = canvas(2, 1, 30);
    box(c, 0.05, 0.1, 0, 1.9, 0.8, 8, '#5a7a8a');
    box(c, 0.05, 0.1, 8, 1.9, 0.22, 10, '#4a6a7a');
    box(c, 0.05, 0.1, 8, 0.2, 0.8, 5, '#4a6a7a'); box(c, 1.75, 0.1, 8, 0.2, 0.8, 5, '#4a6a7a');
    box(c, 0.6, 0.4, 8, 0.35, 0.3, 4, '#e8c050');
    c.bmp.outline('#1e2428');
    return one(c, 2, 1);
  },
  tv() { const c = canvas(1, 1, 40); box(c, 0.2, 0.3, 0, 0.6, 0.4, 10, '#6a4424'); drawBox(c.bmp, c.ox, c.oy, 0.25, 0.45, 10, 0.5, 0.06, 18, { top: '#2a2a2a', left: '#1a1a1e', right: '#2a2a2e' }, { left: (a, b) => (a > 0.06 && a < 0.94 && b > 0.08 && b < 0.92 ? '#3a4a6a' : '#1a1a1e') }); c.bmp.outline('#101014'); return one(c); },
  appendiabiti() {
    const c = canvas(1, 1, 60);
    const [bx, by] = P(c, 0.5, 0.5, 0);
    c.bmp.rect(bx - 4, by - 2, 9, 2, '#5a3a24'); c.bmp.rect(bx, by - 48, 2, 48, '#6a4424');
    c.bmp.poly([[bx - 6, by - 44], [bx + 7, by - 44], [bx + 8, by - 20], [bx - 7, by - 20]], '#4a5a3a');
    c.bmp.rect(bx - 6, by - 44, 2, 24, '#5a6a48');
    c.bmp.outline('#1a1418');
    return one(c);
  },
  wc() { const c = canvas(1, 1, 30); box(c, 0.3, 0.15, 0, 0.4, 0.15, 18, '#f4f4f4'); box(c, 0.32, 0.3, 0, 0.36, 0.45, 9, '#ececec'); c.bmp.outline('#4a5a60'); return one(c); },
  vasca() { const c = canvas(2, 1, 20); box(c, 0.05, 0.1, 0, 1.9, 0.8, 11, { top: '#f8f8f8', left: '#eeeeee', right: '#d0d0d0' }); drawPlane(c.bmp, c.ox, c.oy, [0.15, 0.2, 11], [1.7, 0, 0], [0, 0.6, 0], () => '#bcdce8'); c.bmp.outline('#4a5a60'); return one(c, 2, 1); },
  lavandino() { const c = canvas(1, 1, 40); box(c, 0.25, 0.2, 0, 0.5, 0.5, 16, '#f0f0f0'); const [x, y] = P(c, 0.5, 0.45, 16); c.bmp.ellipse(x, y, 5, 2, '#bcd0d8'); box(c, 0.3, 0.05, 16, 0.4, 0.06, 14, '#c8dce4'); c.bmp.outline('#4a5a60'); return one(c); },
  giocattoli() { const c = canvas(1, 1, 20); const r = rng('gioc'); for (let k = 0; k < 6; k++) { const [x, y] = P(c, 0.2 + r() * 0.6, 0.2 + r() * 0.6, 0); c.bmp.rect(x - 2, y - 4, 4, 4, r.pick(['#e84a4a', '#4a8ae8', '#f4d040', '#4ac860'])); } c.bmp.outline('#2a2228'); return one(c); },
  zaino_scuola() { const c = canvas(1, 1, 24); box(c, 0.3, 0.35, 0, 0.4, 0.3, 14, '#e85a8a'); box(c, 0.32, 0.6, 3, 0.36, 0.08, 7, '#f4d040'); c.bmp.outline('#2a2228'); return one(c); },
  scrivania() { const c = canvas(2, 1, 30); box(c, 0.1, 0.1, 0, 1.8, 0.7, 14, '#c8a070'); const [x, y] = P(c, 0.6, 0.4, 14); c.bmp.rect(x - 4, y - 3, 8, 3, '#f4f0e8'); c.bmp.outline('#2a1e1a'); return one(c, 2, 1); },
  libreria() {
    const r = rng('lib');
    const c = canvas(1, 1, 64);
    drawBox(c.bmp, c.ox, c.oy, 0.1, 0.1, 0, 0.8, 0.35, 50, { top: '#8a5a30', left: '#7a4a28', right: '#5a3820' }, {
      left: (a, b) => { const sh2 = (b * 5) % 1; if (sh2 < 0.1) return '#5a3820'; const k = Math.floor(a * 12); return ['#c84a3a', '#3a6aa8', '#e8c050', '#4a8a4a', '#8a4a8a', '#e8e0d0'][(k * 7 + Math.floor(b * 5) * 3) % 6]; },
    });
    r();
    c.bmp.outline('#2a1e1a');
    return one(c);
  },
  pianta() { return PROPS.vaso(); },
  porta_casa() {
    const c = canvas(1, 1, 64);
    drawPlane(c.bmp, c.ox, c.oy, [0.15, 0.5, 0], [0.7, 0, 0], [0, 0, 50], (a, b) => (a < 0.08 || a > 0.92 || b > 0.95 ? '#5a3820' : Math.abs(a - 0.5) < 0.02 ? '#3a2414' : b > 0.45 && b < 0.5 && a > 0.75 && a < 0.85 ? '#d8b048' : '#7a4a2a'));
    c.bmp.outline('#1a1418');
    return one(c);
  },
  porta_bagno() {
    const c = canvas(1, 1, 64);
    drawPlane(c.bmp, c.ox, c.oy, [0.5, 0.15, 0], [0, 0.7, 0], [0, 0, 50], (a, b) => (a < 0.08 || a > 0.92 || b > 0.95 ? '#9a9a94' : b > 0.6 && b < 0.72 && a > 0.3 && a < 0.7 ? '#d83a3a' : '#e8e4da'));
    c.bmp.outline('#1a1418');
    return one(c);
  },
  finestra_ballatoio() {
    const c = canvas(1, 1, 64);
    drawPlane(c.bmp, c.ox, c.oy, [0.15, 0.1, 16], [0.7, 0, 0], [0, 0, 34], (a, b) => (a < 0.08 || a > 0.92 || b < 0.06 || b > 0.94 ? '#e8e0d0' : Math.abs(a - 0.5) < 0.03 ? '#e8e0d0' : (a + b) % 0.3 < 0.04 ? '#c8e4f4' : '#8ab4d4'));
    c.bmp.outline('#2a2228');
    return one(c);
  },
  // ---- oggetti raccoglibili ----
  occhiali() { const b = new Bitmap(12, 8); b.ellipse(3, 4, 2.5, 2, '#3a3a3a'); b.ellipse(9, 4, 2.5, 2, '#3a3a3a'); b.ellipse(3, 4, 1.5, 1, '#a8d8f0'); b.ellipse(9, 4, 1.5, 1, '#a8d8f0'); b.hline(5, 7, 3, '#3a3a3a'); return { frames: [b], ox: 6, oy: 7, fw: 1, fd: 1, flat: true }; },
  pallone() { const b = new Bitmap(10, 10); b.ellipse(5, 5, 4.5, 4.5, '#f4f4f4'); b.rect(4, 4, 3, 3, '#2a2a2a'); b.set(1, 5, '#2a2a2a'); b.set(8, 3, '#2a2a2a'); b.set(5, 8, '#2a2a2a'); b.outline('#3a3a3a'); return { frames: [b], ox: 5, oy: 10, fw: 1, fd: 1, flat: true }; },
  chiavi() { const b = new Bitmap(12, 12); b.ellipse(4, 4, 3, 3, '#d8b040'); b.ellipse(4, 4, 1.5, 1.5, null); b.clear(4, 4); b.clear(3, 4); b.clear(4, 3); b.rect(6, 6, 5, 2, '#d8b040'); b.rect(9, 8, 1, 2, '#d8b040'); b.rect(7, 8, 1, 1, '#d8b040'); b.outline('#5a3a10'); return { frames: [b], ox: 6, oy: 12, fw: 1, fd: 1, flat: true }; },
  radiolina() { const b = new Bitmap(14, 12); b.rect(1, 3, 12, 8, '#8a2a2a'); b.rect(2, 4, 5, 6, '#3a3a3a'); for (let y = 4; y < 10; y += 2) b.hline(2, 6, y, '#6a6a6a'); b.rect(8, 5, 4, 2, '#e8d8a0'); b.vline(11, 0, 3, '#5a5a5a'); b.outline('#2a1414'); return { frames: [b], ox: 7, oy: 12, fw: 1, fd: 1, flat: true }; },
  pacco() { const c = canvas(1, 1, 20); box(c, 0.3, 0.3, 0, 0.4, 0.4, 10, '#c8a070'); const [x, y] = P(c, 0.5, 0.5, 10); c.bmp.hline(x - 6, x + 6, y, '#6a5a4a'); c.bmp.outline('#3a2a1a'); return one(c); },
};

function gate(open) {
  const c = canvas(1, 2, 64);
  const st = { top: '#d8ccb0', left: '#c8bca0', right: '#a09478' };
  box(c, 0.35, 0.0, 0, 0.3, 0.25, 50, st);
  box(c, 0.35, 1.75, 0, 0.3, 0.25, 50, st);
  // arco
  drawPlane(c.bmp, c.ox, c.oy, [0.65, 2, 40], [0, -2, 0], [0, 0, 14], (a, b) => { const u = (a - 0.5) * 4, v = b * 1.2; return u * u + v * v * 4 < 1.6 && b < 0.7 ? null : '#c8bca0'; });
  if (!open) {
    drawPlane(c.bmp, c.ox, c.oy, [0.5, 1.75, 0], [0, -1.5, 0], [0, 0, 40], (a, b) => (Math.floor(a * 1.5 * 32) % 4 === 0 || b > 0.93 || b < 0.05 || Math.abs(b - 0.5) < 0.03 ? '#2a2e30' : null));
  }
  c.bmp.outline('#2a2228');
  return one(c, 1, 2);
}

export function propNames() { return Object.keys(PROPS); }
