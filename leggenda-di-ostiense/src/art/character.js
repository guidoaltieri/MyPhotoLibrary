// Protagonista modulare e NPC: livelli sovrapposti (corpo, viso, occhi, naso, bocca,
// capelli, vestiti, scarpe, accessori, armatura del sogno) con le stesse animazioni
// in 8 direzioni (5 disegnate + 3 specchiate). Usato sia in Node sia nel browser.
import { Bitmap, shade, mix } from './raster.js';

export const FW = 32, FH = 56, FEET = 53;
export const DIRS = ['S', 'SE', 'E', 'NE', 'N'];
/** 8 direzioni di gioco -> [riga dello sheet, specchiata] */
export const DIR8 = { S: [0, false], SE: [1, false], E: [2, false], NE: [3, false], N: [4, false], SW: [1, true], W: [2, true], NW: [3, true] };
export const ANIMS = { idle: [0], walk: [1, 2, 3, 4], run: [5, 6, 7, 8], interact: [9] };
export const FRAMES_PER_DIR = 10;

export const SKIN = ['#f8e0cc', '#f2cdab', '#e9bb93', '#dcaa7b', '#c99566', '#b57d52', '#9b6742', '#815334', '#673f27', '#4f2f1d'];
export const HAIR = { nero: '#2a2020', castano_scuro: '#4a3020', castano: '#704628', biondo_scuro: '#a07840', biondo: '#dcbc6c', rosso: '#b8502a', grigio: '#9a9a9a', bianco: '#e4e4e0', blu: '#3a5ac8', rosa: '#e87aa8' };
export const EYES = { marrone: '#5a3a20', nocciola: '#8a6a30', verde: '#3a8a4a', azzurro: '#3a7ac8', grigio: '#6a7a8a', nero: '#201818' };

export const DEFAULT_PLAYER = {
  genere: 'uomo', altezza: 2, corporatura: 'media', pelle: 2, viso: 'ovale',
  occhi: { forma: 'tondi', dim: 'medi', colore: 'marrone' }, occhiali: 'nessuno',
  naso: 'medio', bocca: 'media', espressione: 'sorriso',
  capelli: { taglio: 'corti', colore: 'castano' }, barba: 'nessuna', baffi: false,
  sopra: { tipo: 'tshirt', colore: '#d8d0c0' }, sotto: { tipo: 'jeans', colore: '#3a5a8a' },
  scarpe: { tipo: 'sneakers', colore: '#e8e8e8' }, giacca: { tipo: 'giubbotto', colore: '#4a5a3a' },
  accessori: { zaino: true, borsa: false, cappello: 'nessuno' },
};

const BUILD = {
  magra: { sh: 8, waist: 7, hip: 7, leg: 2 },
  media: { sh: 10, waist: 8, hip: 8, leg: 3 },
  robusta: { sh: 12, waist: 11, hip: 10, leg: 3 },
  atletica: { sh: 12, waist: 8, hip: 8, leg: 3 },
  in_carne: { sh: 11, waist: 12, hip: 11, leg: 3 },
};

function pose(anim, f) {
  if (anim === 'walk') return { leg: [2, 0, -2, 0][f], bob: [0, -1, 0, -1][f], arm: [-2, 0, 2, 0][f], lean: 0 };
  if (anim === 'run') return { leg: [4, 1, -4, -1][f], bob: [0, -2, 0, -2][f], arm: [-3, -1, 3, 1][f], lean: 1 };
  if (anim === 'interact') return { leg: 0, bob: 0, arm: 0, lean: 0, reach: true };
  return { leg: 0, bob: 0, arm: 0, lean: 0 };
}

/**
 * Disegna un fotogramma. p = parametri del personaggio; dir in DIRS; frame in 0..9.
 * opts.dream: aggiunge il livello "armatura".
 */
