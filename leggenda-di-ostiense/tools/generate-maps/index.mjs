// npm run maps — costruisce le mappe (formato JSON compatibile Tiled/Phaser) dai file dati,
// più la pianta dall'alto di controllo (reference/plans) e la minimappa isometrica.
import { readFileSync, existsSync } from 'node:fs';
import { saveJSON, savePNG } from '../lib/png.mjs';
import { loadSpecs, BLOCKING, propKey } from '../lib/specs.mjs';
import { Bitmap, rng, shade } from '../../src/art/raster.js';
import { tileIndex, drawTile } from '../../src/art/tiles.js';

const tidx = tileIndex();
const TILE_COLOR = {};
for (const name of Object.keys(tidx)) { const t = drawTile(name, 0); const p = t.get(32, 16); TILE_COLOR[name] = `#${p.slice(0, 3).map((v) => v.toString(16).padStart(2, '0')).join('')}`; }
const tsMeta = JSON.parse(readFileSync('public/assets/tilesets/terreno.json', 'utf8'));
const propsMeta = JSON.parse(readFileSync('public/assets/props/meta.json', 'utf8'));
const prop = (o) => ({ name: o.id ?? '', type: o.type ?? '', x: 0, y: 0, width: 0, height: 0, rotation: 0, visible: true, id: ++oid, properties: [{ name: 'data', type: 'string', value: JSON.stringify(o) }] });
let oid = 0;

