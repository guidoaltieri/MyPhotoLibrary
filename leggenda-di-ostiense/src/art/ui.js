// Elementi d'interfaccia: cornici (dorate nel sogno, grigie nella realtà),
// cartiglio dei boss, foglietto della lista, cursori.
import { Bitmap, shade } from './raster.js';

export function drawFrame(kind) {
  const S = 24; const b = new Bitmap(S, S);
  if (kind === 'gold') {
    b.rect(0, 0, S, S, '#3a1c08');
    b.rect(1, 1, S - 2, S - 2, '#e8b830'); b.rect(2, 2, S - 4, S - 4, '#a8701a'); b.rect(3, 3, S - 6, S - 6, '#f4d860');
    b.rect(4, 4, S - 8, S - 8, '#2a1a30'); b.rect(5, 5, S - 10, S - 10, '#241830ee');
    for (const [x, y] of [[1, 1], [S - 5, 1], [1, S - 5], [S - 5, S - 5]]) { b.rect(x, y, 4, 4, '#fff0a0'); b.rect(x + 1, y + 1, 2, 2, '#c84a3a'); }
    for (const x of [11, 12]) { b.set(x, 1, '#fff8c0'); b.set(x, S - 2, '#fff8c0'); b.set(1, x, '#fff8c0'); b.set(S - 2, x, '#fff8c0'); }
  } else if (kind === 'grey') {
    b.rect(0, 0, S, S, '#1e1e22'); b.rect(1, 1, S - 2, S - 2, '#8a8a90'); b.rect(2, 2, S - 4, S - 4, '#2a2a30ee');
  } else if (kind === 'paper') {
    b.rect(0, 0, S, S, '#5a4a30'); b.rect(1, 1, S - 2, S - 2, '#fff6d8');
    for (let y = 2; y < S - 2; y++) for (let x = 2; x < S - 2; x++) if ((x * 7 + y * 13) % 17 === 0) b.set(x, y, '#f0e4c0');
  } else if (kind === 'parchment') {
    b.rect(0, 0, S, S, '#3a2410'); b.rect(1, 1, S - 2, S - 2, '#c8a060'); b.rect(2, 2, S - 4, S - 4, '#f0dca8');
    for (let y = 2; y < S - 2; y++) for (let x = 2; x < S - 2; x++) if ((x * 5 + y * 11) % 13 === 0) b.set(x, y, '#e4c890');
  } else if (kind === 'slot') {
    b.rect(0, 0, S, S, '#1a1420'); b.rect(1, 1, S - 2, S - 2, '#4a3a52'); b.rect(2, 2, S - 4, S - 4, '#2e2436');
  } else if (kind === 'slot_gold') {
    b.rect(0, 0, S, S, '#3a1c08'); b.rect(1, 1, S - 2, S - 2, '#c89028'); b.rect(2, 2, S - 4, S - 4, '#3a2a40');
  }
  return b;
}

/** cursori 16x16: occhio, mano, fumetto, freccia, normale */
export function drawCursor(kind) {
  const b = new Bitmap(16, 16);
  const O = '#1a1418';
  if (kind === 'default') { b.poly([[1, 1], [1, 13], [4, 10], [7, 15], [9, 14], [6, 9], [11, 9]], '#f4f0e8'); }
  if (kind === 'eye') { b.ellipse(8, 8, 7, 4, '#f4f0e8'); b.ellipse(8, 8, 3, 3, '#3a7ac8'); b.ellipse(8, 8, 1.5, 1.5, '#1a1418'); b.set(7, 7, '#fff'); }
  if (kind === 'hand') { b.rect(5, 1, 3, 9, '#f4d8b8'); b.rect(8, 5, 2, 5, '#f4d8b8'); b.rect(10, 6, 2, 4, '#f4d8b8'); b.rect(12, 7, 2, 4, '#f4d8b8'); b.rect(3, 8, 2, 3, '#f4d8b8'); b.rect(4, 9, 10, 5, '#f4d8b8'); b.rect(5, 1, 1, 9, '#fff0d8'); }
  if (kind === 'talk') { b.ellipse(8, 7, 7, 5, '#f4f0e8'); b.poly([[4, 10], [3, 15], [8, 11]], '#f4f0e8'); for (const x of [5, 8, 11]) b.rect(x, 6, 2, 2, '#3a3a3a'); }
  if (kind === 'exit') { b.rect(1, 6, 8, 4, '#f4d040'); b.poly([[8, 2], [15, 8], [8, 14]], '#f4d040'); }
  if (kind === 'use') { b.rect(3, 3, 10, 10, '#e8b830'); b.rect(5, 5, 6, 6, '#3a2a40'); }
  b.outline(O);
  return b;
}

