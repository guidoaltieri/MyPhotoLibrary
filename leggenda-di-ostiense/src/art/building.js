// Edifici modulari in volume: due facciate + tetto, composti da moduli
// (piani, finestre con persiane, balconi, negozi, portoni, logge, tetti).
import { Bitmap, rng, shade, mix } from './raster.js';
import { drawPlane, drawBox, proj } from './iso3d.js';
import { glyphs } from './font.js';

const FLOOR = 32;
const memo = new Map();
const sh = (c, t) => {
  const k = c + t.toFixed(3);
  let v = memo.get(k);
  if (!v) { v = shade(c, t); memo.set(k, v); }
  return v;
};

export const WALL_COLORS = {
  ocra: '#d9a35b', ocra_chiaro: '#e2b878', rosso_pompeiano: '#b5533c', giallo: '#e6c066', rosa: '#df9f8e',
  rosa_antico: '#d48a7a', arancio: '#d98a50', crema: '#e8d6b0', mattone: '#a8442e', bianco: '#e6e0d2', grigio: '#a8a49a',
  verde_acqua: '#9cc0a8', interno: '#e8dcc0', interno_cucina: '#d8e4c8', interno_bagno: '#c8dce4', interno_camera: '#e4ccd0',
};
const SHUTTER = { verde: '#4f7a3e', verde_scuro: '#3a5e32', marrone: '#7a4a2a' };
const GLASS = '#2c3448', GLASS_HI = '#5a6a8a', LIGHT = '#ffd982';

/** testo piccolo (font 5x7) per insegne, in coordinate di facciata */
const GL = glyphs();
function textMask(text) {
  const cols = []; // array di colonne booleane alte 7
  for (const ch of text.toUpperCase()) {
    const g = GL[ch] || GL[' '];
    for (let i = 0; i < g[0].length; i++) cols.push([2, 3, 4, 5, 6, 7, 8].map((r) => g[r][i]));
    cols.push(Array(7).fill(false));
  }
  cols.pop();
  return cols;
}

/**
 * spec: { kind, w, d, floors, wall, roof: 'tegole'|'terrazzo'|'piano'|'nessuno', seed, ... }
 * restituisce { bmp, lights, ox, oy, height }
 *   (ox, oy) = pixel che corrisponde al vertice superiore dell'impronta (tile x,y) a quota 0
 */
