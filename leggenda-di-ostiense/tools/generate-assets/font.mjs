import { Bitmap, mix } from '../../src/art/raster.js';
import { glyphs, FONT_ROWS, FONT_BASE } from '../../src/art/font.js';
import { savePNG } from '../lib/png.mjs';
import { writeFileSync } from 'node:fs';

const OUT = 'public/assets/ui';

function makeFont(name, { scale = 1, fill, outline = null, shadow = null, pad = 0 }) {
  const g = glyphs();
  const chars = Object.keys(g);
  const cellW = (w) => w * scale + pad * 2 + (shadow ? 1 : 0);
  const cellH = FONT_ROWS * scale + pad * 2 + (shadow ? 1 : 0);
  const perRow = 24;
  const cols = [];
  let maxRowW = 0, rowW = 0;
  chars.forEach((c, i) => { if (i % perRow === 0) { maxRowW = Math.max(maxRowW, rowW); rowW = 0; } rowW += cellW(g[c][0].length) + 1; });
  maxRowW = Math.max(maxRowW, rowW);
  const rows = Math.ceil(chars.length / perRow);
  const bmp = new Bitmap(maxRowW, rows * (cellH + 1));
  const xml = [];
  let x = 0, y = 0;
  chars.forEach((c, i) => {
    if (i % perRow === 0 && i > 0) { x = 0; y += cellH + 1; }
    const m = g[c];
    const w = m[0].length;
    const cell = new Bitmap(cellW(w), cellH);
    for (let j = 0; j < FONT_ROWS; j++)
      for (let k = 0; k < w; k++) if (m[j][k]) {
        const col = typeof fill === 'function' ? fill(j, FONT_ROWS) : fill;
        cell.rect(pad + k * scale, pad + j * scale, scale, scale, col);
      }
    if (outline) cell.outline(outline, { diagonal: true });
    if (shadow) {
      const sh = new Bitmap(cell.w, cell.h);
      for (let j = 0; j < cell.h - 1; j++) for (let k = 0; k < cell.w - 1; k++) if (cell.alpha(k, j) > 0) sh.set(k + 1, j + 1, shadow);
      sh.blit(cell, 0, 0);
      cell.data.set(sh.data);
    }
    bmp.blit(cell, x, y);
    const code = c.codePointAt(0);
    const adv = c === ' ' ? 3 * scale : w * scale + scale;
    xml.push(`<char id="${code}" x="${x}" y="${y}" width="${cell.w}" height="${cell.h}" xoffset="${-pad}" yoffset="${-pad}" xadvance="${adv}" page="0" />`);
    x += cell.w + 1;
  });
  savePNG(`${OUT}/${name}.png`, bmp);
  const lh = (FONT_ROWS + 1) * scale;
  writeFileSync(`${OUT}/${name}.xml`, `<?xml version="1.0"?>\n<font><info face="${name}" size="${FONT_ROWS * scale}" /><common lineHeight="${lh}" base="${FONT_BASE * scale}" scaleW="${bmp.w}" scaleH="${bmp.h}" pages="1" /><pages><page id="0" file="${name}.png" /></pages><chars count="${chars.length}">\n${xml.join('\n')}\n</chars></font>\n`);
}

export function generateFonts() {
  makeFont('font', { fill: '#ffffff' });
  makeFont('font_shadow', { fill: '#ffffff', shadow: '#1a1020c0' });
  // oro decorato per i titoli dei reami e i cartigli dei boss
  const gold = (j, n) => {
    const t = j / n;
    return t < 0.35 ? mix('#fff6c8', '#ffd860', t / 0.35) : t < 0.6 ? mix('#ffd860', '#e8a020', (t - 0.35) / 0.25) : mix('#e8a020', '#a85c10', (t - 0.6) / 0.4);
  };
  makeFont('font_gold', { scale: 2, fill: gold, outline: '#3a1c08', shadow: '#00000080', pad: 1 });
  makeFont('font_gold_small', { scale: 1, fill: gold, outline: '#3a1c08', pad: 1 });
}
