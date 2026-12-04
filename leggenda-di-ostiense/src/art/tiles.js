// Tile del terreno 64x32: texture continue calcolate in coordinate di tile.
import { Bitmap, rng, mix, shade } from './raster.js';
import { drawPlane } from './iso3d.js';

const frac = (v) => v - Math.floor(v);

/** elenco dei tile: l'indice (da 1) è il gid usato nelle mappe */
export const TILE_DEFS = [
  { name: 'erba', variants: 3 },
  { name: 'erba_fiori', variants: 2 },
  { name: 'sampietrini', variants: 2 },
  { name: 'asfalto', variants: 2 },
  { name: 'strisce', variants: 1 },
  { name: 'marciapiede', variants: 2 },
  { name: 'cortile', variants: 2 },
  { name: 'orto', variants: 2 },
  { name: 'travertino', variants: 2 },
  { name: 'scala_x', variants: 1 },
  { name: 'scala_y', variants: 1 },
  { name: 'acqua', variants: 1 },
  { name: 'terra', variants: 2 },
  { name: 'parquet', variants: 1 },
  { name: 'cucina', variants: 1 },
  { name: 'bagno', variants: 1 },
  { name: 'tappeto', variants: 1 },
  { name: 'ghiaia', variants: 1 },
  { name: 'aiuola', variants: 1 },
  { name: 'vuoto', variants: 1 },
  { name: 'cotto', variants: 1 },
  { name: 'pianerottolo', variants: 1 },
];
export function tileIndex() {
  const idx = {}; let gid = 1;
  for (const d of TILE_DEFS) { idx[d.name] = []; for (let v = 0; v < d.variants; v++) idx[d.name].push(gid++); }
  return idx;
}