export function drawCharacterFrame(p0, dir, frame, opts = {}) {
  const p = { ...DEFAULT_PLAYER, ...p0 };
  const b = new Bitmap(FW, FH);
  const anim = frame === 0 ? 'idle' : frame <= 4 ? 'walk' : frame <= 8 ? 'run' : 'interact';
  const fi = frame === 0 ? 0 : frame <= 4 ? frame - 1 : frame <= 8 ? frame - 5 : 0;
  const ps = pose(anim, fi);
  const dream = !!opts.dream;
  const child = p.eta === 'bambino';
  const elder = p.eta === 'anziano';
  const Ht = child ? 30 + (p.altezza ?? 1) : 40 + Math.round((p.altezza ?? 2) * 2);
  const headH = child ? 11 : 12;
  const B = BUILD[p.corporatura] ?? BUILD.media;
  const fem = p.genere === 'donna';
  const shW = child ? 7 : B.sh - (fem ? 1 : 0);
  const hipW = child ? 7 : B.hip + (fem ? 1 : 0);
  const waistW = child ? 7 : B.waist - (fem && p.corporatura !== 'in_carne' ? 1 : 0);
  const skin = typeof p.pelle === 'number' ? SKIN[p.pelle] : p.pelle;
  const skinD = shade(skin, -0.18);
  const hair = HAIR[p.capelli?.colore] ?? p.capelli?.colore ?? '#4a3020';
  const top = p.sopra?.colore ?? '#c8c0b0';
  const bot = p.sotto?.colore ?? '#3a5a8a';
  const shoe = p.scarpe?.colore ?? '#2a2a2a';
  const jk = p.giacca?.tipo && p.giacca.tipo !== 'nessuna' ? p.giacca : null;
  const cx = 16 + (dir === 'E' ? -1 : 0);
  const yFeet = FEET;
  const legLen = child ? 10 : Math.round((Ht - headH) * 0.47);
  const torsoLen = Ht - headH - legLen - 1;
  const bob = ps.bob;
  const hipY = yFeet - legLen + bob;
  const shY = hipY - torsoLen;
  const headTop = shY - 1 - headH;
  const front = dir === 'S' || dir === 'SE';
  const back = dir === 'N' || dir === 'NE';
  const side = dir === 'E';
  const q = dir === 'SE' || dir === 'NE';
  const bodyW = side ? Math.max(6, Math.round(shW * 0.62)) : q ? Math.round(shW * 0.85) : shW;
  const lit = (c, x, x0, x1) => (x >= x1 - 1 ? shade(c, -0.2) : x <= x0 ? shade(c, 0.1) : c);

  // ---------- zaino dietro (visto di fronte) ----------
  const drawBackpack = (inFront) => {
    if (!p.accessori?.zaino) return;
    const col = dream ? '#8a6a3a' : (p.accessori.zainoColore ?? '#3a4a6a');
    if (dream) {
      // scudo rotondo
      const scx = side ? cx - 5 : cx, scy = shY + 6;
      const r = side ? 5 : 6;
      if (inFront || side) {
        for (let y = -r; y <= r; y++) for (let x = -r; x <= r; x++) {
          const rx = side ? x * 1.8 : x;
          if (rx * rx + y * y <= r * r) b.set(scx + x, scy + y, rx * rx + y * y > (r - 1.4) ** 2 ? '#e8b830' : (x + y) % 3 === 0 ? '#a83a2a' : '#c84a32');
        }
        if (!side) { b.set(scx, scy, '#f4d860'); b.set(scx, scy - 1, '#f4d860'); b.set(scx - 1, scy, '#f4d860'); b.set(scx + 1, scy, '#f4d860'); b.set(scx, scy + 1, '#f4d860'); }
      } else {
        b.rect(cx - shW / 2 - 1, shY + 1, 1, 8, '#e8b830'); b.rect(cx + shW / 2, shY + 1, 1, 8, '#e8b830');
      }
      return;
    }
    if (inFront) {
      b.rect(cx - 4, shY + 1, 8, 10, col); b.rect(cx - 4, shY + 1, 8, 1, shade(col, 0.2));
      b.rect(cx - 3, shY + 6, 6, 3, shade(col, -0.15)); b.rect(cx + 3, shY + 1, 1, 10, shade(col, -0.25));
    } else if (side) {
      b.rect(cx - 6, shY + 1, 4, 10, col); b.rect(cx - 6, shY + 1, 1, 10, shade(col, 0.15));
    } else if (front) {
      // spallacci
      b.rect(cx - Math.floor(shW / 2) + 1, shY, 1, 6, shade(col, -0.1)); b.rect(cx + Math.floor(shW / 2) - 2, shY, 1, 6, shade(col, -0.1));
    }
  };
  if (side) drawBackpack(false);

  // ---------- gambe ----------
  const legW = child ? 2 : B.leg;
  const pant = p.sotto?.tipo;
  const legCol = (y) => {
    if (pant === 'gonna' && y < hipY + Math.round(legLen * 0.55)) return bot;
    if (pant === 'gonna') return skin;
    if (pant === 'pantaloncini' && y > hipY + legLen * 0.45) return skin;
    return bot;
  };
  const drawLeg = (x0, lenAdj, footDx, far) => {
    const L = legLen - bob + lenAdj;
    for (let j = 0; j < L; j++) {
      const y = hipY + j;
      const t = j / L; const dx = Math.round(footDx * t);
      let c = legCol(y); if (far) c = shade(c, -0.22);
      for (let k = 0; k < legW; k++) b.set(x0 + dx + k, y, k === legW - 1 ? shade(c, -0.15) : c);
    }
    // scarpa
    const fy = hipY + L;
    const sc = far ? shade(shoe, -0.2) : shoe;
    const fdx = Math.round(footDx);
    if (side) { b.rect(x0 + fdx - 1, fy - 1, legW + 3, 2, sc); b.set(x0 + fdx + legW + 1, fy - 1, shade(sc, 0.15)); }
    else b.rect(x0 + fdx - (front ? 0 : 0), fy - 1, legW + 1, 2, sc);
    if (p.scarpe?.tipo === 'sneakers' && !far) b.set(x0 + fdx, fy, '#f4f4f4');
    if (p.scarpe?.tipo === 'stivali') { b.rect(x0 + fdx, fy - 4, legW, 3, sc); }
  };
  if (side) {
    drawLeg(cx - 1, 0, -ps.leg, true);
    drawLeg(cx - 1, 0, ps.leg, false);
  } else {
    const gap = q ? 0 : 1;
    const lx = cx - legW - gap + (q ? (dir === 'SE' ? 0 : 0) : 0), rx = cx + gap - (q ? 1 : 0);
    const s = Math.sign(ps.leg);
    drawLeg(lx, s > 0 ? 1 : s < 0 ? -1 : 0, q ? ps.leg * 0.6 : 0, false);
    drawLeg(rx, s < 0 ? 1 : s > 0 ? -1 : 0, q ? -ps.leg * 0.6 : 0, false);
  }
  // gonna: trapezio
  if (pant === 'gonna') {
    const L = Math.round(legLen * 0.55);
    for (let j = 0; j < L; j++) { const hw = Math.round(hipW / 2 + j / 3); for (let x = -hw; x < hw; x++) b.set(cx + x + (side ? 0 : 0), hipY + j, x >= hw - 2 ? shade(bot, -0.18) : bot); }
  }

  // ---------- braccio lontano (laterale) ----------
  const sleeveLong = !['tshirt', 'polo', 'canottiera'].includes(p.sopra?.tipo) || !!jk;
  const armLen = torsoLen + 2;
  const sleeveCol = jk ? jk.colore : top;
  const drawArm = (ax, swing, far, reach = false) => {
    for (let j = 0; j < armLen; j++) {
      const t = j / armLen;
      const dx = reach ? Math.round(t * 5) : Math.round(swing * t);
      const dy = reach ? -Math.round(t * 3) : 0;
      const sl = sleeveLong ? j < armLen - 2 : j < 4;
      let c = sl ? sleeveCol : skin; if (far) c = shade(c, -0.25);
      b.set(ax + dx, shY + 1 + j + dy, c); b.set(ax + dx + 1, shY + 1 + j + dy, shade(c, -0.12));
    }
  };
  if (side) drawArm(cx - 1, -ps.arm, true);

  // ---------- busto ----------
  const torsoRows = torsoLen + 1;
  const topType = p.sopra?.tipo;
  for (let j = 0; j < torsoRows; j++) {
    const y = shY + j;
    const t = j / (torsoRows - 1);
    let w = t < 0.55 ? bodyW : Math.round(bodyW + ((side ? hipW * 0.65 : q ? hipW * 0.9 : hipW) - bodyW) * ((t - 0.55) / 0.45));
    if (p.corporatura === 'in_carne' && t > 0.4 && t < 0.95) w += side ? 2 : 1;
    if (p.corporatura === 'atletica' && t > 0.5) w = Math.round((side ? waistW * 0.7 : waistW));
    if (j === 0) w -= 2;
    const x0 = cx - Math.floor(w / 2) + (side && p.corporatura === 'in_carne' && t > 0.4 ? 1 : 0), x1 = x0 + w;
    for (let x = x0; x < x1; x++) {
      let c = top;
      if (topType === 'camicia' && !back && x === cx && j > 1 && j % 2 === 0) c = shade(top, -0.3);
      if (topType === 'maglione' && j % 3 === 0) c = shade(top, -0.08);
      if (topType === 'felpa' && front && j > torsoRows * 0.55 && Math.abs(x - cx) < 3) c = shade(top, -0.12);
      if (topType === 'blusa' && j < 3 && Math.abs(x - cx) < 2 && front) c = skin;
      if (jk) {
        const open = (front && !side) ? Math.abs(x - cx) <= (dir === 'SE' ? 0 : 1) && x >= cx - 1 && x <= cx + (dir === 'SE' ? 1 : 0) : false;
        if (!open) c = jk.colore;
        if (jk.tipo === 'gilet' && (x === x0 || x === x1 - 1)) c = top;
        if (dream) {
          // cotta di maglia e finiture dorate
          if (!open) c = (x + j) % 2 === 0 ? mix(jk.colore, '#c8ccd4', 0.55) : mix(jk.colore, '#6a7080', 0.5);
          if (j === 0 || (j === 1 && (x === x0 || x === x1 - 1))) c = '#e8b830';
        }
      } else if (dream && j === Math.round(torsoRows * 0.75)) c = '#c89830';
      b.set(x, y, lit(c, x, x0, x1));
    }
    // cintura
    if (j === torsoRows - 1 && !jk && pant !== 'gonna') for (let x = x0; x < x1; x++) b.set(x, y, dream ? (x === cx ? '#f4d860' : '#6a4a2a') : shade(bot, -0.35));
  }
  // collo
  b.rect(cx - 1, shY - 1, 3, 2, skinD);
  // borsa a tracolla
  if (p.accessori?.borsa) {
    const bc = dream ? '#a87a3a' : (p.accessori.borsaColore ?? '#8a3a3a');
    if (!back) for (let k = 0; k < torsoLen; k++) b.set(cx - Math.floor(bodyW / 2) + Math.round((k * bodyW) / torsoLen), shY + k, shade(bc, -0.2));
    b.rect(cx + Math.floor(bodyW / 2) - 1, hipY - 3, 4, 4, bc);
    if (dream) b.set(cx + Math.floor(bodyW / 2), hipY - 2, '#f4d860');
  }
  // grembiule (barista, fornaio)
  if (p.grembiule && !back) for (let j = Math.round(torsoLen * 0.4); j < torsoLen + 6; j++) for (let x = -3; x <= 3 - (side ? 3 : 0); x++) b.set(cx + x, shY + j, p.grembiule);
  // mazzo di chiavi (Guardiano del Lotto)
  if (p.chiavi && !back) { const kx = cx + Math.floor(bodyW / 2) - 1, ky = hipY; b.rect(kx, ky, 3, 1, '#c8a040'); for (let k = 0; k < 5; k++) b.set(kx - 1 + k, ky + 1 + (k % 2), '#e8c860'); b.set(kx + 1, ky + 3, '#a08030'); }

  // ---------- braccia ----------
  if (side) drawArm(cx, ps.arm, false, ps.reach);
  else if (q) {
    drawArm(cx - Math.floor(bodyW / 2) - 1, 0, dir === 'NE', false);
    drawArm(cx + Math.ceil(bodyW / 2) - 1, 0, dir === 'SE', ps.reach);
  } else {
    const L = armLen;
    for (const [ax, sgn] of [[cx - Math.floor(bodyW / 2) - 1, 1], [cx + Math.ceil(bodyW / 2) - 1, -1]]) {
      const len = L + (ps.arm * sgn > 0 ? -1 : ps.arm * sgn < 0 ? 0 : 0);
      for (let j = 0; j < len; j++) {
        const sl = sleeveLong ? j < len - 2 : j < 4;
        const c = sl ? sleeveCol : skin;
        const cc = dream && jk && sl ? ((j % 2) ? mix(jk.colore, '#c8ccd4', 0.5) : mix(jk.colore, '#6a7080', 0.5)) : c;
        b.set(ax, shY + 1 + j, sgn > 0 ? cc : shade(cc, -0.18));
        b.set(ax + (sgn > 0 ? 1 : 0), shY + 1 + j, j === 0 && dream && jk ? '#e8b830' : cc);
      }
      if (dream && jk) { b.set(ax, shY, '#e8b830'); b.set(ax + 1, shY, '#f4d860'); }
    }
    if (ps.reach && front) { b.rect(cx + Math.ceil(bodyW / 2), shY + 6, 3, 2, sleeveCol); b.rect(cx + Math.ceil(bodyW / 2) + 3, shY + 6, 2, 2, skin); }
  }
  // radiolina in mano
  if (p.radiolina && !back) { const rx = side ? cx + 3 : cx + Math.ceil(bodyW / 2) - 1; b.rect(rx, hipY - 2, 4, 3, '#8a2a2a'); b.set(rx + 1, hipY - 1, '#d8d8a0'); }
  if (p.bastone && !back) { const sx = cx + Math.ceil(bodyW / 2) + 1; b.vline(sx, hipY - 3, yFeet - 1, '#6a4a2a'); }

  if (back || dir === 'NE') drawBackpack(true);
  else if (front && !side) drawBackpack(false);

  // ---------- testa ----------
  const faceShape = p.viso ?? 'ovale';
  const hw0 = child ? 10 : { tonda: 10, ovale: 9, squadrata: 10, allungata: 8, cuore: 10 }[faceShape] ?? 9;
  const hwFor = (j) => {
    const t = j / (headH - 1);
    let w = hw0;
    if (faceShape === 'tonda' || child) w = Math.round(hw0 * Math.sqrt(1 - (2 * t - 1.05) ** 2 * 0.7));
    else if (faceShape === 'ovale') w = Math.round(hw0 * Math.sqrt(1 - (2 * t - 0.95) ** 2 * 0.55));
    else if (faceShape === 'squadrata') w = t < 0.1 ? hw0 - 2 : t > 0.9 ? hw0 - 2 : hw0;
    else if (faceShape === 'allungata') w = t < 0.12 ? hw0 - 2 : t > 0.85 ? hw0 - 3 : hw0;
    else if (faceShape === 'cuore') w = t < 0.12 ? hw0 - 2 : Math.round(hw0 - Math.max(0, t - 0.5) * 9);
    return Math.max(3, w);
  };
  const hcx = cx + (side ? 1 : dir === 'SE' ? 0 : 0) + (ps.lean ? 1 : 0);
  const sideW = (j) => Math.max(3, Math.round(hwFor(j) * (side ? 0.95 : 1)));
  const rows = [];
  for (let j = 0; j < headH; j++) {
    const w = side ? sideW(j) : hwFor(j);
    const x0 = hcx - Math.floor(w / 2), x1 = x0 + w;
    rows.push([x0, x1]);
    for (let x = x0; x < x1; x++) b.set(x, headTop + j, x >= x1 - 1 ? skinD : skin);
  }
  // orecchie
  const earY = headTop + Math.round(headH * 0.5);
  if (!side) { b.set(rows[6][0] - 1, earY, skinD); b.set(rows[6][1], earY, skinD); } else b.set(rows[6][0] + 2, earY, skinD);

  // ---------- viso ----------
  const eyeRow = headTop + Math.round(headH * 0.48);
  const eyeC = EYES[p.occhi?.colore] ?? '#5a3a20';
  const big = p.occhi?.dim === 'grandi', small = p.occhi?.dim === 'piccoli';
  const almond = p.occhi?.forma === 'a_mandorla' || p.occhi?.forma === 'allungati';
  const drawEye = (x) => {
    if (big) { b.set(x, eyeRow, '#ffffff'); b.set(x, eyeRow + 1, eyeC); b.set(x + 1, eyeRow, eyeC); b.set(x + 1, eyeRow + 1, '#1a1010'); }
    else if (small) b.set(x, eyeRow + 1, '#1a1010');
    else { b.set(x, eyeRow, almond ? skin : eyeC); b.set(x, eyeRow + 1, '#1a1010'); if (almond) b.set(x + 1, eyeRow + 1, eyeC); }
  };
  const brow = hair === '#e4e4e0' ? '#b0b0a8' : shade(hair, -0.1);
  if (!back) {
    if (front && dir === 'S') {
      const ex1 = hcx - 3, ex2 = hcx + 2 - (big ? 1 : 0);
      drawEye(ex1); drawEye(ex2);
      b.set(ex1, eyeRow - 1, brow); b.set(ex1 + 1, eyeRow - 1, brow); b.set(ex2, eyeRow - 1, brow); b.set(ex2 + 1, eyeRow - 1, brow);
      // naso
      const ny = eyeRow + 2;
      const naso = p.naso ?? 'medio';
      if (naso === 'piccolo') b.set(hcx, ny + 1, skinD);
      else if (naso === 'medio') { b.set(hcx, ny, skinD); b.set(hcx, ny + 1, skinD); }
      else if (naso === 'pronunciato' || naso === 'aquilino') { b.set(hcx, ny, skinD); b.set(hcx, ny + 1, skinD); b.set(hcx + 1, ny + 1, shade(skin, -0.3)); }
      else if (naso === 'patata') { b.set(hcx - 1, ny + 1, shade(skin, 0.1)); b.set(hcx, ny + 1, skinD); b.set(hcx + 1, ny + 1, skinD); }
      // bocca
      const my = eyeRow + 4 + (headH > 12 ? 1 : 0);
      const lip = fem ? '#b84a4a' : '#8a4a40';
      const bw = p.bocca === 'sottile' ? 2 : 3;
      const mx = hcx - 1;
      for (let k = 0; k < bw; k++) b.set(mx + k, my, lip);
      if (p.bocca === 'carnosa') b.set(mx + 1, my + 1, shade(lip, 0.15));
      if (p.espressione === 'sorriso') { b.set(mx - 1, my - 1, lip); b.set(mx + bw, my - 1, lip); }
      if (p.espressione === 'stanca') { b.set(ex1, eyeRow + 2, skinD); b.set(ex2 + 1, eyeRow + 2, skinD); }
      if (p.espressione === 'seria') { b.set(ex1 + 1, eyeRow - 1, shade(brow, -0.2)); b.set(ex2, eyeRow - 1, shade(brow, -0.2)); }
      // occhiali
      drawGlasses(b, p.occhiali, [ex1 - 1, ex2 - 1], eyeRow, false);
      if (p.occhialiFronte) { b.rect(hcx - 4, headTop + 2, 3, 2, '#3a3a3a'); b.rect(hcx + 1, headTop + 2, 3, 2, '#3a3a3a'); b.set(hcx - 3, headTop + 2, '#a8d8f0'); b.set(hcx + 2, headTop + 2, '#a8d8f0'); }
      // barba e baffi
      drawBeard(b, p, rows, headTop, headH, my, hair, 'S', hcx);
    } else if (dir === 'SE') {
      const ex1 = hcx - 1, ex2 = hcx + 3;
      drawEye(ex1); drawEye(ex2);
      b.set(ex1, eyeRow - 1, brow); b.set(ex1 + 1, eyeRow - 1, brow); b.set(ex2, eyeRow - 1, brow);
      const ny = eyeRow + 2;
      const nx = rows[6][1] - 1;
      b.set(nx, ny, skinD); b.set(nx, ny + 1, skinD);
      if (p.naso === 'pronunciato' || p.naso === 'aquilino' || p.naso === 'patata') b.set(nx + 1, ny + 1, skin);
      const my = eyeRow + 4 + (headH > 12 ? 1 : 0);
      const lip = fem ? '#b84a4a' : '#8a4a40';
      b.set(hcx + 1, my, lip); b.set(hcx + 2, my, lip); if (p.bocca !== 'sottile') b.set(hcx, my, lip);
      if (p.espressione === 'sorriso') b.set(hcx + 3, my - 1, lip);
      drawGlasses(b, p.occhiali, [ex1 - 1, ex2 - 1], eyeRow, true);
      if (p.occhialiFronte) { b.rect(hcx - 1, headTop + 2, 5, 2, '#3a3a3a'); }
      drawBeard(b, p, rows, headTop, headH, my, hair, 'SE', hcx);
    } else if (side) {
      const ex = rows[6][1] - 3;
      drawEye(ex);
      b.set(ex, eyeRow - 1, brow); b.set(ex + 1, eyeRow - 1, brow);
      const ny = eyeRow + 1;
      const nx = rows[6][1];
      b.set(nx, ny + 1, skin);
      if (p.naso !== 'piccolo') b.set(nx, ny + 2, skinD);
      if (p.naso === 'pronunciato' || p.naso === 'aquilino') { b.set(nx + 1, ny + 2, skinD); if (p.naso === 'aquilino') b.set(nx, ny, skin); }
      if (p.naso === 'patata') { b.set(nx, ny + 2, skin); b.set(nx + 1, ny + 2, skinD); }
      const my = eyeRow + 4 + (headH > 12 ? 1 : 0);
      b.set(rows[6][1] - 1, my, fem ? '#b84a4a' : '#8a4a40');
      if (p.occhiali && p.occhiali !== 'nessuno') { b.set(ex - 1, eyeRow, '#2a2a2a'); b.set(ex + 1, eyeRow, '#2a2a2a'); b.hline(rows[6][0] + 1, ex - 1, eyeRow, '#2a2a2a'); if (p.occhiali === 'da_sole') { b.set(ex, eyeRow, '#1a1a1a'); b.set(ex, eyeRow + 1, '#1a1a1a'); } }
      drawBeard(b, p, rows, headTop, headH, my, hair, 'E', hcx);
    }
  }

  // ---------- capelli ----------
  drawHair(b, p, rows, headTop, headH, hair, dir, hcx, shY, elder);

  // ---------- cappello ----------
  const hat = p.accessori?.cappello;
  if (hat && hat !== 'nessuno') {
    const hc = dream ? '#c8ccd4' : (p.accessori.cappelloColore ?? '#3a3a4a');
    const [x0, x1] = rows[1];
    if (hat === 'berretto') { for (let j = -2; j < 3; j++) b.hline(x0 - (j > 0 ? 1 : 0), x1 - 1 + (j > 0 ? 1 : 0), headTop + j, j === 2 ? shade(hc, -0.2) : hc); b.set(hcx, headTop - 3, hc); }
    else if (hat === 'coppola') { for (let j = -1; j < 3; j++) b.hline(x0 - 1, x1, headTop + j, j === 2 ? shade(hc, -0.3) : hc); if (!back) b.hline(side ? x1 - 1 : x0, side ? x1 + 2 : x1 - 1, headTop + 3, shade(hc, -0.3)); }
    else if (hat === 'cappellino') { for (let j = -2; j < 3; j++) b.hline(x0, x1 - 1, headTop + j, hc); if (!back) { if (side) b.hline(x1 - 1, x1 + 3, headTop + 2, shade(hc, -0.25)); else b.hline(x0 + 1, x1 - 2, headTop + 3, shade(hc, -0.25)); } }
    if (dream) b.hline(x0 - 1, x1, headTop + 2, '#e8b830');
  }

  // contorno selettivo
  b.outline(null, { darken: -0.62 });
  if (dir === 'E' || dir === 'SE' || dir === 'NE') return b;
  return b;
}

