// Interfaccia sempre attiva sopra la mappa: Pazienza, orologio, zona, oggetto leggendario,
// suggerimenti, notifiche, titoli dei reami, inventario, lista delle cose da fare, mappa, pausa.
import Phaser from 'phaser';
import { bus } from '../systems/Events';
import { GameState } from '../systems/GameState';
import { Clock } from '../systems/Clock';
import { Inventory } from '../systems/Inventory';
import { QuestManager } from '../systems/QuestManager';
import { SaveManager } from '../systems/SaveManager';
import { AudioManager } from '../systems/AudioManager';
import { DialogueManager, fmtText } from '../systems/DialogueManager';
import { DATA } from '../systems/Data';
import { panel, text, C, button, frameKey } from '../ui/widgets';
import { worldToTile } from '../utils/iso';

type PanelName = 'inventory' | 'todo' | 'map' | 'pause' | 'save' | null;

export class UIScene extends Phaser.Scene {
  hud!: Phaser.GameObjects.Container;
  pazFill!: Phaser.GameObjects.Rectangle;
  pazText!: Phaser.GameObjects.BitmapText;
  clockText!: Phaser.GameObjects.BitmapText;
  zoneText!: Phaser.GameObjects.BitmapText;
  legSlot!: Phaser.GameObjects.NineSlice;
  legIcon!: Phaser.GameObjects.Image;
  promptBox!: Phaser.GameObjects.Container;
  promptText!: Phaser.GameObjects.BitmapText;
  toasts: Phaser.GameObjects.Container[] = [];
  open: PanelName = null;
  panelObjs: Phaser.GameObjects.GameObject[] = [];
  panelKeys: ((ev: KeyboardEvent) => void) | null = null;
  timer: { end: number; label: string; fail?: string; text?: Phaser.GameObjects.BitmapText } | null = null;
  frames: Phaser.GameObjects.NineSlice[] = [];
  handlers: [string, (...a: any[]) => void][] = [];
  sel = 0; combineFrom: string | null = null;

  constructor() { super('UI'); }

  on(ev: string, fn: (...a: any[]) => void) { bus.on(ev, fn, this); this.handlers.push([ev, fn]); }

