// Partita automatica del capitolo 1: attraversa la catena principale, le missioni secondarie e
// le sottoquest della situazione familiare chiamando direttamente le interazioni (il movimento è
// verificato a parte con l'analisi di raggiungibilità della mappa).
// Uso: npm run dev, poi: node tools/verify/playthrough.mjs [casa] [cartella-screenshot]
import { createRequire } from 'module';
import fs from 'fs';
const require = createRequire(import.meta.url);
const { chromium } = require('playwright');

const casa = process.argv[2] ?? 'figli,compagno';
const out = process.argv[3] ?? 'reference/screenshots/playthrough';
const base = process.env.URL ?? 'http://localhost:5173/';
fs.mkdirSync(out, { recursive: true });
const browser = await chromium.launch({ args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'] });
const page = await browser.newPage({ viewport: { width: 1280, height: 720 } });
const errors = [];
page.on('console', (m) => { const t = m.text(); if ((m.type() === 'error' || m.type() === 'warning') && !t.includes('GL Driver')) errors.push(t); });
page.on('pageerror', (e) => errors.push('[pageerror] ' + e.message));
const wait = (ms) => page.waitForTimeout(ms);
let shotN = 0;
const shot = async (n) => page.screenshot({ path: `${out}/${String(++shotN).padStart(2, '0')}_${n}.png` });

await page.addInitScript(() => { localStorage.clear(); window.__auto = { delay: 15, log: [], prefer: [] }; });
await page.goto(`${base}?dev=map&casa=${casa}`);

// attende che la mappa sia pronta e nessun dialogo/duello/minigioco sia in corso
async function idle(mapId) {
  try { await idle0(mapId); } catch (e) {
    await shot('BLOCCO');
    console.log('BLOCCO', await page.evaluate(() => { const g = window.__game, m = g.scene.getScene('Map'); return { scene: g.scene.getScenes(true).map((s) => s.scene.key), map: m?.mapId, locked: m?.locked, busy: window.__dbg.DialogueManager.busy, log: window.__auto.log.slice(-6) }; }));
    console.log(errors.join('\n'));
    throw e;
  }
}
async function idle0(mapId) {
  await page.waitForFunction((mapId) => {
    const g = window.__game; const m = g.scene.getScene('Map');
    if (!m || !g.scene.isActive('Map') || !m.player) return false;
    if (mapId && m.mapId !== mapId) return false;
    if (g.scene.isActive('Duel') || g.scene.isActive('Stendere') || g.scene.isActive('Loading')) return false;
    return !window.__dbg.DialogueManager.busy && !m.locked;
  }, mapId, { timeout: 60000, polling: 100 });
  await wait(150);
}
async function act(kind, id, prefer = []) {
  await page.evaluate(async ({ kind, id, prefer }) => {
    window.__auto.prefer = prefer;
    const m = window.__game.scene.getScene('Map');
    let x, y, w = 1, h = 1;
    if (kind === 'npc') { const n = m.npcs.get(id); if (!n) throw new Error('npc assente: ' + id); x = Math.floor(n.tx); y = Math.floor(n.ty); }
    else { const it = m.interactions.find((i) => i.id === id); if (!it) throw new Error('interazione assente: ' + id); ({ x, y, w, h } = it); }
    // porta il giocatore sulla cella libera più vicina
    let best = null;
    for (let j = y - 2; j <= y + h + 1; j++) for (let i = x - 2; i <= x + w + 1; i++) {
      if (i < 0 || j < 0 || i >= m.W || j >= m.H || m.grid[j * m.W + i]) continue;
      const d = Math.hypot(i - (x + w / 2), j - (y + h / 2));
      if (!best || d < best.d) best = { i, j, d };
    }
    if (best) { m.player.tx = best.i + 0.5; m.player.ty = best.j + 0.5; m.player.sync(); }
    await m.interactWith({ kind, id });
  }, { kind, id, prefer });
  await idle();
}
async function enter(kind, id) {
  await page.evaluate(({ kind, id }) => {
    const m = window.__game.scene.getScene('Map');
    const t = (kind === 'trig' ? m.triggers : m.exits).find((t) => t.id === id);
    m.player.tx = t.rect[0] + 0.5; m.player.ty = t.rect[1] + 0.5; m.player.sync(); m.exitCooldown = 0;
    m.checkTriggers();
  }, { kind, id });
  await wait(300);
}
const state = () => page.evaluate(() => {
  const { GameState, QuestManager } = window.__dbg; const d = GameState.d;
  return { ora: window.__dbg.Clock.fmt(), pazienza: d.pazienza, rep: d.reputazione, inv: d.inventory.join(','), quest: Object.entries(d.quests).map(([k, v]) => `${k}:${v.status}[${v.steps.join(' ')}]`) };
});
const has = (cond) => page.evaluate((c) => { const { GameState, Inventory } = window.__dbg; return c.item ? Inventory.has(c.item) : !!GameState.flag(c.flag); }, cond);
const H = casa.split(',');
const check = async (label, cond) => { const ok = await has(cond); console.log(ok ? '  ✓' : '  ✗', label); if (!ok) errors.push('FALLITO: ' + label); };

// ---- casa
await idle('map01_casa');
await shot('casa_inizio');
console.log('casa:', casa);
await act('obj', 'letto'); await check('telefono', { item: 'telefono' });
await act('obj', 'appendiabiti'); await check('portafoglio', { item: 'portafoglio' });
await act('obj', 'moka');
await act('obj', 'tavolo'); await check('penna', { item: 'penna' });
await act('obj', 'porta_casa');
await act('obj', 'frigo');
await act('obj', 'libreria');
if (H.includes('compagno')) await act('npc', 'compagno', ['Certo']);
if (H.includes('coinquilini')) { await act('npc', 'coinquilino'); await check('secchio', { item: 'secchio' }); }
if (H.includes('genitore')) { await act('npc', 'genitore'); await act('obj', 'lavandino'); await act('npc', 'genitore', ['Mi siedo']); }
if (H.includes('figli')) {
  await act('obj', 'finestra'); // deve rifiutare
  await act('npc', 'figlio_1'); await act('npc', 'figlio_2');
  await act('obj', 'armadio_figli', ['giusti']);
  await act('obj', 'zaino_figli');
  await check('permesso', { item: 'permesso_gita' });
  await page.evaluate(() => { const ui = window.__game.scene.getScene('UI'); ui.combineFrom = 'penna'; ui.invCombine('permesso_gita'); });
  await idle(); await check('permesso firmato', { item: 'permesso_firmato' }); await check('scorta pronta', { flag: 'figli_pronti' });
}
await shot('casa_fine');
await act('obj', 'finestra');
await idle('map01_garbatella_alba');
await shot('cortile');

// ---- cortile del Lotto 24
await act('npc', 'guardiano', ['Torno']);
await act('npc', 'portiera');
await act('npc', 'sora_lella', ['Ha visto', 'Va bene']); await check('favore Sora Lella', { flag: 'favore_sora_lella' });
await act('npc', 'er_dottore'); await act('obj', 'lavatoio'); await check('occhiali', { item: 'occhiali_dottore' });
await act('npc', 'er_dottore'); await check('pacco', { item: 'pacco_amazon' });
await act('npc', 'ragazzino', ['Ci vado io']);
await enter('trig', 'orti_ingresso'); await idle();
await act('npc', 'ortolano', ['Le pago', 'una mano']); await act('obj', 'fico_orto'); await act('npc', 'ortolano'); await check('pallone', { item: 'pallone' });
await act('npc', 'ragazzino'); await check('favore ragazzino', { flag: 'favore_ragazzino' });
await act('npc', 'studentessa', ['Te lo spiego', 'giornalaio', 'biglietterie', 'documento', 'validatore']); await check('bolletta', { item: 'bolletta_condominiale' });
await page.evaluate(() => { const ui = window.__game.scene.getScene('UI'); ui.combineFrom = 'penna'; ui.invCombine('bolletta_condominiale'); }); await idle();
await act('obj', 'radiolina'); await check('radio', { flag: 'radio_ascoltata' });
await act('obj', 'panchina_cortile');
await page.evaluate(() => window.__game.scene.getScene('UI').closePanel?.());
await act('npc', 'guardiano', ['Risolviamo', 'caffè']);
await check('duello vinto', { flag: 'guardiano_alleato' }); await check('portone aperto', { flag: 'portone_aperto' });
await shot('portone_aperto');

// ---- discesa e Carlotta
await enter('trig', 'scala_innamorati'); await idle(); await shot('scala');
await enter('trig', 'piazza_ricoldo'); await idle();
await act('obj', 'carlotta', ['primo', 'secondo', 'terzo', 'cena']); await check('chiavi di casa', { item: 'chiavi_di_casa' }); await check('tre sorsi', { flag: 'sorso_3' });
await shot('carlotta');

// ---- villaggio
if (H.includes('figli')) await act('npc', 'fornaio', ['merenda']);
if (H.includes('compagno')) await act('npc', 'fornaio', ['pane']);
if (H.includes('solo')) { await act('npc', 'fornaio', ['mano']); await act('obj', 'sacchi_forno'); await act('npc', 'fornaio'); await check('colazione del fornaio', { item: 'cornetto' }); }
if (H.includes('coinquilini')) { await act('obj', 'cassonetti_ricoldo'); await check('plastica buttata', { flag: 'x' }).catch(() => {}); }
await enter('exit', 'uscita_sette_chiese'); await idle(); // senza caffè: deve rimandare indietro
await act('npc', 'barista', ['caffè']); await check('lista', { item: 'lista' });
await act('npc', 'vicino_rivale');
await act('npc', 'vespista');
await act('npc', 'gatto', ['Vieni']); await act('obj', 'chiesoletta'); await check('gatto riportato', { flag: 'gatto_riportato' });
for (const id of ['lapide_brin', 'pincetto', 'orologio_rosso', 'palladium', 'murale_1', 'murale_2', 'murale_3', 'moby_dick', 'san_francesco', 'scuola', 'metro', 'ponte', 'scoletta', 'campetto', 'dar_moschino']) await act('obj', id);
await shot('palladium');
if (H.includes('figli')) { await act('npc', 'rappresentante', ['Mi dica', 'contati', 'Firmato', 'mortazza']); await check('figli a scuola', { flag: 'figli_a_scuola' }); }
const s = await state();
console.log('stato prima dell\'uscita:', JSON.stringify(s, null, 1));
await enter('exit', 'uscita_sette_chiese');
await page.waitForFunction(() => window.__game.scene.isActive('Ending'), null, { timeout: 60000 });
await wait(26000);
await shot('fine_capitolo');
console.log('capitolo concluso:', await has({ flag: 'capitolo_finito' }));
fs.writeFileSync(`${out}/dialoghi.txt`, (await page.evaluate(() => window.__auto.log)).join('\n'));
console.log('errori/avvisi:', errors.length ? '\n' + errors.join('\n') : 'nessuno');
await browser.close();