function drawGlasses(b, type, xs, y, three) {
  if (!type || type === 'nessuno') return;
  const fc = type === 'da_sole' ? '#1a1a1a' : '#2a2a30';
  for (const x of xs) {
    if (type === 'tondi') { b.set(x, y, fc); b.set(x + 2, y, fc); b.set(x + 1, y - 1, fc); b.set(x + 1, y + 2, fc); }
    else { b.hline(x, x + 2, y - 1, fc); b.set(x, y, fc); b.set(x + 2, y, fc); b.set(x, y + 1, fc); b.set(x + 2, y + 1, fc); }
    if (type === 'da_sole') { b.set(x + 1, y, '#1a1a1a'); b.set(x + 1, y + 1, '#1a1a1a'); }
  }
  if (!three) b.set(Math.round((xs[0] + xs[1]) / 2) + 1, y - 1, fc);
}

function drawBeard(b, p, rows, headTop, headH, my, hair, dir, hcx) {
  const bc = shade(hair, -0.05);
  if (p.baffi) { if (dir === 'E') b.set(rows[6][1] - 1, my - 1, bc); else for (let x = hcx - 2; x <= hcx + 1 + (dir === 'SE' ? 1 : 0); x++) b.set(x, my - 1, bc); }
  if (!p.barba || p.barba === 'nessuna') return;
  for (let j = Math.round(headH * 0.6); j < headH + (p.barba === 'lunga' ? 3 : 0); j++) {
    const [x0, x1] = rows[Math.min(j, headH - 1)];
    for (let x = x0; x < x1; x++) {
      if (dir === 'E' && x < x1 - 4) continue;
      if (p.barba === 'pizzetto' && Math.abs(x - hcx) > 1) continue;
      if (j === my - headTop && Math.abs(x - hcx) < 2 && dir !== 'E') continue;
      if (p.barba === 'corta' && (x + j) % 3 === 0) b.set(x, headTop + j, shade(bc, 0.1)); else b.set(x, headTop + j, bc);
    }
  }
}