  create() {
    this.handlers = []; this.toasts = []; this.open = null; this.panelObjs = []; this.frames = [];
    this.hud = this.add.container(0, 0);
    // Pazienza e orologio (in alto a sinistra)
    const f1 = panel(this, 4, 4, 124, 34); this.frames.push(f1);
    const lab = text(this, 12, 9, 'PAZIENZA', { tint: C.cream });
    this.add.rectangle(12, 21, 108, 7, 0x1a1020).setOrigin(0);
    this.pazFill = this.add.rectangle(13, 22, 106, 5, 0x6ad06a).setOrigin(0);
    this.pazText = text(this, 120, 9, '', { tint: C.cream }).setOrigin(1, 0);
    const f2 = panel(this, 4, 40, 70, 20); this.frames.push(f2);
    this.clockText = text(this, 39, 45, '07:12', { tint: C.gold }).setOrigin(0.5, 0);
    // zona e oggetto leggendario (in alto a destra)
    this.zoneText = text(this, 600, 9, '', { tint: C.cream }).setOrigin(1, 0);
    this.legSlot = this.add.nineslice(608, 4, 'frame_slot_gold', undefined, 28, 28, 6, 6, 6, 6).setOrigin(0);
    this.legIcon = this.add.image(622, 18, 'item:chiavi_di_casa').setVisible(false);
    this.hud.add([f1, lab, this.pazFill, this.pazText, f2, this.clockText, this.zoneText, this.legSlot, this.legIcon]);
    // suggerimento d'interazione
    const pb = panel(this, 0, 0, 200, 18); this.frames.push(pb);
    this.promptText = text(this, 100, 4, '', { tint: C.cream }).setOrigin(0.5, 0);
    this.promptBox = this.add.container(220, 334, [pb, this.promptText]).setVisible(false);
    this.updatePaz(); this.updateLegendary();

    this.on('pazienza', (_v: number, delta: number) => { this.updatePaz(); if (delta < 0) this.floatText(`${delta}`, C.red); else if (delta > 0) this.floatText(`+${delta}`, C.green); });
    this.on('reputazione', (_v: number, d: number) => this.toast(`Reputazione di quartiere ${d > 0 ? '+' : ''}${d}`, null, C.gold));
    this.on('zone', (z: string) => this.zoneText.setText(z));
    this.on('prompt', (s: string) => this.setPrompt(s));
    this.on('inventory:add', (id: string, silent: boolean) => { this.updateLegendary(); if (!silent) { this.toast(`Ottenuto: ${Inventory.displayName(id)}`, 'item:' + id); AudioManager.sfx('pickup'); } });
    this.on('inventory:remove', () => this.updateLegendary());
    this.on('quest:start', (id: string, silent: boolean) => { if (!silent) { const q = QuestManager.def(id); this.toast(q?.side ? `Aggiunta a penna: ${q.title}` : `Nuova impresa: ${q?.title}`, 'item:lista'); AudioManager.sfx('scribble'); } });
    this.on('quest:step', () => AudioManager.sfx('scribble'));
    this.on('quest:done', (id: string) => { this.toast(`Impresa compiuta: ${QuestManager.def(id)?.title}`, null, C.gold); AudioManager.sfx('quest'); SaveManager.save(); });
    this.on('saved', (why: string) => { if (why === 'manuale') this.toast('Partita salvata', null, C.green); else this.autosaveIcon(); });
    this.on('toast', (s: string) => this.toast(s));
    this.on('diary', (s: string) => this.toast(`Diario: ${s}`, null, C.gold));
    this.on('cursor', (c: string) => this.setCursor(c));
    this.on('ui:toggle', (p: PanelName) => this.toggle(p));
    this.on('ui:realm_title', (a: any) => this.realmTitle(a));
    this.on('ui:legendary', (a: any) => this.legendary(a));
    this.on('ui:sbrocco', (done: () => void) => this.sbroccoFx(done));
    this.on('ui:timer', (t: any) => this.setTimer(t));
    this.on('ui:save_menu', () => this.toggle('save'));
    this.on('mode', () => this.restyle());
    this.on('map:enter', () => { this.closePanel(); this.restyle(); });
    this.on('dialogue:busy', (b: boolean) => { if (b) this.promptBox.setVisible(false); });
    this.events.once('shutdown', () => { for (const [e, f] of this.handlers) bus.off(e, f, this); this.setCursor('default'); });
    this.setCursor('default');
  }

  restyle() { for (const f of this.frames) f.setTexture(frameKey()); this.legSlot.setTexture(GameState.dream ? 'frame_slot_gold' : 'frame_slot'); }
  setCursor(c: string) { const el = this.game.canvas; el.style.cursor = c === 'none' ? 'none' : `url(assets/ui/cursor_${c}.png) 16 16, auto`; }
  updatePaz() {
    const v = GameState.d.pazienza;
    this.pazFill.width = (106 * v) / 100;
    this.pazFill.fillColor = v > 60 ? 0x6ad06a : v > 30 ? 0xe8c040 : 0xe85a4a;
    this.pazText.setText(String(Math.round(v)));
  }
  updateLegendary() {
    const leg = Inventory.legendary();
    this.legIcon.setVisible(leg.length > 0);
    if (leg.length) this.legIcon.setTexture('item:' + leg[leg.length - 1]);
  }
  setPrompt(s: string) {
    if (!s) { this.promptBox.setVisible(false); return; }
    this.promptText.setText(`[E] ${s}`);
    const w = Math.max(120, this.promptText.width + 20);
    (this.promptBox.list[0] as Phaser.GameObjects.NineSlice).setSize(w, 18);
    this.promptText.setX(w / 2);
    this.promptBox.setPosition(320 - w / 2, 334).setVisible(!DialogueManager.busy);
  }
  floatText(s: string, tint: number) {
    const t = text(this, 130, 20, s, { tint });
    this.tweens.add({ targets: t, y: 6, alpha: 0, duration: 1100, onComplete: () => t.destroy() });
  }
  toast(s: string, icon: string | null = null, tint = C.cream) {
    const t = text(this, icon ? 26 : 8, 6, s, { tint });
    const w = t.width + (icon ? 34 : 16);
    const bg = panel(this, 0, 0, w, 22);
    const items: Phaser.GameObjects.GameObject[] = [bg, t];
    if (icon && this.textures.exists(icon)) items.push(this.add.image(13, 11, icon).setScale(0.6));
    const c = this.add.container(320 - w / 2, 40, items).setAlpha(0).setDepth(50);
    this.toasts.push(c);
    this.toasts.forEach((o, i) => this.tweens.add({ targets: o, y: 40 + (this.toasts.length - 1 - i) * 24, duration: 150 }));
    this.tweens.add({ targets: c, alpha: 1, duration: 200 });
    this.time.delayedCall(2600, () => this.tweens.add({ targets: c, alpha: 0, duration: 300, onComplete: () => { c.destroy(); this.toasts = this.toasts.filter((x) => x !== c); } }));
  }
  autosaveIcon() {
    const t = text(this, 634, 344, 'Salvataggio...', { tint: C.dim }).setOrigin(1, 0);
    this.tweens.add({ targets: t, alpha: 0, delay: 900, duration: 400, onComplete: () => t.destroy() });
  }
  setTimer(t: any) {
    this.timer?.text?.destroy();
    this.timer = t ? { end: this.time.now + t.seconds * 1000, label: t.label ?? '', fail: t.fail } : null;
    if (this.timer) this.timer.text = text(this, 320, 66, '', { tint: C.gold }).setOrigin(0.5, 0);
  }

