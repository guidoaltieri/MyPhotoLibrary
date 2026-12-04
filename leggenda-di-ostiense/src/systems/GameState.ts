// Stato globale: modalità Sogno/Realtà, capitolo, con chi vivi, Pazienza, Reputazione, scelte.
import { bus } from './Events';
import { DEFAULT_PLAYER } from '../art/character.js';

export type Household = 'solo' | 'compagno' | 'figli' | 'coinquilini' | 'genitore';
export interface SaveData {
  version: number;
  mode: 'sogno' | 'realta';
  chapter: number;
  look: any;
  name: string;
  household: Household[];
  names: Record<string, string>;
  pazienza: number;
  reputazione: number;
  flags: Record<string, any>;
  choices: { key: string; value: any; at: number }[];
  inventory: string[];
  quests: Record<string, { status: 'active' | 'done'; steps: string[] }>;
  todoExtra: string[];
  diary: string[];
  minutes: number;
  mapId: string;
  pos: { x: number; y: number; dir: string };
  realmsVisited: number[];
  slot: number;
  savedAt: number;
  playSeconds: number;
}

function fresh(): SaveData {
  return {
    version: 1, mode: 'sogno', chapter: 1, look: { ...DEFAULT_PLAYER }, name: 'Eroe', household: ['solo'], names: {},
    pazienza: 80, reputazione: 0, flags: {}, choices: [], inventory: [], quests: {}, todoExtra: [], diary: [],
    minutes: 7 * 60 + 12, mapId: 'map01_casa', pos: { x: 10.5, y: 4.5, dir: 'S' }, realmsVisited: [], slot: 1, savedAt: 0, playSeconds: 0,
  };
}

class GameStateImpl {
  d: SaveData = fresh();
  reset() { this.d = fresh(); }
  load(d: SaveData) { this.d = { ...fresh(), ...structuredClone(d) }; bus.emit('state:loaded'); }
  snapshot(): SaveData { return structuredClone(this.d); }

  get dream() { return this.d.mode === 'sogno'; }
  setMode(m: 'sogno' | 'realta') { this.d.mode = m; bus.emit('mode', m); }
  has(h: Household) { return this.d.household.includes(h); }

  flag(k: string) { return this.d.flags[k]; }
  setFlag(k: string, v: any = true) { this.d.flags[k] = v; bus.emit('flag', k, v); }

  addPazienza(n: number) {
    const before = this.d.pazienza;
    this.d.pazienza = Math.max(0, Math.min(100, this.d.pazienza + n));
    bus.emit('pazienza', this.d.pazienza, this.d.pazienza - before);
    if (this.d.pazienza <= 0 && before > 0) bus.emit('sbrocco');
  }
  setPazienza(n: number) { this.addPazienza(n - this.d.pazienza); }
  addRep(n: number) { this.d.reputazione += n; bus.emit('reputazione', this.d.reputazione, n); }
  record(key: string, value: any = true) { this.d.choices.push({ key, value, at: this.d.minutes }); this.setFlag('scelta_' + key, value); }
  addDiary(t: string) { if (!this.d.diary.includes(t)) { this.d.diary.push(t); bus.emit('diary', t); } }

  /** nome visualizzato per un membro di casa */
  nameOf(id: string, fallback: string) { return this.d.names[id] || fallback; }
}
export const GameState = new GameStateImpl();
