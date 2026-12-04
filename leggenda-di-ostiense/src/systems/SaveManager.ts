// Salvataggi nel localStorage: 3 slot, automatico e manuale, esportazione/importazione su file.
import { GameState, SaveData } from './GameState';
import { bus } from './Events';

const KEY = (slot: number) => `leggenda-ostiense/slot${slot}`;

export const SaveManager = {
  save(slot = GameState.d.slot, reason: 'auto' | 'manuale' = 'auto') {
    GameState.d.slot = slot;
    GameState.d.savedAt = Date.now();
    try {
      localStorage.setItem(KEY(slot), JSON.stringify(GameState.d));
      bus.emit('saved', reason);
      return true;
    } catch { return false; }
  },
  read(slot: number): SaveData | null {
    try { const s = localStorage.getItem(KEY(slot)); return s ? JSON.parse(s) : null; } catch { return null; }
  },
  load(slot: number) { const d = this.read(slot); if (d) { GameState.load(d); GameState.d.slot = slot; } return !!d; },
  remove(slot: number) { localStorage.removeItem(KEY(slot)); },
  list() { return [1, 2, 3].map((s) => ({ slot: s, data: this.read(s) })); },
  exportFile(slot = GameState.d.slot) {
    const d = this.read(slot) ?? GameState.d;
    const blob = new Blob([JSON.stringify(d, null, 2)], { type: 'application/json' });
    const a = document.createElement('a');
    a.href = URL.createObjectURL(blob);
    a.download = `leggenda-di-ostiense-slot${slot}.json`;
    a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 2000);
  },
  importFile(slot: number): Promise<boolean> {
    return new Promise((resolve) => {
      const inp = document.createElement('input');
      inp.type = 'file'; inp.accept = '.json,application/json';
      inp.onchange = async () => {
        const f = inp.files?.[0]; if (!f) return resolve(false);
        try {
          const d = JSON.parse(await f.text());
          if (typeof d !== 'object' || !d.mapId || !Array.isArray(d.inventory)) return resolve(false);
          d.slot = slot;
          localStorage.setItem(KEY(slot), JSON.stringify(d));
          resolve(true);
        } catch { resolve(false); }
      };
      inp.click();
    });
  },
};