  update() {
    this.clockText.setText(`${Clock.fmt()}`);
    if (this.timer) {
      const left = Math.max(0, Math.ceil((this.timer.end - this.time.now) / 1000));
      if (!DialogueManager.busy) this.timer.text!.setText(`${this.timer.label} ${left}s`);
      else this.timer.end += this.game.loop.delta;
      if (left <= 0) { const f = this.timer.fail; this.setTimer(null); if (f) DialogueManager.event(f); }
    }
  }

  // ---------------- titoli dei reami ----------------
  realmTitle(a: { big: boolean; realm: number; done?: () => void }) {
    const r = DATA.realms[String(a.realm)];
    if (!r) { a.done?.(); return; }
    if (!a.big) {
      const t = this.add.bitmapText(320, 30, 'font_gold_small', r.title, 11).setOrigin(0.5).setAlpha(0);
      this.tweens.add({ targets: t, alpha: 1, duration: 400, hold: 2000, yoyo: true, onComplete: () => t.destroy() });
      a.done?.(); return;
    }
    const shade = this.add.rectangle(0, 0, 640, 360, 0x000000, 0.35).setOrigin(0).setAlpha(0);
    const t = this.add.bitmapText(320, 150, 'font_gold', r.title, 22).setOrigin(0.5).setAlpha(0);
    const lw = t.width / 2 + 16;
    const l1 = this.add.rectangle(320 - lw, 150, 0, 1, 0xe8b830).setOrigin(1, 0.5);
    const l2 = this.add.rectangle(320 + lw, 150, 0, 1, 0xe8b830).setOrigin(0, 0.5);
    const sub = text(this, 320, 176, r.subtitle, { tint: C.cream }).setOrigin(0.5).setAlpha(0);
    const orn = this.add.bitmapText(320, 122, 'font_gold_small', '~ * ~', 11).setOrigin(0.5).setAlpha(0);
    const all = [shade, t, sub, orn, l1, l2];
    this.tweens.add({ targets: [shade, t, orn], alpha: 1, duration: 700 });
    this.tweens.add({ targets: [l1, l2], width: 80, duration: 900, ease: 'Sine.easeOut' });
    this.tweens.add({ targets: sub, alpha: 1, duration: 600, delay: 500 });
    this.add.particles(320, 150, 'fx_spark', { lifespan: 900, speed: { min: 20, max: 60 }, scale: { start: 0.6, end: 0 }, quantity: 2, frequency: 80, duration: 1500, blendMode: 'ADD', emitZone: { type: 'random', source: new Phaser.Geom.Rectangle(-t.width / 2, -8, t.width, 16) } as any });
    this.time.delayedCall(3000, () => this.tweens.add({ targets: [...all], alpha: 0, duration: 800, onComplete: () => { all.forEach((o) => o.destroy()); a.done?.(); } }));
  }
  legendary(a: { item: string; done: () => void }) {
    const it = DATA.items[a.item];
    const shade = this.add.rectangle(0, 0, 640, 360, 0x100818, 0.75).setOrigin(0).setAlpha(0);
    const rays = this.add.image(320, 150, 'fx_ray').setScale(3, 1).setBlendMode(Phaser.BlendModes.ADD).setAlpha(0.6);
    const rays2 = this.add.image(320, 150, 'fx_ray').setScale(3, 1).setBlendMode(Phaser.BlendModes.ADD).setAlpha(0.6).setAngle(90);
    this.tweens.add({ targets: [rays, rays2], angle: '+=360', duration: 8000, repeat: -1 });
    const icon = this.add.image(320, 150, 'item:' + a.item).setScale(0.1);
    this.tweens.add({ targets: icon, scale: 3, duration: 700, ease: 'Back.easeOut' });
    this.tweens.add({ targets: shade, alpha: 1, duration: 300 });
    const t1 = text(this, 320, 206, 'OGGETTO LEGGENDARIO', { tint: C.cream }).setOrigin(0.5);
    const t2 = this.add.bitmapText(320, 228, 'font_gold', (it.epic ?? it.name).toUpperCase(), 22).setOrigin(0.5);
    const t3 = text(this, 320, 258, it.desc, { tint: C.cream, maxW: 400 }).setOrigin(0.5, 0);
    const all = [shade, rays, rays2, icon, t1, t2, t3];
    let closed = false;
    const close = () => { if (closed) return; closed = true; this.tweens.add({ targets: all, alpha: 0, duration: 400, onComplete: () => { all.forEach((o) => o.destroy()); a.done(); } }); };
    this.time.delayedCall(1200, () => { this.input.keyboard!.once('keydown', close); this.input.once('pointerdown', close); });
    this.time.delayedCall(6500, close);
  }
  sbroccoFx(done: () => void) {
    const red = this.add.rectangle(0, 0, 640, 360, 0xa01010, 0.5).setOrigin(0);
    const t = this.add.bitmapText(320, 150, 'font_gold', 'AAAAARGH!', 22).setOrigin(0.5).setTint(0xff6a5a);
    this.tweens.add({ targets: t, scale: { from: 0.5, to: 2 }, duration: 600, ease: 'Back.easeOut' });
    this.tweens.add({ targets: t, x: { from: 316, to: 324 }, duration: 50, yoyo: true, repeat: 20 });
    this.time.delayedCall(1600, async () => {
      red.destroy(); t.destroy();
      await DialogueManager.event('sbrocco');
      done();
    });
  }