function shaderFor(name, variant) {
  const r = rng(name + variant);
  const noise = new Float32Array(64 * 32).map(() => r());
  const n = (x, y) => noise[(y & 31) * 64 + (x & 63)];
  switch (name) {
    case 'erba': return (a, b, x, y) => {
      const v = n(x, y); const base = variant === 2 ? '#6f9a45' : '#77a24a';
      if (v > 0.93) return '#a8c86a'; if (v < 0.08) return '#55803a';
      return (x + y * 3) % 7 === 0 && v > 0.6 ? '#8bb457' : base;
    };
    case 'erba_fiori': return (a, b, x, y) => {
      const v = n(x, y);
      if (v > 0.975) return variant ? '#f0d040' : '#f4f0f0'; if (v > 0.955) return '#e86a8a';
      return v < 0.1 ? '#55803a' : '#77a24a';
    };
    case 'sampietrini': return (a, b, x, y) => {
      const A = a * 4, B = b * 4 + (Math.floor(a * 4) % 2) * 0.5;
      const gap = frac(A) < 0.1 || frac(B) < 0.12;
      if (gap) return '#4a4048';
      const v = n(x, y); const stone = (Math.floor(A) * 7 + Math.floor(B) * 13 + variant) % 5;
      const c = ['#7a7078', '#857a80', '#6e6670', '#8a8088', '#76727a'][stone];
      return frac(B) < 0.3 && frac(A) > 0.2 ? shade(c, 0.12) : v > 0.9 ? shade(c, -0.15) : c;
    };
    case 'asfalto': return (a, b, x, y) => {
      const v = n(x, y);
      return v > 0.92 ? '#5c5a62' : v < 0.06 ? '#3a383e' : variant ? '#48464e' : '#4a484f';
    };
    case 'strisce': return (a, b) => (frac(a * 4) < 0.5 && b > 0.12 && b < 0.88 ? '#d8d6d0' : '#4a484f');
    case 'marciapiede': return (a, b, x, y) => {
      const gx = frac(a * 2) < 0.04, gy = frac(b * 2) < 0.06;
      if (gx || gy) return '#8a7f74';
      const v = n(x, y); return v > 0.9 ? '#c4b8a8' : v < 0.1 ? '#a89c8e' : variant ? '#b8ad9e' : '#b5aa9a';
    };
    case 'cortile': return (a, b, x, y) => {
      const v = n(x, y); return v > 0.85 ? '#b89a72' : v < 0.15 ? '#9a7e5c' : variant ? '#a98c66' : '#ad906a';
    };
    case 'orto': return (a, b, x, y) => {
      const row = frac(a * 3);
      if (row < 0.35) { const v = n(x, y); return v > 0.6 ? '#4f8a36' : v > 0.3 ? '#3d7029' : '#6aa040'; }
      return n(x, y) > 0.8 ? '#7a5a3a' : '#6a4a30';
    };
    case 'travertino': return (a, b, x, y) => {
      const gx = frac(a * 2) < 0.03, gy = frac(b * 2 + (Math.floor(a * 2) % 2) * 0.5) < 0.05;
      if (gx || gy) return '#a8987e';
      const v = n(x, y); return v > 0.93 ? '#e8dcc4' : v < 0.07 ? '#c4b496' : variant ? '#d8caae' : '#d4c6aa';
    };
    case 'scala_x': return (a, b) => { const s = frac(a * 4); return s < 0.18 ? '#8a7a66' : s < 0.3 ? '#e2d6bc' : '#cbbd9f'; };
    case 'scala_y': return (a, b) => { const s = frac(b * 4); return s < 0.18 ? '#8a7a66' : s < 0.3 ? '#e2d6bc' : '#cbbd9f'; };
    case 'acqua': return (a, b, x, y) => {
      const w = Math.sin(a * 18 + b * 7) + Math.sin(b * 23 - a * 5);
      return w > 1.4 ? '#cfeaf0' : w > 0.6 ? '#6ab4cc' : '#4a96b4';
    };
    case 'terra': return (a, b, x, y) => { const v = n(x, y); return v > 0.88 ? '#9a7a54' : v < 0.1 ? '#6e5236' : '#866848'; };
    case 'parquet': return (a, b, x, y) => {
      const pl = Math.floor(a * 6), off = frac(b * 2 + pl * 0.37);
      if (frac(a * 6) < 0.08 || off < 0.03) return '#6a4428';
      return ['#a8743f', '#b07c46', '#9c6a38'][pl % 3];
    };
    case 'cucina': return (a, b) => ((Math.floor(a * 4) + Math.floor(b * 4)) % 2 ? '#e8e2d4' : '#b84a3a');
    case 'bagno': return (a, b) => (frac(a * 5) < 0.06 || frac(b * 5) < 0.06 ? '#9ab0b8' : '#d4e6ea');
    case 'tappeto': return (a, b) => {
      const e = Math.min(a, b, 1 - a, 1 - b);
      return e < 0.06 ? '#e8c870' : e < 0.14 ? '#7a2a30' : (Math.floor(a * 6) + Math.floor(b * 6)) % 2 ? '#a8343a' : '#94303a';
    };
    case 'ghiaia': return (a, b, x, y) => { const v = n(x, y); return v > 0.7 ? '#c8bca8' : v > 0.35 ? '#aea290' : '#968a78'; };
    case 'aiuola': return (a, b, x, y) => {
      const e = Math.min(a, b, 1 - a, 1 - b);
      if (e < 0.06) return '#c8b89a';
      const v = n(x, y); return v > 0.94 ? '#e8507a' : v > 0.9 ? '#f4e060' : v > 0.5 ? '#5a9a3e' : '#4a8434';
    };
    case 'vuoto': return () => '#1a1420';
    case 'cotto': return (a, b, x, y) => (frac(a * 3) < 0.05 || frac(b * 3) < 0.05 ? '#8a4a30' : n(x, y) > 0.8 ? '#c47450' : '#b86848');
    case 'pianerottolo': return (a, b, x, y) => (frac(a * 2) < 0.04 || frac(b * 2) < 0.04 ? '#6a6060' : (Math.floor(a * 8) + Math.floor(b * 8)) % 3 === 0 ? '#c8bcb0' : '#b0a49a');
  }
  return () => '#ff00ff';
}

export function drawTile(name, variant) {
  const b = new Bitmap(64, 32);
  drawPlane(b, 32, 0, [0, 0, 0], [1, 0, 0], [0, 1, 0], shaderFor(name, variant));
  return b;
}

/** tileset completo: una riga di tile 64x32 */
export function drawTileset() {
  const frames = [];
  for (const d of TILE_DEFS) for (let v = 0; v < d.variants; v++) frames.push(drawTile(d.name, v));
  const cols = 8;
  const out = new Bitmap(64 * cols, 32 * Math.ceil(frames.length / cols));
  frames.forEach((f, i) => out.blit(f, (i % cols) * 64, Math.floor(i / cols) * 32));
  return { bmp: out, count: frames.length, cols };
}