function drawHair(b, p, rows, headTop, headH, hair, dir, hcx, shY, elder) {
  let cut = p.capelli?.taglio ?? 'corti';
  const hl = shade(hair, 0.22), hd = shade(hair, -0.22);
  const back = dir === 'N' || dir === 'NE';
  const side = dir === 'E';
  if (cut === 'calvo') { const [x0] = rows[2]; b.set(x0 + 2, headTop + 1, shade(b.get(x0 + 2, headTop + 2)[3] ? '#ffffff' : '#ffffff', 0)); if (back || side) for (let j = 6; j < 9; j++) { const [a, z] = rows[j]; for (let x = a; x < z; x++) if (!side || x < a + 3) b.set(x, headTop + j, hair); } return; }
  const fill = (x, y, edge) => b.set(x, y, edge ? hd : (x + y) % 5 === 0 ? hl : hair);
  // calotta
  const capRows = cut === 'stempiato' ? 0 : cut === 'rasati' ? 2 : 3;
  for (let j = -1; j < capRows; j++) {
    const [x0, x1] = rows[Math.max(0, j)];
    for (let x = x0 - (j > 0 ? 1 : 0); x < x1 + (j > 0 ? 1 : 0); x++) fill(x, headTop + j, x === x1);
  }
  if (cut === 'rasati') { for (let j = 0; j < 4; j++) { const [x0, x1] = rows[j]; for (let x = x0; x < x1; x++) if ((x + j) % 2 === 0) b.set(x, headTop + j, hair); } }
  // lati
  const sideLen = { corti: 6, medi: 9, lunghi: 16, raccolti: 6, ricci: 9, rasati: 4, stempiato: 7, coda: 6, caschetto: 11 }[cut] ?? 6;
  for (let j = 0; j < sideLen; j++) {
    const r = rows[Math.min(j, headH - 1)];
    const y = headTop + j;
    const extra = cut === 'ricci' ? ((j % 2) ? 2 : 1) : (cut === 'lunghi' || cut === 'caschetto') && j > 3 ? 1 : 0;
    if (back) {
      for (let x = r[0] - extra; x < r[1] + extra; x++) fill(x, y, x === r[1] + extra - 1);
    } else if (side) {
      for (let x = r[0] - extra; x < r[0] + 4 + (j < 3 ? 4 : 0); x++) fill(x, y, false);
    } else {
      b.set(r[0] - 1 - (extra > 1 ? 1 : 0), y, hair); fill(r[0], y, false);
      if (extra) b.set(r[0] - 1, y, hair);
      b.set(r[1] - 1, y, hd); b.set(r[1], y, hd);
      if (extra) b.set(r[1] + 1, y, hd);
      if (dir === 'SE' && j < 4) for (let x = r[0]; x < r[0] + 3; x++) fill(x, y, false);
    }
  }
  // frangia
  if (!back && cut !== 'stempiato' && cut !== 'rasati') {
    const fr = cut === 'caschetto' || cut === 'lunghi' ? 4 : cut === 'ricci' ? 3 : 2;
    for (let j = 0; j < fr; j++) { const [x0, x1] = rows[j]; for (let x = x0; x < x1; x++) if (side ? x < x1 - 2 + (j === 0 ? 2 : 0) : j < fr - 1 || (x + j) % 2 === 0) fill(x, headTop + j, false); }
  }
  if (cut === 'stempiato') {
    for (let j = 3; j < 8; j++) { const [x0, x1] = rows[j]; if (back) { for (let x = x0; x < x1; x++) fill(x, headTop + j, false); } else { b.set(x0, headTop + j, hair); b.set(x1 - 1, headTop + j, hd); } }
  }
  if (cut === 'lunghi' && (back || side)) { for (let j = headH; j < headH + 6; j++) { const w = side ? 3 : rows[headH - 1][1] - rows[headH - 1][0] + 2; const x0 = side ? rows[6][0] : rows[headH - 1][0] - 1; for (let x = x0; x < x0 + w; x++) fill(x, headTop + j, x === x0 + w - 1); } }
  if (cut === 'raccolti') { const bx = side ? rows[2][0] - 1 : hcx; for (let y = -3; y < 1; y++) for (let x = -2; x < 2; x++) if (x * x + (y + 1.5) ** 2 < 4.5) fill(bx + x, headTop + y, false); }
  if (cut === 'coda' && (back || side)) { const bx = side ? rows[4][0] - 2 : hcx - 1; for (let j = 3; j < 13; j++) { b.set(bx, headTop + j, hair); b.set(bx + 1, headTop + j, hd); } }
  if (elder && cut !== 'calvo') { /* i capelli grigi arrivano dal colore */ }
}

export function drawCharacterSheet(p, opts = {}) {
  const out = new Bitmap(FW * FRAMES_PER_DIR, FH * DIRS.length);
  DIRS.forEach((d, row) => {
    for (let f = 0; f < FRAMES_PER_DIR; f++) out.blit(drawCharacterFrame(p, d, f, opts), f * FW, row * FH);
  });
  return out;
}