  // ---------------- pannelli ----------------
  toggle(p: PanelName) {
    if (DialogueManager.busy) return;
    if (this.open === p || (this.open && p === 'pause')) { this.closePanel(); return; }
    this.closePanel();
    if (!p) return;
    this.open = p;
    bus.emit('ui:open');
    AudioManager.sfx('select');
    this.promptBox.setVisible(false);
    if (p === 'inventory') this.buildInventory();
    if (p === 'todo') this.buildTodo();
    if (p === 'map') this.buildMap();
    if (p === 'pause') this.buildPause();
    if (p === 'save') this.buildSave();
  }
  closePanel() {
    if (!this.open) return;
    const was = this.open;
    this.open = null;
    for (const o of this.panelObjs) o.destroy();
    this.panelObjs = [];
    if (this.panelKeys) { this.input.keyboard!.off('keydown', this.panelKeys); this.panelKeys = null; }
    this.combineFrom = null;
    bus.emit('ui:close');
    if (was === 'save') bus.emit('ui:save_done');
  }
  keys(fn: (ev: KeyboardEvent) => void) {
    this.panelKeys = (ev) => { if (ev.code === 'Escape') { this.closePanel(); return; } fn(ev); };
    this.time.delayedCall(10, () => this.panelKeys && this.input.keyboard!.on('keydown', this.panelKeys));
  }
  P<T extends Phaser.GameObjects.GameObject>(o: T): T { this.panelObjs.push(o); return o; }

