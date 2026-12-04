// Icone dell'inventario 24x24 (versione normale e dorata "leggendaria").
import { Bitmap, shade } from './raster.js';

const I = {
  telefono(b) { b.rect(7, 3, 10, 18, '#2a2a30'); b.rect(8, 5, 8, 13, '#4a7ac8'); b.rect(8, 5, 8, 2, '#8ab4f0'); b.rect(10, 19, 4, 1, '#6a6a70'); b.rect(9, 9, 2, 2, '#f4d040'); b.rect(13, 9, 2, 2, '#e84a4a'); b.rect(9, 13, 2, 2, '#4ac860'); b.rect(13, 13, 2, 2, '#f4f4f4'); },
  portafoglio(b) { b.rect(3, 6, 18, 13, '#6a3e22'); b.rect(3, 6, 18, 2, '#8a5a32'); b.rect(14, 10, 8, 5, '#5a3218'); b.rect(19, 11, 2, 2, '#d8b048'); b.rect(5, 4, 10, 3, '#5aa060'); b.rect(6, 4, 1, 3, '#3a7a40'); },
  chiavi_di_casa(b) { b.ellipse(8, 8, 5, 5, '#e8c040'); b.ellipse(8, 8, 2, 2, '#00000000'); for (let y = 6; y < 11; y++) for (let x = 6; x < 11; x++) if ((x - 8) ** 2 + (y - 8) ** 2 < 5) b.clear(x, y); b.rect(11, 11, 9, 3, '#e8c040'); b.rect(16, 14, 2, 3, '#e8c040'); b.rect(19, 14, 1, 2, '#e8c040'); b.rect(12, 11, 8, 1, '#fff0a0'); },
  pacco_amazon(b) { b.rect(3, 7, 18, 13, '#c8a070'); b.rect(3, 7, 18, 3, '#d8b484'); b.rect(11, 7, 2, 13, '#a88050'); b.hline(6, 17, 15, '#2a2a2a'); b.set(17, 14, '#2a2a2a'); b.set(16, 16, '#e89a30'); b.set(7, 16, '#e89a30'); b.hline(8, 15, 16, '#e89a30'); },
  bolletta_condominiale(b) { b.rect(5, 2, 14, 20, '#f4f0e4'); for (let y = 5; y < 18; y += 3) b.hline(7, 16, y, '#8a8a8a'); b.rect(7, 18, 6, 2, '#3a5ac8'); b.rect(14, 14, 3, 2, '#e84a4a'); },
  bolletta_corretta(b) { I.bolletta_condominiale(b); b.line(6, 12, 17, 9, '#e83a3a'); b.line(13, 16, 18, 13, '#e83a3a'); b.rect(15, 3, 4, 4, '#3ac860'); },
  penna(b) { for (let k = 0; k < 14; k++) { b.rect(5 + k, 18 - k, 2, 2, k < 2 ? '#2a2a2a' : k < 11 ? '#3a5ac8' : '#e8e8e8'); } b.set(5, 19, '#1a1a1a'); },
  occhiali(b) { b.ellipse(7, 12, 4.5, 3.5, '#3a3a3a'); b.ellipse(17, 12, 4.5, 3.5, '#3a3a3a'); b.ellipse(7, 12, 3, 2, '#a8d8f0'); b.ellipse(17, 12, 3, 2, '#a8d8f0'); b.hline(11, 13, 11, '#3a3a3a'); b.set(6, 11, '#ffffff'); b.set(16, 11, '#ffffff'); },
  pallone(b) { b.ellipse(12, 12, 8, 8, '#f4f4f4'); b.rect(10, 10, 4, 4, '#2a2a2a'); b.rect(5, 11, 2, 3, '#2a2a2a'); b.rect(17, 9, 2, 3, '#2a2a2a'); b.rect(11, 17, 3, 2, '#2a2a2a'); b.rect(11, 4, 3, 2, '#2a2a2a'); },
  permesso_gita(b) { b.rect(4, 3, 16, 18, '#f8f4e8'); b.rect(4, 3, 16, 3, '#e8a040'); for (let y = 8; y < 16; y += 2) b.hline(6, 17, y, '#9a9a9a'); b.hline(10, 18, 18, '#4a4a4a'); },
  permesso_firmato(b) { I.permesso_gita(b); b.line(10, 18, 13, 16, '#3a5ac8'); b.line(13, 16, 15, 18, '#3a5ac8'); b.line(15, 18, 18, 15, '#3a5ac8'); },
  merenda(b) { b.ellipse(12, 13, 9, 5, '#d8a050'); b.ellipse(12, 11, 9, 4, '#e8b868'); b.hline(5, 19, 13, '#8a3a2a'); b.hline(6, 18, 14, '#6aa040'); },
  pane(b) { b.ellipse(12, 13, 9, 6, '#d89848'); b.ellipse(11, 11, 7, 3, '#e8b868'); for (let k = 0; k < 3; k++) b.line(7 + k * 4, 10, 9 + k * 4, 14, '#a86a28'); },
  sacco_farina(b) { b.poly([[6, 6], [18, 6], [20, 21], [4, 21]], '#e8e0cc'); b.rect(8, 3, 8, 4, '#d8d0bc'); b.rect(8, 6, 8, 1, '#8a6a40'); b.rect(8, 12, 8, 4, '#3a6ac8'); },
  medicina(b) { b.rect(7, 6, 10, 15, '#f4f4f4'); b.rect(7, 3, 10, 4, '#e84a4a'); b.rect(9, 11, 6, 2, '#3ab050'); b.rect(11, 9, 2, 6, '#3ab050'); },
  secchio(b) { b.poly([[5, 8], [19, 8], [17, 21], [7, 21]], '#4a8a4a'); b.rect(5, 7, 14, 2, '#3a7a3a'); b.line(6, 7, 12, 2, '#2a2a2a'); b.line(12, 2, 18, 7, '#2a2a2a'); },
  cornetto(b) { b.poly([[3, 16], [10, 6], [14, 6], [21, 16], [12, 13]], '#d8983a'); b.line(8, 9, 10, 14, '#a86a28'); b.line(15, 9, 14, 14, '#a86a28'); b.hline(9, 15, 7, '#f4d090'); },
  lista(b) { b.rect(5, 2, 14, 20, '#fff8dc'); for (let y = 6; y < 20; y += 3) b.hline(7, 16, y, '#5a6aa8'); b.rect(5, 2, 14, 2, '#e8d8a0'); },
  gatto(b) { b.ellipse(12, 15, 7, 5, '#e89a40'); b.ellipse(12, 9, 5, 4, '#e89a40'); b.poly([[7, 7], [8, 2], [10, 6]], '#e89a40'); b.poly([[17, 7], [16, 2], [14, 6]], '#e89a40'); b.set(10, 9, '#2a2a2a'); b.set(14, 9, '#2a2a2a'); b.set(12, 11, '#e86a8a'); },
  foto(b) { b.rect(3, 5, 18, 14, '#f4f4f4'); b.rect(5, 7, 14, 10, '#e84a5a'); b.ellipse(12, 12, 3, 3, '#f4c040'); b.rect(5, 14, 14, 3, '#3ab0c8'); },
  caffe(b) { b.ellipse(11, 18, 8, 2, '#f4f4f4'); b.rect(6, 10, 10, 8, '#f4f4f4'); b.rect(16, 12, 3, 3, '#f4f4f4'); b.ellipse(11, 10, 5, 1.5, '#5a3218'); for (let k = 0; k < 3; k++) b.set(9 + k * 2, 6 - (k % 2), '#c8c8c8'); },
  biglietto(b) { b.rect(3, 7, 18, 10, '#e8c050'); b.rect(3, 7, 4, 10, '#c83a3a'); b.hline(9, 18, 10, '#6a5a2a'); b.hline(9, 16, 13, '#6a5a2a'); },
};
export const ICON_NAMES = Object.keys(I);
export function drawIcon(name, legendary = false) {
  const b = new Bitmap(24, 24);
  (I[name] ?? I.lista)(b);
  b.outline(legendary ? '#6a3a08' : '#1a1418');
  if (legendary) {
    const g = new Bitmap(24, 24);
    for (let y = 0; y < 24; y++) for (let x = 0; x < 24; x++) { const d = Math.hypot(x - 12, y - 12); if (d < 12) g.set(x, y, `#ffe080${Math.round((1 - d / 12) * 90).toString(16).padStart(2, '0')}`); }
    g.blit(b, 0, 0);
    for (const [x, y] of [[3, 3], [20, 5], [4, 20]]) { g.set(x, y, '#fff8c0'); g.set(x - 1, y, '#ffe080'); g.set(x + 1, y, '#ffe080'); g.set(x, y - 1, '#ffe080'); g.set(x, y + 1, '#ffe080'); }
    return g;
  }
  return b;
}