export function drawBuilding(spec) {
  const s = { floors: 2, roof: 'tegole', wall: WALL_COLORS.ocra, shutters: 'verde', seed: 'b', ...spec };
  if (typeof s.wall === 'string' && WALL_COLORS[s.wall]) s.wall = WALL_COLORS[s.wall];
  const r = rng(s.seed + ':' + s.w + 'x' + s.d);
  const { w, d } = s;
  const H = s.height ?? s.floors * FLOOR + (s.extraHeight ?? 0);
  const roofH = s.roof === 'tegole' ? Math.ceil((Math.min(w, d) / 2 + 0.15) * 22) + 10 : s.roof === 'terrazzo' ? 30 : 8;
  const towerH = (s.tower ? s.tower.floors * FLOOR + 40 : 0) + (s.campanile ? 0 : 0);
  const top = H + Math.max(roofH, towerH) + (s.cross ? 20 : 0) + 12;
  const M = 10;
  const W = (w + d) * 32 + M * 2, Hh = (w + d) * 16 + top + M;
  const bmp = new Bitmap(W, Hh);
  const lights = new Bitmap(W, Hh);
  const ox = d * 32 + M, oy = top;

  const wallLeft = s.wall, wallRight = sh(s.wall, -0.24);

  // ---------------- facciate ----------------
  const segTypes = (face) => {
    const n = face === 'left' ? w : d;
    const segs = [];
    for (let i = 0; i < n; i++) segs.push({ ground: s.groundDefault ?? 'finestra', upper: [] });
    for (const f of s.openings ?? []) if (f.face === face && segs[f.seg]) {
      const span = f.span ?? 1;
      for (let k = 0; k < span && segs[f.seg + k]; k++) Object.assign(segs[f.seg + k], f, { insegnaCenter: (f.seg + span / 2) * 32 });
    }
    // rumore: persiane chiuse / luci / balconi
    segs.forEach((g) => {
      g.closed = []; g.lit = []; g.balcony = []; g.plant = [];
      for (let k = 0; k < s.floors; k++) {
        g.closed.push(r.chance(s.closedChance ?? 0.25));
        g.lit.push(r.chance(s.litChance ?? 0.35));
        g.balcony.push(k > 0 && r.chance(s.balconyChance ?? 0.18));
        g.plant.push(r.chance(0.4));
      }
    });
    return segs;
  };
  const segsL = segTypes('left'), segsR = segTypes('right');

  function facade(face, lenTiles, segs, tint) {
    const len = lenTiles * 32;
    const brick = s.brick;
    const base = face === 'left' ? 0 : -0.24;
    const C = (c) => sh(c, base);
    const wallC = C(s.wall);
    const brickMortar = C(sh(s.wall, 0.25));
    const plinth = C(s.plinth ?? '#bfb196');
    const trim = C(s.trim ?? sh(s.wall, 0.22));
    const trimDark = C(sh(s.wall, -0.2));
    const glass = C(GLASS), glassHi = C(GLASS_HI);
    const shut = C(SHUTTER[s.shutters] ?? s.shutters);
    const shutD = sh(shut, -0.25);
    const ins = s.insegne ?? {};
    return (a, b, x, y) => {
      const u = a * len, v = b * H;
      const ui = Math.floor(u), vi = Math.floor(v);
      const seg = Math.min(segs.length - 1, Math.floor(u / 32));
      const g = segs[seg];
      const lu = u - seg * 32, lv = v % FLOOR;
      const fl = s.windows === 'chiesa' ? (v < 20 ? 0 : 1) : Math.min(s.floors - 1, Math.floor(v / FLOOR));
      const tall = s.floorHeight ? s.floorHeight : FLOOR;
      // cornicione
      if (v > H - 3) return trim;
      if (v > H - 4) return trimDark;
      if (s.style === 'classico') {
        // paraste
        if (lu < 3 || lu > 29) return v < 8 ? plinth : sh(trim, 0.05);
        if (v > H - 12 && v < H - 4) return (ui % 6 < 1) ? trimDark : trim;
      }
      // zoccolo
      if (v < 5 && g.ground !== 'arco') return vi === 4 ? sh(plinth, 0.15) : plinth;
      // marcapiano
      if (fl > 0 && lv < 2 && s.windows !== 'chiesa' && !(g.ground === 'loggia' && fl === s.floors - 1)) return lv < 1 ? trim : trimDark;

      const cu = lu - 16; // centro segmento
      if (fl === 0) {
        const type = g.ground;
        if (type === 'portone') {
          const inDoor = (Math.abs(cu) < 6 && lv < 17) || (cu * cu + (lv - 17) * (lv - 17) < 36 && lv >= 17);
          const inFrame = (Math.abs(cu) < 8 && lv < 17) || (cu * cu + (lv - 17) * (lv - 17) < 64 && lv >= 17);
          if (inDoor) {
            if (g.open) return C('#1c1418');
            const plank = (Math.floor(lu) % 3 === 0) ? C('#4a2c1a') : C('#6a3e22');
            if (Math.abs(cu) < 1) return C('#3a2214');
            if (lv > 7 && lv < 8 && Math.abs(cu) > 2 && Math.abs(cu) < 4) return C('#d8b048');
            return plank;
          }
          if (inFrame) return C('#d8ccb0');
        } else if (type === 'serranda' || type === 'vetrina' || type === 'bar') {
          const doorL = 4, doorR = 28;
          if (lu >= doorL && lu < doorR && lv >= 5 && lv < 20) {
            if (type === 'serranda' && !g.open) return (Math.floor(lv) % 2 === 0) ? C('#8a8e94') : C('#a4a8ae');
            // vetrina illuminata
            if ((Math.floor(lu) - doorL) % 8 === 0) return C('#3a3a3a');
            lights.set(x, y, '#ffcf7a');
            return lv > 16 ? C('#c8a068') : (lu + lv) % 9 < 1 ? glassHi : C('#384050');
          }
          // insegna
          if ((g.span > 1 ? true : lu >= 2 && lu < 30) && lv >= 21 && lv < 30 && Math.abs(u - (g.insegnaCenter ?? seg * 32 + 16)) < (g.span ?? 1) * 16 - 2) {
            const txt = g.insegna ?? '';
            const col = g.insegnaColor ?? (type === 'bar' ? '#2a5a3a' : '#7a2a2a');
            if (txt) {
              const mask = textMask(txt);
              const tx = Math.floor(u - (g.insegnaCenter ?? seg * 32 + 16) + mask.length / 2), ty = 6 - Math.floor(lv - 22);
              if (tx >= 0 && tx < mask.length && ty >= 0 && ty < 7 && mask[tx][ty]) { lights.set(x, y, '#fff0b0'); return C('#f4e8c8'); }
            }
            return lv < 22 || lv >= 29 ? C(sh(col, -0.3)) : C(col);
          }
        } else if (type === 'arco') {
          const inA = (Math.abs(cu) < 12 && lv < 20) || (cu * cu + (lv - 20) * (lv - 20) < 144 && lv >= 20);
          const inF = (Math.abs(cu) < 14 && lv < 20) || (cu * cu + (lv - 20) * (lv - 20) < 196 && lv >= 20);
          if (inA) return lv < 3 ? C('#6a6058') : C(mix('#2a2026', s.wall, 0.12 + (lv / 40) * 0.1));
          if (inF) return trim;
          if (v < 5) return plinth;
        } else if (type === 'muro') {
          // niente
        } else if (type === 'finestra') {
          if (Math.abs(cu) < 4 && lv >= 9 && lv < 21) {
            if (Math.floor(lu) % 2 === 0 || Math.floor(lv) % 4 === 0) return C('#3a3434'); // inferriata
            if (g.lit[0]) lights.set(x, y, LIGHT);
            return glass;
          }
          if (Math.abs(cu) < 5 && lv >= 8 && lv < 22) return trim;
        }
        if (brick) return (vi % 3 === 0 || (ui + (Math.floor(vi / 3) % 2) * 3) % 6 === 0) ? brickMortar : ((ui * 7 + vi * 3) % 11 === 0 ? sh(wallC, -0.08) : wallC);
        return wallC;
      }
      // piani superiori
      if (g.upper?.[fl] === 'muro') return brick ? wallC : wallC;
      if (g.ground === 'loggia' && fl === s.floors - 1) {
        if (lu < 3 || lu > 29) return trim;
        const inA = (lv < 22) || (cu * cu + (lv - 22) * (lv - 22) < 169);
        if (inA && lv >= 2) return C(lv < 5 ? '#8a7a6a' : '#3a2e34');
        return trim;
      }
      if (s.windows === 'none') return wallC;
      if (s.windows === 'slit') {
        if (Math.abs(cu) < 1.5 && lv >= 10 && lv < 22) return glass;
        return ((ui * 31 + vi * 17) % 23 === 0) ? sh(wallC, -0.06) : wallC;
      }
      if (s.windows === 'chiesa') {
        if (fl === 0 && s.floors > 1) {
          // fascia alta della navata: finestre lunghe ad arco
        }
        const inW = (Math.abs(cu) < 4 && v > 18 && v < H - 18) || (cu * cu + (v - (H - 18)) ** 2 < 16 && v >= H - 18);
        if (inW) { const lead = (Math.floor(v) % 6 === 0) || Math.abs(cu) < 0.6; return lead ? C('#3a3040') : ((Math.floor(v / 6) + seg) % 3 === 0 ? C('#c86a4a') : (Math.floor(v / 6) % 2 ? C('#5a7ac0') : C('#e0c060'))); }
        if ((Math.abs(cu) < 5 && v > 17 && v < H - 18) || (cu * cu + (v - (H - 18)) ** 2 < 25 && v >= H - 18)) return trim;
        return ((ui * 31 + vi * 17) % 23 === 0) ? sh(wallC, -0.06) : wallC;
      }
      const ww = s.windowW ?? 5, wTop = s.arched ? 22 : 24;
      const inWin = Math.abs(cu) < ww && lv >= 9 && lv < wTop;
      const inArchTop = s.arched && lv >= 22 && cu * cu + (lv - 22) * (lv - 22) < ww * ww;
      if (inWin || inArchTop) {
        if (g.closed[fl]) return (Math.floor(lv) % 2 === 0) ? shutD : shut;
        if (Math.abs(cu) < 0.6) return trim;
        if (g.lit[fl]) { lights.set(x, y, LIGHT); }
        return (lu + lv) % 7 < 1 && lv > 14 ? glassHi : glass;
      }
      if (Math.abs(cu) < ww + 1 && ((lv >= 8 && lv < wTop + 1) || (s.arched && cu * cu + (lv - 22) * (lv - 22) < (ww + 1) * (ww + 1) && lv >= 22))) return trim;
      // persiane aperte
      if (!g.closed[fl] && Math.abs(cu) >= ww + 1 && Math.abs(cu) < ww + 5 && lv >= 9 && lv < 24) return Math.floor(lv) % 2 === 0 ? shutD : shut;
      // davanzale e timpano barocchetto
      if (Math.abs(cu) < ww + 3 && lv >= 6 && lv < 8) return sh(trim, 0.1);
      if (s.pediment !== false && Math.abs(cu) < ww + 3 && lv >= 25 && lv < 27 && Math.abs(cu) < ww + 3 - (lv - 25)) return lv < 26 ? trim : trimDark;
      if (brick) return (vi % 3 === 0 || (ui + (Math.floor(vi / 3) % 2) * 3) % 6 === 0) ? brickMortar : ((ui * 7 + vi * 3) % 11 === 0 ? sh(wallC, -0.08) : wallC);
      // rampicante
      if (s.ivy && s.ivy.face === face && Math.abs(lu - s.ivy.at) < 9 - v / 12 && ((ui * 13 + vi * 7) % 5 < 3)) return ((ui + vi) % 4 === 0) ? C('#7ab050') : C('#4a8034');
      // leggera variazione dell'intonaco
      return ((ui * 31 + vi * 17) % 23 === 0) ? sh(wallC, -0.06) : ((ui * 13 + vi * 29) % 37 === 0 ? sh(wallC, 0.06) : wallC);
    };
  }

  // tetto: parti posteriori prima
  const o = 0.14;
  const roofC = s.roofColor ?? '#b8573a';
  const roofTex = (base, axis, lenPx) => (a, b) => {
    const t = axis === 'a' ? a * lenPx : b * lenPx;
    const row = Math.floor((axis === 'a' ? b : a) * 9);
    const col = Math.floor(t / 3) % 2;
    const c = col ? base : sh(base, -0.12);
    return (axis === 'a' ? b * 9 : a * 9) % 1 < 0.22 ? sh(base, -0.3) : row % 2 && col ? sh(base, 0.08) : c;
  };

  if (s.roof === 'tegole' && !s.gable) {
    const along = w >= d ? 'X' : 'Y';
    const run = (Math.min(w, d) / 2 + o);
    const rh = Math.round(run * 22);
    const Z = H;
    const R = roofC;
    if (along === 'X') {
      const L = w + 2 * o;
      const fr = run / L;
      // falda posteriore (-Y)
      drawPlane(bmp, ox, oy, [-o, -o, Z], [L, 0, 0], [0, run, rh], (a, b) => (a >= b * fr && a <= 1 - b * fr ? sh(R, -0.1) : null));
      // falda di sinistra (-X)
      drawPlane(bmp, ox, oy, [-o, d + o, Z], [0, -(d + 2 * o), 0], [run, 0, rh], (a, b) => (a >= b * 0.5 && a <= 1 - b * 0.5 ? sh(R, 0.05) : null));
      // falda frontale (+Y), illuminata
      const tex = roofTex(R, 'a', L * 32);
      drawPlane(bmp, ox, oy, [-o, d + o, Z], [L, 0, 0], [0, -run, rh], (a, b) => (a >= b * fr - 0.002 && a <= 1 - b * fr + 0.002 ? (b > 0.97 ? sh(R, 0.3) : tex(a, b)) : null));
      // falda destra (+X) in ombra
      const tex2 = roofTex(sh(R, -0.25), 'a', (d + 2 * o) * 32);
      drawPlane(bmp, ox, oy, [w + o, d + o, Z], [0, -(d + 2 * o), 0], [-run, 0, rh], (a, b) => (a >= b * 0.5 && a <= 1 - b * 0.5 ? (Math.abs(a - 0.5) > 0.5 - b * 0.5 - 0.02 ? sh(R, 0.15) : tex2(a, b)) : null));
    } else {
      const L = d + 2 * o;
      const fr = run / L;
      drawPlane(bmp, ox, oy, [-o, -o, Z], [0, L, 0], [run, 0, rh], (a, b) => (a >= b * fr && a <= 1 - b * fr ? sh(R, -0.1) : null));
      drawPlane(bmp, ox, oy, [-o, -o, Z], [w + 2 * o, 0, 0], [0, run, rh], (a, b) => (a >= b * 0.5 && a <= 1 - b * 0.5 ? sh(R, -0.05) : null));
      const tex = roofTex(R, 'a', (w + 2 * o) * 32);
      drawPlane(bmp, ox, oy, [-o, d + o, Z], [w + 2 * o, 0, 0], [0, -run, rh], (a, b) => (a >= b * 0.5 && a <= 1 - b * 0.5 ? (Math.abs(a - 0.5) > 0.5 - b * 0.5 - 0.02 ? sh(R, 0.3) : tex(a, b)) : null));
      const tex2 = roofTex(sh(R, -0.25), 'a', L * 32);
      drawPlane(bmp, ox, oy, [w + o, d + o, Z], [0, -L, 0], [-run, 0, rh], (a, b) => (a >= b * fr - 0.002 && a <= 1 - b * fr + 0.002 ? (b > 0.97 ? sh(R, 0.1) : tex2(a, b)) : null));
    }
  }

  // tetto a capanna (chiese): colmo lungo X (timpano a destra) o lungo Y (timpano a sinistra)
  if (s.roof === 'tegole' && s.gable) {
    const R = roofC;
    const Z = H;
    if (s.gable === 'right') {
      const run = d / 2 + o, rh = Math.round(run * 26);
      drawPlane(bmp, ox, oy, [-o, -o, Z], [w + 2 * o, 0, 0], [0, run, rh], () => sh(R, -0.1));
      drawPlane(bmp, ox, oy, [w, d, Z], [0, -d, 0], [0, 0, rh + 2], (a, b) => (b <= 1 - Math.abs(a - 0.5) * 2 ? (b > 0.94 - Math.abs(a - 0.5) * 2 ? sh(wallRight, 0.2) : wallRight) : null));
      const tex = roofTex(R, 'a', (w + 2 * o) * 32);
      drawPlane(bmp, ox, oy, [-o, d + o, Z], [w + 2 * o, 0, 0], [0, -run, rh], (a, b) => (b > 0.97 ? sh(R, 0.3) : tex(a, b)));
    } else {
      const run = w / 2 + o, rh = Math.round(run * 26);
      drawPlane(bmp, ox, oy, [-o, -o, Z], [0, d + 2 * o, 0], [run, 0, rh], () => sh(R, -0.1));
      drawPlane(bmp, ox, oy, [0, d, Z], [w, 0, 0], [0, 0, rh + 2], (a, b) => (b <= 1 - Math.abs(a - 0.5) * 2 ? (b > 0.94 - Math.abs(a - 0.5) * 2 ? sh(s.wall, 0.2) : s.wall) : null));
      const tex = roofTex(sh(R, -0.25), 'a', (d + 2 * o) * 32);
      drawPlane(bmp, ox, oy, [w + o, d + o, Z], [0, -(d + 2 * o), 0], [-run, 0, rh], (a, b) => (b > 0.97 ? sh(R, 0.1) : tex(a, b)));
    }
  }

  // facciate
  drawPlane(bmp, ox, oy, [0, d, 0], [w, 0, 0], [0, 0, H], facade('left', w, segsL));
  drawPlane(bmp, ox, oy, [w, d, 0], [0, -d, 0], [0, 0, H], facade('right', d, segsR));
  // spigolo
  for (let z = 0; z < H; z++) { const [px, py] = proj(w, d, z); bmp.set(ox + px, oy + py, sh(s.wall, 0.12)); }

  // rosone e portale sulla facciata della chiesa (timpano)
  if (s.rose) {
    const face = s.gable === 'left' ? 'left' : 'right';
    const cx = 0.5, cz = H + 6;
    const O = face === 'left' ? [0, d, 0] : [w, d, 0];
    const U = face === 'left' ? [w, 0, 0] : [0, -d, 0];
    const len = (face === 'left' ? w : d) * 32;
    drawPlane(bmp, ox, oy, O, U, [0, 0, H + 30], (a, b) => {
      const u = (a - cx) * len, v = b * (H + 30) - cz;
      const rr = u * u + v * v;
      if (rr < 30) return (Math.floor(Math.atan2(v, u) * 2.5) % 2) ? '#c0465a' : '#4a6ac0';
      if (rr < 44) return '#e8dcc4';
      return null;
    });
  }

  // terrazzo condominiale
  if (s.roof === 'terrazzo') {
    const par = 6, t = 0.12;
    const pav = s.roofColor ?? '#b8735a';
    drawPlane(bmp, ox, oy, [0, 0, H], [w, 0, 0], [0, d, 0], (a, b) => ((Math.floor(a * w * 4) + Math.floor(b * d * 4)) % 2 ? pav : sh(pav, -0.08)));
    const pc = { top: sh(s.wall, 0.25), left: sh(s.wall, 0.05), right: sh(s.wall, -0.22) };
    drawBox(bmp, ox, oy, 0, 0, H, w, t, par, pc);
    drawBox(bmp, ox, oy, 0, 0, H, t, d, par, pc);
    roofItems(bmp, ox, oy, s, r, H, w, d, 'terrazzo');
    drawBox(bmp, ox, oy, w - t, 0, H, t, d, par, pc);
    drawBox(bmp, ox, oy, 0, d - t, H, w, t, par, pc);
  } else if (s.roof === 'tegole') {
    roofItems(bmp, ox, oy, s, r, H, w, d, 'tegole');
  } else if (s.roof === 'piano') {
    drawPlane(bmp, ox, oy, [0, 0, H], [w, 0, 0], [0, d, 0], () => sh(s.wall, 0.18));
  }

  // balconi, panni e piante sulle facciate
  const faceDecor = (face, segs) => {
    segs.forEach((g, i) => {
      for (let fl = 1; fl < s.floors; fl++) {
        if (g.ground === 'loggia' && fl === s.floors - 1) continue;
        if (g.closed[fl] && !g.balcony[fl]) continue;
        const Z = fl * FLOOR + 6;
        if (g.balcony[fl]) balcony(bmp, ox, oy, face, i + 0.2, 0.6, Z, w, d, g.plant[fl], r);
        else if (s.laundry !== false && r.chance(s.laundryChance ?? 0.12)) laundryLine(bmp, ox, oy, face, i + 0.15, 0.7, fl * FLOOR + 5, w, d, r, 0.08);
        else if (g.plant[fl] && r.chance(0.5)) {
          const [px, py] = facePoint(face, i + 0.5, Z, w, d, 0.06);
          plantPot(bmp, ox + px, oy + py, r);
        }
      }
    });
  };
  faceDecor('left', segsL);
  faceDecor('right', segsR);

  // torre (Albergo Rosso) con orologio fermo
  if (s.tower) {
    const T = s.tower; const tw = T.w ?? 1.5, td = T.d ?? 1.5;
    const tx = T.x ?? (w - tw) / 2, ty = T.y ?? (d - td) / 2;
    const th = T.floors * FLOOR;
    const base = s.wall;
    drawPlane(bmp, ox, oy, [tx, ty + td, H - 4], [tw, 0, 0], [0, 0, th], (a, b) => {
      const u = a * tw * 32, v = b * th;
      const cu = u - (tw * 32) / 2, cv = v - th + 18;
      if (T.clock) {
        const rr = cu * cu + cv * cv;
        if (rr < 100) {
          const ang = Math.atan2(cu, cv); const dist = Math.sqrt(rr);
          const hand = (deg, len, th2) => { const A = (deg * Math.PI) / 180; const hx = Math.sin(A), hy = Math.cos(A); const proj2 = cu * hx + cv * hy; const perp = Math.abs(cu * hy - cv * hx); return proj2 > -0.5 && proj2 < len && perp < th2; };
          const [hh, mm] = T.clock.split(':').map(Number);
          if (hand(((hh % 12) + mm / 60) * 30, 5, 0.9) || hand(mm * 6, 8, 0.6)) return '#1a1418';
          if (dist > 8.5) return '#c8a040';
          if (Math.abs(dist - 7) < 0.6 && Math.round((ang / (2 * Math.PI)) * 12 * 4) % 4 === 0) return '#2a2a2a';
          return '#f4eedc';
        }
      }
      if (v > th - 4) return sh(base, 0.2);
      if (Math.abs(cu) < 4 && cv < -14 && cv > -34) return GLASS;
      return (Math.floor(v) % 3 === 0 || (Math.floor(u) + (Math.floor(v / 3) % 2) * 3) % 6 === 0) ? sh(base, 0.2) : base;
    });
    drawPlane(bmp, ox, oy, [tx + tw, ty + td, H - 4], [0, -td, 0], [0, 0, th], (a, b) => {
      const v = b * th;
      if (v > th - 4) return sh(base, -0.05);
      return (Math.floor(v) % 3 === 0) ? sh(base, -0.05) : sh(base, -0.24);
    });
    pyramid(bmp, ox, oy, tx - 0.1, ty - 0.1, H - 4 + th, tw + 0.2, td + 0.2, 22, roofC);
  }

  // campanile
  if (s.campanile) {
    const Hc = H;
    // cella campanaria: aperture ad arco con campana
    for (const face of ['left', 'right']) {
      const len = (face === 'left' ? w : d) * 32;
      const O = face === 'left' ? [0, d, Hc - 46] : [w, d, Hc - 46];
      const U = face === 'left' ? [w, 0, 0] : [0, -d, 0];
      drawPlane(bmp, ox, oy, O, U, [0, 0, 40], (a, b) => {
        const u = a * len, v = b * 40;
        const cu = u - len / 2;
        if (Math.abs(cu) < 7 && v > 4 && v < 26 || (cu * cu + (v - 26) * (v - 26) < 49 && v >= 26)) {
          // campana
          const bu = cu, bv = v - 14;
          if (Math.abs(bu) < 4 - bv / 6 && bv > -8 && bv < 8) return bv > 6 ? '#8a6020' : '#d4a030';
          return '#1c1620';
        }
        return null;
      });
    }
    pyramid(bmp, ox, oy, -0.12, -0.12, Hc, w + 0.24, d + 0.24, 34, s.roofColor ?? '#9a5838');
    if (s.cross) {
      const [px, py] = proj(w / 2, d / 2, Hc + 34);
      bmp.rect(ox + px, oy + py - 14, 1, 14, '#3a3030');
      bmp.rect(ox + px - 3, oy + py - 11, 7, 1, '#3a3030');
    }
  }

  // contorno scuro leggero per staccare dal fondo
  bmp.outline('#2a1e24', { diagonal: false });
  return { bmp, lights, ox, oy, height: H, top };
}