  buildInventory() {
    const x0 = 140, y0 = 60, cols = 6;
    this.P(this.add.rectangle(0, 0, 640, 360, 0x000000, 0.45).setOrigin(0).setInteractive());
    this.P(panel(this, x0, y0, 360, 230));
    this.P(text(this, x0 + 12, y0 + 9, GameState.dream ? 'LA BISACCIA DELL\'EROE' : 'ZAINO', { tint: C.gold }));
    this.P(text(this, x0 + 348, y0 + 9, '[I] chiudi', { tint: C.dim }).setOrigin(1, 0));
    const items = Inventory.items.filter((i) => !DATA.items[i]?.noInventory);
    this.sel = Math.min(this.sel, Math.max(0, items.length - 1));
    const slots: Phaser.GameObjects.NineSlice[] = [];
    const info = this.P(text(this, x0 + 14, y0 + 140, '', { tint: C.cream, maxW: 330 }));
    const name = this.P(text(this, x0 + 14, y0 + 124, '', { tint: C.gold }));
    const hint = this.P(text(this, x0 + 14, y0 + 210, '', { tint: C.dim }));
    const refresh = () => {
      slots.forEach((s, i) => s.setTexture(i === this.sel ? 'frame_slot_gold' : 'frame_slot'));
      const id = items[this.sel];
      if (!id) { name.setText('Vuota.'); info.setText(''); hint.setText(''); return; }
      const d = DATA.items[id];
      name.setText(Inventory.displayName(id) + (GameState.dream && d.epic && d.epic !== d.name ? `  (${d.name})` : ''));
      info.setText(d.desc ?? '');
      hint.setText(this.combineFrom ? `Combina ${Inventory.displayName(this.combineFrom)} con...  [E] conferma` : '[E] Usa   [C] Combina   [Q] Esamina');
    };
    for (let i = 0; i < 18; i++) {
      const sx = x0 + 14 + (i % cols) * 56, sy = y0 + 26 + Math.floor(i / cols) * 32;
      const s = this.P(this.add.nineslice(sx, sy, 'frame_slot', undefined, 52, 30, 6, 6, 6, 6).setOrigin(0).setInteractive());
      slots.push(s);
      const id = items[i];
      if (id) {
        this.P(this.add.image(sx + 26, sy + 15, 'item:' + id));
        s.on('pointerdown', () => { if (this.sel === i && !this.combineFrom) this.invUse(items[i]); else { this.sel = i; if (this.combineFrom) this.invCombine(items[i]); refresh(); } });
      }
    }
    const bx = x0 + 120, by = y0 + 226;
    for (const [k, lab, fn] of [[0, 'Usa', () => items[this.sel] && this.invUse(items[this.sel])], [1, 'Combina', () => { if (items[this.sel]) { this.combineFrom = items[this.sel]; refresh(); } }], [2, 'Esamina', () => items[this.sel] && this.invExamine(items[this.sel])]] as const) {
      const b = button(this, bx + (k as number) * 80 - 100, by - 2, 72, lab as string, fn as () => void);
      this.panelObjs.push(b.bg, b.t);
    }
    this.keys((ev) => {
      if (ev.code === 'KeyI') { this.closePanel(); return; }
      if (ev.code === 'ArrowRight' || ev.code === 'KeyD') this.sel = Math.min(items.length - 1, this.sel + 1);
      if (ev.code === 'ArrowLeft' || ev.code === 'KeyA') this.sel = Math.max(0, this.sel - 1);
      if (ev.code === 'ArrowDown' || ev.code === 'KeyS') this.sel = Math.min(items.length - 1, this.sel + cols);
      if (ev.code === 'ArrowUp' || ev.code === 'KeyW') this.sel = Math.max(0, this.sel - cols);
      const id = items[this.sel];
      if (id && (ev.code === 'KeyE' || ev.code === 'Enter' || ev.code === 'Space')) { if (this.combineFrom) this.invCombine(id); else this.invUse(id); return; }
      if (id && ev.code === 'KeyC') this.combineFrom = id;
      if (id && ev.code === 'KeyQ') { this.invExamine(id); return; }
      refresh();
    });
    refresh();
  }
  invExamine(id: string) {
    this.closePanel();
    DialogueManager.runNode({ nodes: { default: [{ me: DATA.items[id].desc }] } }, 'default', 'protagonista');
  }
  invUse(id: string) {
    const d = DATA.items[id];
    this.closePanel();
    if (d.use) {
      if (d.use.pazienza) GameState.addPazienza(d.use.pazienza);
      if (d.use.consume) Inventory.remove(id);
      AudioManager.sfx('confirm');
      return;
    }
    bus.emit('inventory:use', id);
  }
  invCombine(b: string) {
    const a = this.combineFrom!;
    this.combineFrom = null;
    if (a === b) return;
    const r = Inventory.combine(a, b);
    this.closePanel();
    if (r) { if (r.step) QuestManager.step(r.step); AudioManager.sfx('quest'); DialogueManager.runNode({ nodes: { default: [{ me: r.text }] } }, 'default', 'protagonista'); }
    else { AudioManager.sfx('error'); DialogueManager.runNode({ nodes: { default: [{ me: DATA.texts['combine.no'] ?? 'Non si combinano.' }] } }, 'default', 'protagonista'); }
  }

