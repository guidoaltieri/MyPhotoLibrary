// Ritratti 48x48 per i dialoghi, dagli stessi parametri del personaggio.
import { Bitmap, shade } from './raster.js';
import { SKIN, HAIR, EYES, DEFAULT_PLAYER } from './character.js';

export const PW = 48, PH = 48;

export function drawPortrait(p0, opts = {}) {
  const p = { ...DEFAULT_PLAYER, ...p0 };
  const b = new Bitmap(PW, PH);
  const bg = opts.bg ?? '#3a2e4a';
  for (let y = 0; y < PH; y++) for (let x = 0; x < PW; x++) b.set(x, y, shade(bg, (y / PH) * -0.3 + ((x + y) % 7 === 0 ? 0.04 : 0)));
  const skin = typeof p.pelle === 'number' ? SKIN[p.pelle] : p.pelle;
  const skinD = shade(skin, -0.18), skinL = shade(skin, 0.12);
  const hair = HAIR[p.capelli?.colore] ?? p.capelli?.colore ?? '#4a3020';
  const hd = shade(hair, -0.25), hl = shade(hair, 0.25);
  const fem = p.genere === 'donna';
  const child = p.eta === 'bambino';
  const cut = p.capelli?.taglio ?? 'corti';
  const cx = 24;
  // spalle e vestiti
  const top = p.giacca?.tipo && p.giacca.tipo !== 'nessuna' ? p.giacca.colore : p.sopra?.colore ?? '#888';
  const shW = { magra: 15, media: 17, robusta: 20, atletica: 20, in_carne: 20 }[p.corporatura] ?? 17;
  for (let y = 38; y < 48; y++) { const w = shW + Math.min(3, y - 38); for (let x = cx - w; x < cx + w; x++) b.set(x, y, x > cx + w - 4 ? shade(top, -0.2) : top); }
  if (p.giacca?.tipo && p.giacca.tipo !== 'nessuna') for (let y = 38; y < 48; y++) for (let x = cx - 3; x <= cx + 3; x++) if (Math.abs(x - cx) < (y - 36) / 2) b.set(x, y, p.sopra?.colore ?? '#ccc');
  if (opts.dream && p.giacca?.tipo && p.giacca.tipo !== 'nessuna') { for (let y = 38; y < 48; y++) for (let x = cx - shW - 3; x < cx + shW + 3; x++) if (b.get(x, y)[0] && (x + y) % 2 === 0 && Math.abs(x - cx) > 3) b.set(x, y, '#b8bcc4'); b.hline(cx - shW, cx + shW, 38, '#e8b830'); }
  if (p.grembiule) for (let y = 40; y < 48; y++) for (let x = cx - 7; x < cx + 7; x++) b.set(x, y, p.grembiule);
  // collo
  b.rect(cx - 4, 32, 9, 7, skinD);
  // testa
  const face = p.viso ?? 'ovale';
  const hw = child ? 11 : { tonda: 11, ovale: 10, squadrata: 11, allungata: 9, cuore: 11 }[face];
  const top0 = child ? 12 : 8, hh = child ? 24 : 27;
  const rowW = (j) => {
    const t = j / hh;
    if (face === 'squadrata') return t < 0.08 ? hw - 2 : t > 0.88 ? hw - 3 : hw;
    if (face === 'cuore') return t < 0.1 ? hw - 2 : Math.round(hw - Math.max(0, t - 0.45) * 13);
    if (face === 'allungata') return Math.round(hw * Math.sqrt(1 - (2 * t - 1) ** 2 * 0.6));
    return Math.round(hw * Math.sqrt(1 - (2 * t - 1) ** 2 * (face === 'tonda' ? 0.75 : 0.62)));
  };
  for (let j = 0; j < hh; j++) { const w = rowW(j); for (let x = cx - w; x < cx + w; x++) b.set(x, top0 + j, x > cx + w - 3 ? skinD : x < cx - w + 2 ? skinL : skin); }
  // orecchie
  const ey = top0 + Math.round(hh * 0.45);
  b.rect(cx - rowW(12) - 2, ey, 2, 5, skinD); b.rect(cx + rowW(12), ey, 2, 5, skinD);
  // occhi
  const eyeC = EYES[p.occhi?.colore] ?? '#5a3a20';
  const big = p.occhi?.dim === 'grandi', small = p.occhi?.dim === 'piccoli';
  const almond = p.occhi?.forma !== 'tondi';
  for (const ex of [cx - 6, cx + 3]) {
    const ew = big ? 4 : small ? 2 : 3, eh = big ? 3 : 2;
    b.rect(ex, ey, ew, eh, '#f4f0ec');
    b.rect(ex + (ew > 2 ? 1 : 0), ey, Math.min(2, ew), eh, eyeC);
    b.set(ex + (ew > 2 ? 1 : 0), ey, '#ffffff');
    b.hline(ex - (almond ? 1 : 0), ex + ew - 1 + (almond ? 1 : 0), ey - 1, '#2a1a1a');
    // sopracciglia
    const br = hair === '#e4e4e0' ? '#b8b8b0' : hd;
    const ser = p.espressione === 'seria';
    b.hline(ex - 1, ex + ew, ey - 3 - (ser ? 0 : 1), br);
    if (ser) b.set(ex === cx - 6 ? ex + ew : ex - 1, ey - 2, br);
    if (p.espressione === 'stanca') b.hline(ex, ex + ew - 1, ey + eh + 1, skinD);
  }
  // naso
  const ny = ey + 4, naso = p.naso ?? 'medio';
  if (naso === 'piccolo') { b.set(cx, ny + 3, skinD); b.set(cx - 1, ny + 3, skinD); }
  else if (naso === 'medio') { b.vline(cx + 1, ny, ny + 3, skinD); b.hline(cx - 1, cx + 1, ny + 4, skinD); }
  else if (naso === 'pronunciato') { b.vline(cx + 1, ny - 1, ny + 4, skinD); b.hline(cx - 2, cx + 2, ny + 5, skinD); b.set(cx + 2, ny + 4, skinD); }
  else if (naso === 'aquilino') { b.vline(cx + 1, ny - 1, ny + 4, skinD); b.set(cx + 2, ny + 1, skinD); b.hline(cx - 1, cx + 2, ny + 5, skinD); }
  else if (naso === 'patata') { b.ellipse(cx, ny + 4, 3, 2, skinL); b.hline(cx - 2, cx + 2, ny + 5, skinD); }
  // bocca
  const my = ny + 8;
  const lip = fem ? '#b84a50' : '#9a5048';
  const mw = p.bocca === 'sottile' ? 3 : p.bocca === 'carnosa' ? 5 : 4;
  b.hline(cx - mw + 1, cx + mw - 1, my, shade(lip, -0.3));
  if (p.bocca !== 'sottile') b.hline(cx - mw + 2, cx + mw - 2, my + 1, lip);
  if (p.bocca === 'carnosa') b.hline(cx - mw + 2, cx + mw - 2, my + 2, shade(lip, 0.15));
  if (p.espressione === 'sorriso') { b.set(cx - mw, my - 1, shade(lip, -0.3)); b.set(cx + mw, my - 1, shade(lip, -0.3)); }
  if (p.espressione === 'stanca') { b.set(cx - mw, my + 1, shade(lip, -0.3)); b.set(cx + mw, my + 1, shade(lip, -0.3)); }
  // barba
  if (p.baffi) { b.hline(cx - mw, cx + mw, my - 2, hair); b.hline(cx - mw + 1, cx + mw - 1, my - 1, hair); }
  if (p.barba && p.barba !== 'nessuna') {
    for (let j = Math.round(hh * 0.58); j < hh + (p.barba === 'lunga' ? 6 : 0); j++) {
      const w = j < hh ? rowW(j) : Math.max(2, rowW(hh - 1) - (j - hh) * 2);
      for (let x = cx - w; x < cx + w; x++) {
        if (p.barba === 'pizzetto' && (Math.abs(x - cx) > 3 || j < hh * 0.8)) continue;
        const y = top0 + j; if (Math.abs(y - my) <= 1 && Math.abs(x - cx) < mw) continue;
        b.set(x, y, p.barba === 'corta' && (x + y) % 2 ? shade(hair, 0.1) : hair);
      }
    }
  }
  // capelli
  if (cut !== 'calvo') {
    const fill = (x, y) => b.set(x, y, (x * 3 + y * 5) % 11 === 0 ? hl : (x > cx + 6 ? hd : hair));
    const capH = cut === 'stempiato' ? 0 : cut === 'rasati' ? 4 : 7;
    for (let j = -3; j < capH; j++) { const w = rowW(Math.max(0, j)) + (j > 0 ? 1 : 0) - (j < 0 ? -j * 2 : 0); for (let x = cx - w; x < cx + w; x++) fill(x, top0 + j); }
    const sideL = { corti: 12, medi: 18, lunghi: 34, raccolti: 12, ricci: 18, rasati: 6, stempiato: 14, coda: 12, caschetto: 24 }[cut] ?? 12;
    for (let j = 0; j < sideL; j++) {
      const w = rowW(Math.min(j, hh - 1));
      const ext = cut === 'ricci' ? 3 + (j % 3 === 0 ? 1 : 0) : cut === 'lunghi' || cut === 'caschetto' ? 3 : 1;
      const inner = cut === 'stempiato' && j < 4 ? 0 : 2;
      for (let x = cx - w - ext; x < cx - w + inner; x++) fill(x, top0 + j);
      for (let x = cx + w - inner; x < cx + w + ext; x++) fill(x, top0 + j);
    }
    if (cut !== 'stempiato' && cut !== 'rasati') {
      const fr = cut === 'caschetto' ? 9 : cut === 'ricci' ? 8 : 7;
      for (let x = cx - rowW(5); x < cx + rowW(5); x++) { const len = fr - ((x * 7) % 3) - (x > cx ? 1 : 0); for (let j = 0; j < len; j++) fill(x, top0 + j); }
    }
    if (cut === 'raccolti') b.ellipse(cx, top0 - 4, 6, 4, hair);
    if (cut === 'ricci') for (let k = 0; k < 14; k++) b.ellipse(cx - 12 + ((k * 7) % 24), top0 - 2 + ((k * 5) % 6), 2, 2, k % 2 ? hl : hair);
  } else b.set(cx - 4, top0 + 2, shade(skin, 0.3));
  // occhiali
  const g = p.occhiali;
  if (g && g !== 'nessuno') {
    const fc = '#2a2a30';
    for (const ex of [cx - 7, cx + 2]) {
      if (g === 'tondi') { b.ellipse(ex + 2.5, ey + 1, 3.5, 3, null); for (let a = 0; a < 40; a++) b.set(Math.round(ex + 2.5 + Math.cos(a / 6.37) * 3.5), Math.round(ey + 1 + Math.sin(a / 6.37) * 3), fc); }
      else { b.hline(ex, ex + 5, ey - 2, fc); b.hline(ex, ex + 5, ey + 3, fc); b.vline(ex, ey - 2, ey + 3, fc); b.vline(ex + 5, ey - 2, ey + 3, fc); }
      if (g === 'da_sole') b.rect(ex + 1, ey - 1, 4, 4, '#1a1a22');
    }
    b.hline(cx - 2, cx + 1, ey - 1, fc);
  }
  if (p.occhialiFronte) { b.rect(cx - 8, top0 + 1, 6, 3, '#2a2a30'); b.rect(cx + 2, top0 + 1, 6, 3, '#2a2a30'); b.rect(cx - 7, top0 + 2, 4, 1, '#a8d8f0'); b.rect(cx + 3, top0 + 2, 4, 1, '#a8d8f0'); }
  // cappello
  const hat = p.accessori?.cappello;
  if (hat && hat !== 'nessuno') {
    const hc = opts.dream ? '#c8ccd4' : (p.accessori.cappelloColore ?? '#3a3a4a');
    for (let j = -5; j < 5; j++) { const w = rowW(Math.max(0, j)) + 2; b.hline(cx - w, cx + w, top0 + j, j === 4 ? shade(hc, -0.3) : hc); }
    if (hat !== 'berretto') b.hline(cx - hw - 2, cx + hw + (hat === 'cappellino' ? 6 : 2), top0 + 5, shade(hc, -0.3));
    if (opts.dream) b.hline(cx - hw, cx + hw, top0 + 3, '#e8b830');
  }
  // cornice interna
  for (let x = 0; x < PW; x++) { b.set(x, 0, '#1a1420'); b.set(x, PH - 1, '#1a1420'); }
  for (let y = 0; y < PH; y++) { b.set(0, y, '#1a1420'); b.set(PW - 1, y, '#1a1420'); }
  return b;
}