function facePoint(face, along, Z, w, d, out = 0) {
  if (face === 'left') return proj(along, d + out, Z);
  return proj(w + out, d - along, Z);
}

function balcony(bmp, ox, oy, face, at, len, Z, w, d, plant, r) {
  const dep = 0.2;
  const slab = '#cfc3a8', rail = '#3a3438';
  if (face === 'left') {
    drawBox(bmp, ox, oy, at, d, Z - 2, len, dep, 2, { top: slab, left: '#a89c84', right: '#8a8070' });
    drawPlane(bmp, ox, oy, [at, d + dep, Z], [len, 0, 0], [0, 0, 9], (a, b) => (b > 0.86 || Math.floor(a * len * 32) % 3 === 0 ? rail : null));
    drawPlane(bmp, ox, oy, [at + len, d + dep, Z], [0, -dep, 0], [0, 0, 9], (a, b) => (b > 0.86 || a < 0.2 ? rail : null));
  } else {
    drawBox(bmp, ox, oy, w, d - at - len, Z - 2, dep, len, 2, { top: slab, left: '#a89c84', right: '#8a8070' });
    drawPlane(bmp, ox, oy, [w, d - at, Z], [dep, 0, 0], [0, 0, 9], (a, b) => (b > 0.86 || a > 0.8 ? rail : null));
    drawPlane(bmp, ox, oy, [w + dep, d - at, Z], [0, -len, 0], [0, 0, 9], (a, b) => (b > 0.86 || Math.floor(a * len * 32) % 3 === 0 ? rail : null));
  }
  if (plant) {
    const [px, py] = facePoint(face, at + len * 0.8, Z + 9, w, d, dep * 0.5);
    plantPot(bmp, ox + px, oy + py, r, true);
  }
  if (r.chance(0.5)) {
    const [px, py] = facePoint(face, at + len * 0.3, Z + 9, w, d, dep);
    const cols = ['#e8e4dc', '#c84a4a', '#4a6ac8', '#e8c84a', '#f0a0b0'];
    for (let k = 0; k < 3; k++) bmp.rect(ox + px + k * 3 * (face === 'left' ? 1 : -1), oy + py, 2, 5, r.pick(cols));
  }
}