  buildTodo() {
    this.P(this.add.rectangle(0, 0, 640, 360, 0x000000, 0.45).setOrigin(0).setInteractive().on('pointerdown', () => this.closePanel()));
    const x0 = 170, y0 = 24, w = 300, h = 312;
    const sheet = this.P(this.add.nineslice(x0, y0, 'frame_paper', undefined, w, h, 8, 8, 8, 8).setOrigin(0).setAngle(-1));
    void sheet;
    // righe del quaderno
    for (let y = y0 + 34; y < y0 + h - 10; y += 13) this.P(this.add.rectangle(x0 + 10, y, w - 20, 1, 0xa8c0e0, 0.6).setOrigin(0));
    this.P(this.add.rectangle(x0 + 28, y0 + 6, 1, h - 12, 0xe8a0a0, 0.8).setOrigin(0));
    this.P(text(this, x0 + w / 2, y0 + 12, GameState.dream ? 'LA PROFEZIA DEL GIORNO' : 'COSE DA FARE', { font: 'font', tint: 0x3a2a1a }).setOrigin(0.5, 0));
    let y = y0 + 25;
    const write = (s: string, tint: number, x: number, done = false) => {
      if (y > y0 + h - 18) return;
      const t = this.P(text(this, x, y, s, { font: 'font', tint, maxW: w - (x - x0) - 14 }));
      if (done) this.P(this.add.rectangle(x - 1, y + 6, t.width + 2, 1, tint).setOrigin(0));
      y += Math.max(13, Math.ceil(t.height / 13) * 13);
    };
    const list = QuestManager.todo();
    for (const q of list.filter((q) => !q.side)) {
      write((q.done ? '[x] ' : '[ ] ') + q.title, 0x2a2a3a, x0 + 34, q.done);
      for (const s of q.steps) write('- ' + fmtText(s.text), s.done ? 0x7a7a8a : 0x3a3a5a, x0 + 44, s.done);
    }
    const side = list.filter((q) => q.side);
    if (side.length) { y += 4; write(GameState.dream ? 'Aggiunte a penna:' : 'Anche:', 0x2a4ab0, x0 + 34); }
    for (const q of side) {
      write((q.done ? '[x] ' : '[ ] ') + q.title, 0x2a4ab0, x0 + 34, q.done);
      if (!q.done) for (const s of q.steps) write('- ' + fmtText(s.text), s.done ? 0x8a9ac8 : 0x3a5ac0, x0 + 44, s.done);
    }
    for (const e of GameState.d.todoExtra) write('+ ' + e, 0x2a4ab0, x0 + 34);
    if (GameState.d.diary.length) { y += 4; write('Diario: ' + GameState.d.diary.join(' / '), 0x6a3a2a, x0 + 34); }
    this.P(text(this, x0 + w - 10, y0 + h - 14, '[Tab] chiudi', { font: 'font', tint: 0x8a7a6a }).setOrigin(1, 0));
    this.keys((ev) => { if (ev.code === 'Tab') { ev.preventDefault(); this.closePanel(); } });
  }

