// Verifica automatica: apre il gioco in Chromium headless, attraversa alcune scene e salva screenshot.
// Uso: npm run dev (in un altro terminale), poi npm run verify [url] [cartella]
import { createRequire } from 'module';
const require = createRequire(import.meta.url);
const { chromium } = require('playwright');

const url = process.argv[2] ?? 'http://localhost:5173/';
const out = process.argv[3] ?? 'reference/screenshots';
import fs from 'fs';
fs.mkdirSync(out, { recursive: true });

const browser = await chromium.launch({ args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'] });
const page = await browser.newPage({ viewport: { width: 1280, height: 720 } });
const errors = [];
page.on('console', (m) => { if (m.type() === 'error' || m.type() === 'warning') errors.push(`[${m.type()}] ${m.text()}`); });
page.on('pageerror', (e) => errors.push('[pageerror] ' + e.message));
const wait = (ms) => page.waitForTimeout(ms);
const shot = async (n) => { await page.screenshot({ path: `${out}/${n}.png` }); console.log('screenshot', n); };
const scene = () => page.evaluate(() => window.__game.scene.getScenes(true).map((s) => s.scene.key).join(','));

await page.goto(url);
await wait(4000);
await shot('01_titolo');
console.log('scene attive:', await scene());
await page.goto(url + '?dev=editor');
await wait(4000);
await shot('02_editor');
await page.goto(url + '?dev=map');
await wait(5000);
// salta l'intro premendo E più volte
for (let i = 0; i < 14; i++) { await page.keyboard.press('KeyE'); await wait(400); }
await shot('03_casa');
console.log('scene attive:', await scene());
await page.goto(url + '?dev=map&map=map01_garbatella_alba');
await wait(5000);
for (let i = 0; i < 10; i++) { await page.keyboard.press('KeyE'); await wait(500); }
await shot('04_cortile');
console.log('errori/avvisi:', errors.length ? '\n' + errors.slice(0, 40).join('\n') : 'nessuno');
await browser.close();