for (const spec of await loadSpecs()) {
  const W = spec.width, H = spec.height;
  const r = rng(spec.id);
  const ground = new Array(W * H).fill(0), roads = new Array(W * H).fill(0), coll = new Array(W * H).fill(0);
  const names = new Array(W * H).fill(null);
  const paint = (arr, rect, tile) => {
    const [x0, y0, w, h] = rect;
    for (let y = y0; y < y0 + h; y++) for (let x = x0; x < x0 + w; x++) if (x >= 0 && y >= 0 && x < W && y < H) {
      const vars = tidx[tile]; arr[y * W + x] = vars[r.int(0, vars.length - 1)]; names[y * W + x] = tile;
    }
  };
  for (const g of spec.ground) paint(ground, g.rect, g.tile);
  for (const g of spec.roads) paint(roads, g.rect, g.tile);
  const block = (x0, y0, w, d) => {
    for (let y = Math.floor(y0 + 0.001); y < Math.ceil(y0 + d - 0.001); y++) for (let x = Math.floor(x0 + 0.001); x < Math.ceil(x0 + w - 0.001); x++) if (x >= 0 && y >= 0 && x < W && y < H) coll[y * W + x] = 1;
  };
  for (const g of spec.ground) if (['acqua', 'vuoto'].includes(g.tile)) block(...g.rect);
  const bmeta = JSON.parse(readFileSync(`public/assets/buildings/${spec.id}/meta.json`, 'utf8'));
  const edifici = [];
  for (const b of [...spec.buildings, ...(spec.walls ?? [])]) {
    block(b.x, b.y, b.w, b.d);
    edifici.push(prop({ id: b.id, type: b.h ? 'muro' : 'edificio', ...bmeta[b.id], interior: !!b.interior, texture: `${spec.id}/${b.id}` }));
  }
  const oggetti = [];
  const addProp = (p, household) => {
    const [type, x, y, seed, orient] = p;
    const key = propKey(type, seed);
    const m = propsMeta[key];
    if (!m) throw new Error('prop mancante ' + key);
    const blocking = BLOCKING.has(type);
    if (blocking && !household) block(x, y, m.fw, m.fd);
    oggetti.push(prop({ id: `${type}_${x}_${y}`, type, key, x, y, fw: m.fw, fd: m.fd, blocking, household: household ?? null }));
  };
  for (const p of spec.props) addProp(p);
  for (const [hh, list] of Object.entries(spec.householdProps ?? {})) for (const p of list) addProp(p, hh);
  // bordo della mappa
  for (let x = 0; x < W; x++) { coll[x] = coll[x] || 0; }
  const objLayer = (name, objects) => ({ type: 'objectgroup', name, objects, opacity: 1, visible: true, x: 0, y: 0, id: ++oid, draworder: 'topdown' });
  const tl = (name, data, visible = true) => ({ type: 'tilelayer', name, data, width: W, height: H, opacity: 1, visible, x: 0, y: 0, id: ++oid });
  const map = {
    type: 'map', version: '1.10', tiledversion: '1.10.2', orientation: 'isometric', renderorder: 'right-down',
    width: W, height: H, tilewidth: 64, tileheight: 32, infinite: false, nextlayerid: 100, nextobjectid: oid + 100,
    properties: [{ name: 'data', type: 'string', value: JSON.stringify({ id: spec.id, realm: spec.realm, mode: spec.mode, music: spec.music, interior: !!spec.interior, spawns: spec.spawns, zones: spec.zones, pigeons: spec.pigeons ?? [], banners: spec.banners ?? [] }) }],
    tilesets: [{ firstgid: 1, name: 'terreno', image: '../tilesets/terreno.png', imagewidth: tsMeta.columns * 64, imageheight: Math.ceil(tsMeta.count / tsMeta.columns) * 32, tilewidth: 64, tileheight: 32, tilecount: tsMeta.count, columns: tsMeta.columns, margin: 0, spacing: 0 }],
    layers: [
      tl('terreno', ground), tl('strade', roads), tl('collisione', coll.map((v) => (v ? 1 : 0)), false),
      objLayer('edifici', edifici), objLayer('oggetti', oggetti),
      objLayer('npc', spec.npcs.map((n) => prop({ ...n, type: 'npc' }))),
      objLayer('interazioni', spec.interactions.map((i) => prop({ w: 1, h: 1, ...i, type: 'interazione' }))),
      objLayer('uscite', spec.exits.map((e) => prop({ ...e, type: 'uscita' }))),
      objLayer('trigger', spec.triggers.map((t) => prop({ ...t, type: 'trigger' }))),
    ],
  };
  saveJSON(`public/assets/maps/${spec.id}.json`, map);

  // pianta dall'alto di controllo: 8 px per tile
  const S = 8;
  const plan = new Bitmap(W * S, H * S);
  for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
    const nm = names[y * W + x];
    plan.rect(x * S, y * S, S, S, TILE_COLOR[nm] ?? '#000');
    if (coll[y * W + x]) plan.rect(x * S + 1, y * S + 1, S - 2, S - 2, '#00000060');
  }
  for (const b of spec.buildings) plan.rect(b.x * S, b.y * S, b.w * S, b.d * S, '#8a3a3aa0');
  for (const n of spec.npcs) plan.rect(n.x * S + 2, n.y * S + 2, 4, 4, '#3a6ae8');
  for (const i of spec.interactions) plan.rect(i.x * S + 2, i.y * S + 2, (i.w ?? 1) * S - 4, 4, '#f4d040');
  for (const e of spec.exits) plan.rect(e.rect[0] * S, e.rect[1] * S, e.rect[2] * S, e.rect[3] * S, '#e83a3a80');
  savePNG(`reference/plans/${spec.id}.png`, plan);

  // minimappa isometrica (2 px per mezzo tile) per la schermata Mappa
  const m = 4; // 1 tile = 8x4 px
  const mini = new Bitmap((W + H) * m, (W + H) * (m / 2) + 4);
  const ox = H * m;
  for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
    const nm = coll[y * W + x] ? null : (roads[y * W + x] ? names[y * W + x] : names[y * W + x]);
    const sx = ox + (x - y) * m, sy = (x + y) * (m / 2);
    const col = coll[y * W + x] ? '#8a5a4a' : TILE_COLOR[nm] ?? '#222';
    mini.diamond(sx - m, sy, m * 2, m, col);
  }
  for (const b of spec.buildings) {
    for (let y = b.y; y < b.y + b.d; y++) for (let x = b.x; x < b.x + b.w; x++) { const sx = ox + (x - y) * m, sy = (x + y) * (m / 2); mini.diamond(sx - m, sy, m * 2, m, shade('#c86a4a', ((x + y) % 2) * 0.05)); }
  }
  savePNG(`public/assets/maps/${spec.id}_mini.png`, mini);
  console.log('[maps]', spec.id, `${W}x${H}`, edifici.length, 'edifici,', oggetti.length, 'oggetti,', spec.npcs.length, 'npc');
}
