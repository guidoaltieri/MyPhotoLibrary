import { readdirSync } from 'node:fs';
import { pathToFileURL } from 'node:url';
import { resolve } from 'node:path';
export async function loadSpecs() {
  const dir = resolve('tools/map-specs');
  const out = [];
  for (const f of readdirSync(dir).filter((f) => f.endsWith('.mjs')).sort()) {
    out.push((await import(pathToFileURL(resolve(dir, f)).href)).default);
  }
  return out;
}
// oggetti che bloccano il passaggio
export const BLOCKING = new Set(['pino', 'albero', 'fico', 'limone', 'cespuglio', 'panchina', 'lampione', 'nasone', 'cassonetti', 'vespa', 'auto', 'stenditoio', 'lavatoio', 'carlotta', 'lapide', 'murale', 'tavolino', 'bancarella', 'spaventapasseri', 'canne', 'metro', 'cancello_chiuso', 'vaso', 'transenna', 'letto', 'lettino', 'comodino', 'armadio', 'tavolo', 'sedia', 'cucina', 'frigo', 'divano', 'tv', 'appendiabiti', 'wc', 'vasca', 'lavandino', 'scrivania', 'libreria', 'pianta', 'poltrona', 'sacchi', 'porta_bagno', 'zaino_scuola', 'giocattoli']);
export const propKey = (type, seed) => (seed ? `${type}_${seed}` : type);