export function drawParticle(kind) {
  if (kind === 'dust') { const b = new Bitmap(3, 3); b.set(1, 1, '#fff8d0'); b.set(0, 1, '#ffe08080'); b.set(2, 1, '#ffe08080'); b.set(1, 0, '#ffe08080'); b.set(1, 2, '#ffe08080'); return b; }
  if (kind === 'spark') { const b = new Bitmap(7, 7); for (let k = 0; k < 7; k++) { b.set(3, k, k === 3 ? '#ffffff' : '#ffe070'); b.set(k, 3, k === 3 ? '#ffffff' : '#ffe070'); } return b; }
  if (kind === 'petal') { const b = new Bitmap(4, 3); b.rect(0, 0, 3, 2, '#f8b0c8'); b.set(3, 1, '#e890a8'); b.set(1, 2, '#e890a8'); return b; }
  if (kind === 'leaf') { const b = new Bitmap(4, 3); b.rect(0, 0, 3, 2, '#8ab84a'); b.set(3, 1, '#6a9a3a'); b.set(1, 2, '#6a9a3a'); return b; }
  if (kind === 'pixel') { const b = new Bitmap(2, 2); b.rect(0, 0, 2, 2, '#ffffff'); return b; }
  if (kind === 'ray') { const b = new Bitmap(40, 200); for (let y = 0; y < 200; y++) for (let x = 0; x < 40; x++) { const a = Math.max(0, (1 - Math.abs(x - 20) / 20) * (1 - y / 200)) * 70; b.set(x, y, `#fff0c0${Math.round(a).toString(16).padStart(2, '0')}`); } return b; }
  if (kind === 'shadow') { const b = new Bitmap(20, 8); b.ellipse(10, 4, 9, 3.5, '#1a102040'); return b; }
  if (kind === 'vignette') { const W = 160, H = 90; const b = new Bitmap(W, H); for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) { const dx = (x - W / 2) / (W / 2), dy = (y - H / 2) / (H / 2); const d = Math.sqrt(dx * dx + dy * dy); const a = Math.max(0, Math.min(1, (d - 0.55) / 0.6)); b.set(x, y, `#100818${Math.round(a * 235).toString(16).padStart(2, '0')}`); } return b; }
  return new Bitmap(1, 1);
}

/** animali: gatto (4 frame camminata x 2 direzioni), piccione (2 camminata + 2 volo), rondone */
export function drawAnimal(kind) {
  if (kind === 'gatto') {
    const frames = [];
    for (let f = 0; f < 4; f++) {
      const b = new Bitmap(20, 14); const c = '#e89a40', d = shade(c, -0.25);
      b.ellipse(9, 8, 6, 3, c); b.ellipse(15, 5, 3, 3, c); b.poly([[13, 3], [13, 0], [15, 2]], c); b.poly([[17, 3], [18, 0], [16, 2]], c);
      b.set(16, 5, '#2a2a2a'); b.rect(6, 7, 6, 1, d);
      const leg = [0, 1, 0, -1][f];
      b.rect(5 + leg, 10, 1, 3, d); b.rect(7 - leg, 10, 1, 3, c); b.rect(11 + leg, 10, 1, 3, d); b.rect(13 - leg, 10, 1, 3, c);
      b.line(3, 7, 1, 3 + (f % 2), c);
      b.outline('#2a1a10'); frames.push(b);
    }
    return frames;
  }
  if (kind === 'piccione') {
    const frames = [];
    for (let f = 0; f < 4; f++) {
      const b = new Bitmap(14, 12); const c = '#8a8a98';
      if (f < 2) { b.ellipse(6, 7, 4, 3, c); b.ellipse(10, 4 + f, 2, 2, '#6a7080'); b.set(10, 4 + f, '#3a8a7a'); b.set(12, 5 + f, '#e8a040'); b.rect(5, 10, 1, 2, '#c86a6a'); b.rect(7, 10, 1, 2, '#c86a6a'); b.rect(2, 6, 3, 2, '#5a5a68'); }
      else { b.ellipse(7, 7, 4, 2, c); b.ellipse(11, 6, 2, 1.5, '#6a7080'); const up = f === 2; b.poly(up ? [[4, 6], [8, 6], [5, 0]] : [[4, 7], [8, 7], [6, 11]], '#a0a0ae'); }
      b.outline('#2a2a30'); frames.push(b);
    }
    return frames;
  }
  if (kind === 'rondone') {
    return [0, 1].map((f) => { const b = new Bitmap(12, 6); b.rect(5, 2, 3, 2, '#2a2a30'); if (f) { b.line(0, 0, 5, 2, '#2a2a30'); b.line(11, 0, 7, 2, '#2a2a30'); } else { b.line(0, 4, 5, 3, '#2a2a30'); b.line(11, 4, 7, 3, '#2a2a30'); } return b; });
  }
  return [new Bitmap(1, 1)];
}