function laundryLine(bmp, ox, oy, face, at, len, Z, w, d, r, out) {
  const cols = ['#f4f0ea', '#e05a5a', '#5a7ae0', '#f0d050', '#80c080', '#f4a8c0', '#ffffff'];
  const [x0, y0] = facePoint(face, at, Z + 8, w, d, out);
  const [x1, y1] = facePoint(face, at + len, Z + 8, w, d, out);
  bmp.line(ox + x0, oy + y0, ox + x1, oy + y1, '#d8d4cc');
  const n = Math.floor(len * 32 / 4);
  for (let k = 1; k < n; k++) {
    if (!r.chance(0.7)) continue;
    const t = k / n; const px = ox + x0 + (x1 - x0) * t, py = oy + y0 + (y1 - y0) * t;
    const c = r.pick(cols); const hgt = r.int(3, 6);
    bmp.rect(px, py + 1, 3, hgt, c);
    bmp.rect(px, py + hgt, 3, 1, shade(c, -0.25));
  }
}

function plantPot(bmp, x, y, r, small = false) {
  bmp.rect(x - 1, y - 3, 3, 3, '#b8603a');
  const gr = ['#4a8a34', '#5ea040', '#3a7028'];
  const n = small ? 5 : 8;
  for (let k = 0; k < n; k++) bmp.rect(x - 2 + r.int(0, 4), y - 4 - r.int(0, small ? 3 : 5), 2, 2, r.pick(gr));
  if (r.chance(0.4)) bmp.set(x + r.int(-1, 1), y - 6, r.pick(['#e8507a', '#f4e060', '#ffffff']));
}