  buildMap() {
    const map = this.scene.get('Map') as any;
    if (!map?.mapId) return;
    this.P(this.add.rectangle(0, 0, 640, 360, 0x000000, 0.6).setOrigin(0).setInteractive().on('pointerdown', () => this.closePanel()));
    this.P(panel(this, 20, 14, 600, 332));
    this.P(text(this, 320, 22, (GameState.dream ? DATA.realms[String(map.meta.realm)]?.title + ' — ' : '') + (map.meta.interior ? 'Casa' : 'Garbatella'), { tint: C.gold }).setOrigin(0.5, 0));
    const key = 'mini:' + map.mapId;
    const img = this.P(this.add.image(320, 186, key));
    const s = Math.min(560 / img.width, 290 / img.height);
    img.setScale(s);
    const toMini = (tx: number, ty: number) => ({ x: img.x - (img.width * s) / 2 + (map.H * 4 + (tx - ty) * 4) * s, y: img.y - (img.height * s) / 2 + ((tx + ty) * 2) * s });
    // luoghi
    for (const z of map.meta.zones) {
      if (z.rect[2] >= map.W) continue;
      const p = toMini(z.rect[0] + z.rect[2] / 2, z.rect[1] + z.rect[3] / 2);
      if (z.rect[2] * z.rect[3] > 12 || map.meta.interior) this.P(text(this, p.x, p.y - 4, z.name, { font: 'font', tint: 0xffffff }).setOrigin(0.5).setScale(map.meta.interior ? 1 : 0.999));
    }
    const pp = toMini(map.player.tx, map.player.ty);
    const dot = this.P(this.add.circle(pp.x, pp.y, 4, 0xe83a3a).setStrokeStyle(1, 0xffffff));
    this.tweens.add({ targets: dot, scale: 1.6, duration: 500, yoyo: true, repeat: -1 });
    this.P(text(this, 30, 330, `Sei qui: ${map.zone}`, { tint: C.cream }));
    this.P(text(this, 610, 330, '[M] chiudi', { tint: C.dim }).setOrigin(1, 0));
    void worldToTile;
    this.keys((ev) => { if (ev.code === 'KeyM') this.closePanel(); });
  }

