// Alberi di dialogo e script: condizioni (oggetti, flag, situazione familiare), effetti,
// duelli con Ostinazione. I testi vivono nei JSON di public/data/dialogues.
import { DATA } from './Data';
import { GameState } from './GameState';
import { Inventory } from './Inventory';
import { QuestManager } from './QuestManager';
import { Clock } from './Clock';
import { SaveManager } from './SaveManager';
import { AudioManager } from './AudioManager';
import { bus } from './Events';

export interface DialogueUI {
  say(who: string, text: string, opts?: { center?: boolean }): Promise<void>;
  choose(options: string[], who?: string): Promise<number>;
  close(): void;
}
export interface WorldAPI {
  [k: string]: any;
  run(cmd: string, arg: any): Promise<void> | void;
}

let ui: DialogueUI | null = null;
let world: WorldAPI | null = null;

export function fmtText(s: string): string {
  const n = GameState.d.names;
  return s
    .replace(/\{nome\}/g, GameState.d.name || 'Eroe')
    .replace(/\{compagno\}/g, n.compagno || (GameState.d.look.genere === 'donna' ? 'Amore' : 'Amore'))
    .replace(/\{figlio_1\}/g, n.figlio_1 || 'Leo')
    .replace(/\{figlio_2\}/g, n.figlio_2 || 'Sofia')
    .replace(/\{coinquilino\}/g, n.coinquilino || 'Marco')
    .replace(/\{genitore\}/g, n.genitore || 'Papà')
    .replace(/\{ora\}/g, Clock.fmt());
}

export function cond(c: any): boolean {
  if (c == null) return true;
  if (Array.isArray(c)) return c.every(cond);
  if (c.all) return c.all.every(cond);
  if (c.any) return c.any.some(cond);
  if (c.not) return !cond(c.not);
  if (c.flag !== undefined) return c.value !== undefined ? GameState.flag(c.flag) === c.value : !!GameState.flag(c.flag);
  if (c.notFlag !== undefined) return !GameState.flag(c.notFlag);
  if (c.item !== undefined) return Inventory.has(c.item);
  if (c.notItem !== undefined) return !Inventory.has(c.notItem);
  if (c.household !== undefined) return GameState.has(c.household);
  if (c.step !== undefined) return QuestManager.stepDone(c.step);
  if (c.notStep !== undefined) return !QuestManager.stepDone(c.notStep);
  if (c.quest !== undefined) return QuestManager.active(c.quest) || QuestManager.done(c.quest);
  if (c.questDone !== undefined) return QuestManager.done(c.questDone);
  if (c.before !== undefined) return Clock.minutes < Clock.parse(c.before);
  if (c.after !== undefined) return Clock.minutes >= Clock.parse(c.after);
  if (c.mode !== undefined) return GameState.d.mode === c.mode;
  if (c.count !== undefined) return (c.flags as string[]).filter((f) => GameState.flag(f)).length >= c.count;
  if (c.pazienzaBelow !== undefined) return GameState.d.pazienza < c.pazienzaBelow;
  return true;
}

