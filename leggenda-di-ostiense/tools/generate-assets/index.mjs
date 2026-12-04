// npm run assets — rigenera tutta la grafica del gioco in pixel art.
import { mkdirSync, readFileSync, rmSync } from 'node:fs';
import { savePNG, saveJSON } from '../lib/png.mjs';
import { loadSpecs, propKey } from '../lib/specs.mjs';
import { Bitmap, sheet } from '../../src/art/raster.js';
import { drawTileset, tileIndex } from '../../src/art/tiles.js';
import { drawBuilding, drawWall } from '../../src/art/building.js';
import { PROPS } from '../../src/art/props.js';
import { drawCharacterSheet, FW, FH } from '../../src/art/character.js';
import { drawPortrait } from '../../src/art/portrait.js';
import { drawIcon } from '../../src/art/icons.js';
import { drawFrame, drawCursor, drawParticle, drawAnimal } from '../../src/art/ui.js';
import { generateFonts } from './font.mjs';

const A = 'public/assets';
const t0 = Date.now();
const log = (...a) => console.log(`[assets ${((Date.now() - t0) / 1000).toFixed(1)}s]`, ...a);

// font
generateFonts(); log('font');

// tileset
const ts = drawTileset();
savePNG(`${A}/tilesets/terreno.png`, ts.bmp);
saveJSON(`${A}/tilesets/terreno.json`, { tileWidth: 64, tileHeight: 32, columns: ts.cols, count: ts.count, index: tileIndex() }, true);
log('tileset', ts.count, 'tile');

// edifici, muri e oggetti per ogni mappa
const specs = await loadSpecs();
const propsMeta = {};
const needProps = new Map();
for (const spec of specs) {
  const dir = `${A}/buildings/${spec.id}`;
  rmSync(dir, { recursive: true, force: true });
  mkdirSync(dir, { recursive: true });
  const meta = {};
  for (const b of spec.buildings) {
    const r = drawBuilding(b);
    savePNG(`${dir}/${b.id}.png`, r.bmp);
    let hasLights = false;
    for (let i = 3; i < r.lights.data.length; i += 4) if (r.lights.data[i]) { hasLights = true; break; }
    if (hasLights) savePNG(`${dir}/${b.id}_lights.png`, r.lights);
    meta[b.id] = { ox: r.ox, oy: r.oy, w: b.w, d: b.d, x: b.x, y: b.y, height: r.height, lights: hasLights, iw: r.bmp.w, ih: r.bmp.h };
  }
  for (const w of spec.walls ?? []) {
    const r = drawWall(w);
    savePNG(`${dir}/${w.id}.png`, r.bmp);
    meta[w.id] = { ox: r.ox, oy: r.oy, w: w.w, d: w.d, x: w.x, y: w.y, height: r.height, lights: false, iw: r.bmp.w, ih: r.bmp.h, wall: true };
  }
  saveJSON(`${dir}/meta.json`, meta, true);
  log(spec.id, Object.keys(meta).length, 'edifici e muri');
  const allProps = [...spec.props, ...Object.values(spec.householdProps ?? {}).flat()];
  for (const [type, , , seed] of allProps) needProps.set(propKey(type, seed), [type, seed]);
}
for (const extra of [['occhiali'], ['pallone'], ['chiavi'], ['radiolina'], ['pacco'], ['stendardo', '1'], ['stendardo', '2'], ['stendardo', '3'], ['cancello_aperto'], ['sacchi']]) needProps.set(propKey(extra[0], extra[1]), extra);
for (const [key, [type, seed]] of needProps) {
  const r = PROPS[type](seed);
  const strip = sheet(r.frames, r.frames.length);
  savePNG(`${A}/props/${key}.png`, strip);
  propsMeta[key] = { ox: r.ox, oy: r.oy, fw: r.fw, fd: r.fd, frames: r.frames.length, w: r.frames[0].w, h: r.frames[0].h, flat: !!r.flat, glow: !!r.glow };
  if (r.glow) savePNG(`${A}/props/${key}_glow.png`, r.glow);
}
saveJSON(`${A}/props/meta.json`, propsMeta, true);
log('props', needProps.size);

// personaggi (NPC) e ritratti
const chars = JSON.parse(readFileSync('public/data/characters.json', 'utf8'));
for (const [id, c] of Object.entries(chars)) {
  if (!c.look) continue;
  savePNG(`${A}/characters/${id}.png`, drawCharacterSheet(c.look, { dream: false }));
  savePNG(`${A}/portraits/${id}.png`, drawPortrait(c.look, { bg: c.bg ?? '#3a2e4a' }));
}
saveJSON(`${A}/characters/meta.json`, { frameWidth: FW, frameHeight: FH }, true);
log('personaggi');

// icone oggetti
const items = JSON.parse(readFileSync('public/data/items.json', 'utf8'));
for (const [id, it] of Object.entries(items)) savePNG(`${A}/items/${id}.png`, drawIcon(it.icon ?? id, !!it.legendary));
log('icone', Object.keys(items).length);

// interfaccia
for (const k of ['gold', 'grey', 'paper', 'parchment', 'slot', 'slot_gold']) savePNG(`${A}/ui/frame_${k}.png`, drawFrame(k));
const up2 = (b) => { const o = new Bitmap(b.w * 2, b.h * 2); for (let y = 0; y < o.h; y++) for (let x = 0; x < o.w; x++) { const p = b.get(x >> 1, y >> 1); if (p[3]) o.set(x, y, p); } return o; };
for (const k of ['default', 'eye', 'hand', 'talk', 'exit', 'use']) savePNG(`${A}/ui/cursor_${k}.png`, up2(drawCursor(k)));
for (const k of ['dust', 'spark', 'petal', 'leaf', 'pixel', 'ray', 'shadow', 'vignette']) savePNG(`${A}/ui/fx_${k}.png`, drawParticle(k));
for (const k of ['gatto', 'piccione', 'rondone']) savePNG(`${A}/characters/animale_${k}.png`, sheet(drawAnimal(k), 4));
log('interfaccia');