  buildPause() {
    this.P(this.add.rectangle(0, 0, 640, 360, 0x000000, 0.55).setOrigin(0).setInteractive());
    this.P(panel(this, 200, 50, 240, 262));
    this.P(text(this, 320, 60, 'PAUSA', { tint: C.gold }).setOrigin(0.5, 0));
    const entries: [string, () => void][] = [
      ['Riprendi', () => this.closePanel()],
      ['Carica partita', () => this.buildLoad()],
      ['Esporta salvataggio', () => SaveManager.exportFile()],
      ['Importa salvataggio', async () => { const ok = await SaveManager.importFile(GameState.d.slot); this.toast(ok ? 'Salvataggio importato nello slot ' + GameState.d.slot : 'File non valido'); }],
      [`Musica: ${Math.round(AudioManager.musicVolume * 10)}/10`, () => { AudioManager.setVolumes((AudioManager.musicVolume + 0.2) % 1.2, AudioManager.sfxVolume); this.closePanel(); this.toggle('pause'); }],
      [`Orologio: 1 min = ${Clock.secondsPerMinute}s`, () => { const o = [6, 10, 15, 20]; Clock.secondsPerMinute = o[(o.indexOf(Clock.secondsPerMinute) + 1) % o.length]; this.closePanel(); this.toggle('pause'); }],
      ['Torna al titolo', () => { this.closePanel(); AudioManager.stop(); this.scene.stop('Map'); this.scene.stop('Dialogue'); this.scene.start('Title'); }],
    ];
    let k = 0;
    const btns = entries.map(([lab, fn], i) => { const b = button(this, 220, 82 + i * 30, 200, lab, fn, { h: 22 }); this.panelObjs.push(b.bg, b.t); return b; });
    this.P(text(this, 320, 296, 'Si salva sedendosi su panchine e al bar', { tint: C.dim }).setOrigin(0.5, 0));
    const hl = () => btns.forEach((b, i) => (i === k ? b.t.setTint(C.gold) : b.t.clearTint()));
    hl();
    this.keys((ev) => {
      if (ev.code === 'ArrowDown' || ev.code === 'KeyS') k = (k + 1) % btns.length;
      if (ev.code === 'ArrowUp' || ev.code === 'KeyW') k = (k + btns.length - 1) % btns.length;
      if (ev.code === 'Enter' || ev.code === 'KeyE' || ev.code === 'Space') { entries[k][1](); return; }
      hl();
    });
  }
  buildLoad() {
    for (const o of this.panelObjs) o.destroy(); this.panelObjs = [];
    if (this.panelKeys) { this.input.keyboard!.off('keydown', this.panelKeys); this.panelKeys = null; }
    this.P(this.add.rectangle(0, 0, 640, 360, 0x000000, 0.55).setOrigin(0).setInteractive());
    this.P(panel(this, 160, 70, 320, 200));
    this.P(text(this, 320, 80, 'CARICA PARTITA', { tint: C.gold }).setOrigin(0.5, 0));
    SaveManager.list().forEach(({ slot, data }, i) => {
      const lab = data ? `Slot ${slot}: ${data.name} — ${fmtMin(data.minutes)} — ${mapName(data.mapId)}` : `Slot ${slot}: vuoto`;
      const b = button(this, 176, 104 + i * 34, 288, lab, () => { if (!data) return; this.closePanel(); SaveManager.load(slot); this.scene.stop('Map'); this.scene.get('Map').scene.start('Loading', { mapId: GameState.d.mapId, fromSave: true }); }, { h: 26 });
      this.panelObjs.push(b.bg, b.t);
    });
    const b = button(this, 270, 236, 100, 'Indietro', () => { this.closePanel(); this.toggle('pause'); });
    this.panelObjs.push(b.bg, b.t);
    this.keys(() => {});
  }
  buildSave() {
    this.P(this.add.rectangle(0, 0, 640, 360, 0x000000, 0.45).setOrigin(0).setInteractive());
    this.P(panel(this, 160, 70, 320, 200));
    this.P(text(this, 320, 80, GameState.dream ? 'SEDERSI A RIPRENDERE FIATO' : 'SALVA', { tint: C.gold }).setOrigin(0.5, 0));
    SaveManager.list().forEach(({ slot, data }, i) => {
      const lab = data ? `Slot ${slot}: ${data.name} — ${fmtMin(data.minutes)}${slot === GameState.d.slot ? ' (attuale)' : ''}` : `Slot ${slot}: vuoto`;
      const b = button(this, 176, 104 + i * 34, 288, lab, () => { SaveManager.save(slot, 'manuale'); AudioManager.sfx('save'); this.closePanel(); }, { h: 26 });
      this.panelObjs.push(b.bg, b.t);
    });
    const b = button(this, 270, 236, 100, 'Non ora', () => this.closePanel());
    this.panelObjs.push(b.bg, b.t);
    if ((window as any).__auto) this.time.delayedCall(50, () => { SaveManager.save(GameState.d.slot, 'manuale'); this.closePanel(); });
    this.keys((ev) => { const n = ['Digit1', 'Digit2', 'Digit3'].indexOf(ev.code); if (n >= 0) { SaveManager.save(n + 1, 'manuale'); AudioManager.sfx('save'); this.closePanel(); } if (ev.code === 'Enter' || ev.code === 'KeyE') { SaveManager.save(GameState.d.slot, 'manuale'); AudioManager.sfx('save'); this.closePanel(); } });
  }
}
export function fmtMin(m: number) { return Clock.fmt(m); }
export function mapName(id: string) { return id === 'map01_casa' ? 'Casa' : id.startsWith('map01') ? 'Garbatella' : id; }
