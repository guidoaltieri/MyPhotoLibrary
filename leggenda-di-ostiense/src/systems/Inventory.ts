// Inventario a griglia: oggetti, combinazioni, oggetti leggendari.
import { bus } from './Events';
import { GameState } from './GameState';
import { DATA } from './Data';

export const Inventory = {
  get items() { return GameState.d.inventory; },
  has(id: string) { return GameState.d.inventory.includes(id); },
  add(id: string, silent = false) {
    if (this.has(id)) return;
    GameState.d.inventory.push(id);
    bus.emit('inventory:add', id, silent);
  },
  remove(id: string) {
    const i = GameState.d.inventory.indexOf(id);
    if (i >= 0) { GameState.d.inventory.splice(i, 1); bus.emit('inventory:remove', id); }
  },
  def(id: string) { return DATA.items[id] ?? { name: id, desc: '' }; },
  displayName(id: string) { const d = this.def(id); return GameState.dream && d.epic ? d.epic : d.name; },
  legendary() { return GameState.d.inventory.filter((i) => DATA.items[i]?.legendary); },
  /** combinazione: restituisce la ricetta o null */
  combine(a: string, b: string) {
    const r = DATA.recipes.find((r: any) => (r.a === a && r.b === b) || (r.a === b && r.b === a));
    if (!r) return null;
    // la penna (o l'oggetto indicato in "keep") resta nell'inventario
    for (const id of [r.a, r.b]) if (id !== r.keep) this.remove(id);
    this.add(r.result);
    if (r.flag) GameState.setFlag(r.flag);
    return r;
  },
};