function pyramid(bmp, ox, oy, X, Y, Z, w, d, h, color) {
  const apex = [X + w / 2, Y + d / 2, Z + h];
  const P = (p) => { const [x, y] = proj(p[0], p[1], p[2]); return [x + ox, y + oy]; };
  const A = [X, Y, Z], B = [X + w, Y, Z], C = [X + w, Y + d, Z], D = [X, Y + d, Z];
  bmp.poly([P(A), P(B), P(apex)], shade(color, -0.1));
  bmp.poly([P(A), P(D), P(apex)], shade(color, -0.05));
  bmp.poly([P(D), P(C), P(apex)], color);
  bmp.poly([P(C), P(B), P(apex)], shade(color, -0.28));
  const [ax, ay] = P(apex), [cx, cy] = P(C);
  bmp.line(ax, ay, cx, cy, shade(color, 0.2));
}

function roofItems(bmp, ox, oy, s, r, H, w, d, kind) {
  const items = s.roofItems ?? {};
  const nAnt = items.antenne ?? r.int(1, Math.max(1, Math.round((w * d) / 6)));
  const nChim = items.comignoli ?? (kind === 'tegole' ? r.int(1, 3) : r.int(0, 1));
  const run = Math.min(w, d) / 2;
  const roofZ = (X, Y) => {
    if (kind === 'terrazzo') return H;
    const dist = Math.min(X, Y, w - X, d - Y);
    return H + Math.min(run, dist) * 22;
  };
  for (let k = 0; k < nChim; k++) {
    const X = 0.5 + r() * (w - 1), Y = 0.5 + r() * (d - 1);
    const Z = roofZ(X, Y) - 2;
    drawBox(bmp, ox, oy, X, Y, Z, 0.22, 0.22, 11, { top: '#5a3a30', left: '#c48a6a', right: '#9a6a52' });
    drawBox(bmp, ox, oy, X - 0.05, Y - 0.05, Z + 11, 0.32, 0.32, 3, { top: '#a85a3a', left: '#b8674a', right: '#8a4a34' });
  }
  if (kind === 'terrazzo') {
    if (items.cisterna ?? r.chance(0.6)) {
      const X = 0.3 + r() * Math.max(0.1, w - 1.2), Y = 0.3 + r() * Math.max(0.1, d - 1.2);
      drawBox(bmp, ox, oy, X, Y, H, 0.7, 0.7, 14, { top: '#d8d4cc', left: '#c4c0b8', right: '#9c9890' });
      const [px, py] = proj(X + 0.35, Y + 0.35, H + 14);
      bmp.ellipse(ox + px, oy + py, 6, 3, '#e8e4dc');
    }
    if (items.panni ?? r.chance(0.75)) {
      const X = 0.3 + r() * Math.max(0.1, w - 1.6), Y = 0.4 + r() * Math.max(0.1, d - 0.8);
      const [x0, y0] = proj(X, Y, H + 12), [x1, y1] = proj(X + 1.2, Y, H + 12);
      bmp.rect(ox + x0, oy + y0, 1, 12, '#6a6a6a'); bmp.rect(ox + x1, oy + y1, 1, 12, '#6a6a6a');
      laundryAt(bmp, ox + x0, oy + y0, ox + x1, oy + y1, r);
    }
    const nPl = items.piante ?? r.int(1, 3);
    for (let k = 0; k < nPl; k++) { const [px, py] = proj(0.2 + r() * (w - 0.4), d - 0.25, H); plantPot(bmp, ox + px, oy + py, r); }
  }
  for (let k = 0; k < nAnt; k++) {
    const X = 0.4 + r() * (w - 0.8), Y = 0.4 + r() * (d - 0.8);
    const [px, py] = proj(X, Y, roofZ(X, Y));
    const h = r.int(12, 20);
    bmp.vline(ox + px, oy + py - h, oy + py, '#3a3a40');
    bmp.hline(ox + px - 4, ox + px + 4, oy + py - h + 3, '#3a3a40');
    bmp.hline(ox + px - 3, ox + px + 3, oy + py - h + 6, '#3a3a40');
    bmp.hline(ox + px - 2, ox + px + 2, oy + py - h + 9, '#3a3a40');
  }
  if (items.parabola ?? r.chance(0.5)) {
    const X = 0.4 + r() * (w - 0.8), Y = d - 0.4;
    const [px, py] = proj(X, Y, roofZ(X, Y));
    bmp.ellipse(ox + px, oy + py - 6, 3, 4, '#e8e6e0');
    bmp.set(ox + px - 1, oy + py - 7, '#b0aea8');
    bmp.vline(ox + px, oy + py - 3, oy + py, '#6a6a6a');
  }
}