class DialogueManagerImpl {
  busy = false;
  depth = 0;
  setUI(u: DialogueUI) { ui = u; }
  setWorld(w: WorldAPI | null) { world = w; }
  source(id: string): any {
    return DATA.dialogues[id] ?? DATA.dialogues.luoghi?.[id] ?? DATA.dialogues.eventi?.[id] ?? null;
  }
  /** avvia la conversazione con un personaggio o un luogo */
  async talk(id: string, entry?: string) {
    const src = this.source(id);
    if (!src) return;
    let node = entry;
    if (!node) {
      for (const e of src.start ?? [{ goto: 'default' }]) if (cond(e.if)) { node = e.goto; break; }
    }
    await this.runNode(src, node ?? 'default', src.speaker ?? id);
  }
  /** usa un oggetto dell'inventario su un personaggio/luogo */
  async use(id: string, item: string) {
    const src = this.source(id);
    const node = src?.use?.[item] ?? src?.use?.['*'];
    if (node) return this.runNode(src, node, src.speaker ?? id);
    await this.runSteps([{ say: DATA.texts['use.niente'] ?? 'Non sembra funzionare.', who: 'protagonista' }], { speaker: 'protagonista', src: null });
  }
  async event(id: string) {
    const src = DATA.dialogues.eventi?.[id];
    if (src) await this.runNode(src, 'default', src.speaker ?? 'narratore');
  }
  /** scelta diretta (usata dal duello) */
  async ask(options: string[], who = 'protagonista') { return ui!.choose(options.map(fmtText), who); }
  /** esegue una lista di passi come un nodo a sé */
  async steps(steps: any[], speaker: string) { return this.runNode({ nodes: { default: steps } }, 'default', speaker); }
  async runNode(src: any, node: string, speaker: string) {
    this.busy = true; this.depth++;
    bus.emit('dialogue:busy', true);
    try {
      let cur: string | null = node;
      let guard = 0;
      while (cur && guard++ < 50) {
        const steps = src.nodes?.[cur];
        if (!steps) { console.warn('nodo mancante', cur); break; }
        const r = await this.runSteps(steps, { speaker, src });
        cur = r?.goto ?? null;
      }
    } finally {
      this.depth--;
      if (this.depth === 0) { this.busy = false; ui?.close(); bus.emit('dialogue:busy', false); }
    }
  }
  async runSteps(steps: any[], ctx: { speaker: string; src: any }): Promise<{ goto?: string; end?: boolean } | void> {
    for (const st of steps) {
      if (typeof st === 'string') { await ui?.say(ctx.speaker, fmtText(st)); continue; }
      if (st.if !== undefined && st.then === undefined && st.say === undefined && st.choice === undefined) {
        // passo condizionale compatto: { if, ...effetto }
        if (!cond(st.if)) continue;
      }
      if (st.then !== undefined || st.else !== undefined) {
        const r = await this.runSteps(cond(st.if) ? st.then ?? [] : st.else ?? [], ctx);
        if (r) return r;
        continue;
      }
      if (st.say !== undefined) {
        if (st.if !== undefined && !cond(st.if)) continue;
        await ui?.say(st.who ?? ctx.speaker, fmtText(st.say), { center: st.center });
        continue;
      }
      if (st.n !== undefined) { await ui?.say('narratore', fmtText(st.n), { center: st.center }); continue; }
      if (st.me !== undefined) { await ui?.say('protagonista', fmtText(st.me)); continue; }
      if (st.choice) {
        const opts = (st.choice as any[]).filter((o) => cond(o.if));
        const idx = await ui!.choose(opts.map((o) => fmtText(o.text)), st.who ?? ctx.speaker);
        const o = opts[idx];
        if (o.record) GameState.record(o.record, o.recordValue ?? true);
        if (o.do) { const r = await this.runSteps(o.do, ctx); if (r) return r; }
        if (o.goto) return { goto: o.goto };
        continue;
      }
      if (st.goto) return { goto: st.goto };
      if (st.end) return { end: true };
      await this.effect(st, ctx);
    }
  }
  async effect(st: any, ctx: { speaker: string; src: any }) {
    if (st.give) { for (const it of [].concat(st.give)) Inventory.add(it, !!st.silent); }
    if (st.take) { for (const it of [].concat(st.take)) Inventory.remove(it); }
    if (st.flag) GameState.setFlag(st.flag, st.value ?? true);
    if (st.unflag) GameState.setFlag(st.unflag, false);
    if (st.pazienza) GameState.addPazienza(st.pazienza);
    if (st.setPazienza !== undefined) GameState.setPazienza(st.setPazienza);
    if (st.rep) GameState.addRep(st.rep);
    if (st.quest) QuestManager.start(st.quest, !!st.silent);
    if (st.step) for (const s of [].concat(st.step)) QuestManager.step(s);
    if (st.record) GameState.record(st.record, st.recordValue ?? true);
    if (st.diary) GameState.addDiary(fmtText(st.diary));
    if (st.todo) { for (const t of [].concat(st.todo)) { const s = fmtText(t); if (!GameState.d.todoExtra.includes(s)) { GameState.d.todoExtra.push(s); bus.emit('toast', `Aggiunta a penna: ${s}`); } } }
    if (st.time) Clock.addMinutes(st.time);
    if (st.sfx) AudioManager.sfx(st.sfx);
    if (st.music) AudioManager.play(st.music);
    if (st.save) SaveManager.save(GameState.d.slot, st.save === 'manuale' ? 'manuale' : 'auto');
    if (st.wait) await new Promise((r) => setTimeout(r, st.wait));
    if (st.combine) Inventory.combine(st.combine[0], st.combine[1]);
    if (st.world && world) { await world.run(st.world, st.arg); }
    if (st.ui) bus.emit('ui:' + st.ui, st.arg);
    if (st.duel && world) await world.run('duel', st.duel);
    if (st.minigame && world) await world.run('minigame', st.minigame);
    if (st.event) await this.runNode(DATA.dialogues.eventi[st.event], 'default', 'narratore');
  }
}
export const DialogueManager = new DialogueManagerImpl();