function laundryAt(bmp, x0, y0, x1, y1, r) {
  const cols = ['#f4f0ea', '#e05a5a', '#5a7ae0', '#f0d050', '#80c080', '#f4a8c0'];
  bmp.line(x0, y0, x1, y1, '#d8d4cc');
  const n = Math.max(2, Math.floor(Math.abs(x1 - x0) / 4));
  for (let k = 1; k < n; k++) {
    const t = k / n; const px = x0 + (x1 - x0) * t, py = y0 + (y1 - y0) * t;
    const c = r.pick(cols); const h = r.int(3, 6);
    bmp.rect(px, py + 1, 3, h, c);
  }
}

/** muri, muraglioni, staccionate e pareti interne */
export function drawWall(spec) {
  const { w, d, h } = spec;
  const wall = WALL_COLORS[spec.wall] ?? spec.wall ?? '#c8b08a';
  const M = 6;
  const W = Math.ceil((w + d) * 32) + M * 2, Hh = Math.ceil((w + d) * 16) + h + M * 2 + 4;
  const bmp = new Bitmap(W, Hh);
  const ox = Math.round(d * 32) + M, oy = h + M + 4;
  const lit = wall, dark = sh(wall, -0.24), top = sh(wall, 0.18);
  const tex = (base) => (a, b, x, y) => {
    const u = a * w * 32, v = b * h;
    if (spec.fence) return (Math.floor(u + v * 0) % 6 < 2 || v > h - 3 || Math.abs(v - h * 0.4) < 1) ? base : null;
    if (spec.interior) {
      if (v < 4) return sh(base, -0.35);
      if (v > h - 3) return sh(base, 0.15);
      return (Math.floor(u / 6) % 2 === 0 && Math.floor(v) % 9 === 0) ? sh(base, -0.06) : base;
    }
    // blocchi di tufo/travertino
    const row = Math.floor(v / 6), off = (row % 2) * 7;
    if (Math.floor(v) % 6 === 0 || (Math.floor(u + off) % 14 === 0)) return sh(base, -0.18);
    return ((Math.floor(u) * 7 + Math.floor(v) * 13) % 19 === 0) ? sh(base, 0.08) : base;
  };
  const texR = (base) => (a, b, x, y) => tex(base)(a * (d / Math.max(w, 0.001)), b, x, y);
  drawBox(bmp, ox, oy, 0, 0, 0, w, d, h, { top: spec.fence ? null : top, left: lit, right: dark }, { left: tex(lit), right: texR(dark) });
  if (spec.cap) drawBox(bmp, ox, oy, -0.04, -0.04, h, w + 0.08, d + 0.08, 3, { top: '#e8e0d0', left: '#d8d0c0', right: '#b0a898' });
  if (!spec.fence) bmp.outline('#2a1e24');
  return { bmp, lights: null, ox, oy, height: h };
}
