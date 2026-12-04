// Editor del personaggio: tutte le categorie del documento, anteprima animata che cammina e si gira,
// ritratto per i dialoghi, anteprima "armatura" del Sogno, scelta "con chi vivi" e nomi.
import Phaser from 'phaser';
import { GameState, Household } from '../systems/GameState';
import { AudioManager } from '../systems/AudioManager';
import { bakeCharacter, bakePortrait, bakePlayer } from '../systems/PlayerTexture';
import { SaveManager } from '../systems/SaveManager';
import { DATA } from '../systems/Data';
import { DEFAULT_PLAYER, SKIN, HAIR, EYES, DIR8 } from '../art/character.js';
import { panel, text, button, C } from '../ui/widgets';

type Row = { label: string; get: () => any; set: (v: any) => void; opts: any[]; show?: (v: any) => string; visible?: () => boolean; kind?: 'name' | 'toggle' };
const COLORS = ['#d8d0c0', '#f4f4f4', '#2a2a2a', '#c83a3a', '#3a5ac8', '#3a8a4a', '#e8c040', '#8a4ac8', '#e87a2a', '#6a4a3a', '#3a5a8a', '#4a5a3a', '#e87aa8', '#7a7a8a'];
const COLOR_NAMES: Record<string, string> = { '#d8d0c0': 'panna', '#f4f4f4': 'bianco', '#2a2a2a': 'nero', '#c83a3a': 'rosso', '#3a5ac8': 'blu', '#3a8a4a': 'verde', '#e8c040': 'giallo', '#8a4ac8': 'viola', '#e87a2a': 'arancio', '#6a4a3a': 'marrone', '#3a5a8a': 'jeans', '#4a5a3a': 'oliva', '#e87aa8': 'rosa', '#7a7a8a': 'grigio', '#e8e8e8': 'bianco', '#d8d0c1': 'panna' };
const nice = (v: any) => (typeof v === 'boolean' ? (v ? 'sì' : 'no') : String(v).startsWith('#') ? COLOR_NAMES[v] ?? v : String(v).replace(/_/g, ' '));
const HOUSE: { id: Household; label: string }[] = [
  { id: 'solo', label: 'Da solo' }, { id: 'compagno', label: 'Con la compagna o il compagno' }, { id: 'figli', label: 'Con i figli' },
  { id: 'coinquilini', label: 'Con coinquilini' }, { id: 'genitore', label: 'Con un genitore anziano' },
];

export class CharacterEditorScene extends Phaser.Scene {
  look: any; name = 'Eroe'; household: Household[] = ['solo']; names: Record<string, string> = {};
  tab = 0; row = 0; dream = true;
  rows: Row[] = []; rowObjs: Phaser.GameObjects.GameObject[] = [];
  preview!: Phaser.GameObjects.Sprite; portrait!: Phaser.GameObjects.Image;
  dirIdx = 0; frame = 0; editing: string | null = null; tabBtns: any[] = [];
  constructor() { super('CharacterEditor'); }
  create() {
    this.look = structuredClone(GameState.d.look ?? DEFAULT_PLAYER);
    this.name = GameState.d.name === 'Eroe' ? '' : GameState.d.name;
    this.household = [...GameState.d.household];
    this.names = { ...GameState.d.names };
    this.cameras.main.fadeIn(400);
    this.add.rectangle(0, 0, 640, 360, 0x1e1a2e).setOrigin(0);
    for (let i = 0; i < 40; i++) this.add.image(Phaser.Math.Between(0, 640), Phaser.Math.Between(0, 360), 'fx_pixel').setAlpha(0.15).setTint(0xf4d860);
    this.add.bitmapText(320, 8, 'font_gold', 'CREA IL TUO EROE', 22).setOrigin(0.5, 0).setScale(0.8);
    // anteprima
    panel(this, 12, 36, 196, 280);
    this.add.image(110, 230, 'fx_shadow').setScale(3).setAlpha(0.5);
    this.add.ellipse(110, 232, 110, 34, 0xf4d860, 0.08);
    this.preview = this.add.sprite(110, 232, '__DEFAULT').setOrigin(0.5, 53 / 56).setScale(3);
    this.add.nineslice(78, 248, 'frame_slot_gold', undefined, 64, 64, 6, 6, 6, 6).setOrigin(0);
    this.portrait = this.add.image(110, 280, '__DEFAULT').setScale(1.2);
    button(this, 20, 44, 84, 'Sogno', () => { this.dream = true; this.refresh(); });
    button(this, 116, 44, 84, 'Realtà', () => { this.dream = false; this.refresh(); });
    this.add.bitmapText(110, 70, 'font', 'Nel Sogno: armatura', 11).setOrigin(0.5).setTint(C.dim);
    // schede
    panel(this, 218, 36, 410, 280);
    const tabs = ['Corpo', 'Viso', 'Capelli', 'Vestiti', 'Casa e nomi'];
    this.tabBtns = tabs.map((t, i) => button(this, 226 + i * 80, 44, 76, t, () => { this.tab = i; this.row = 0; this.buildRows(); }));
    button(this, 226, 324, 100, 'Casuale', () => this.randomize());
    button(this, 486, 324, 140, 'Inizia la leggenda', () => this.finish());
    this.add.bitmapText(340, 330, 'font', '↑↓ voce · ←→ cambia · Q/R scheda', 11).setTint(C.dim);
    this.input.keyboard!.on('keydown', (ev: KeyboardEvent) => this.key(ev));
    this.time.addEvent({ delay: 130, loop: true, callback: () => this.animate() });
    this.time.addEvent({ delay: 2200, loop: true, callback: () => { this.dirIdx = (this.dirIdx + 1) % 8; } });
    this.buildRows();
    this.refresh();
    AudioManager.play('realm01_casa');
  }
  get L() { return this.look; }
  defs(): Row[][] {
    const L = this.look;
    const opt = (label: string, path: string, opts: any[], visible?: () => boolean): Row => ({
      label, opts, visible,
      get: () => path.split('.').reduce((o, k) => o?.[k], L),
      set: (v) => { const ks = path.split('.'); let o = L; for (const k of ks.slice(0, -1)) o = o[k] ??= {}; o[ks.at(-1)!] = v; },
    });
    const nameRow = (label: string, id: string, def: string, visible?: () => boolean): Row => ({ label, kind: 'name', opts: [], visible, get: () => (id === '__me' ? this.name : this.names[id] ?? def), set: (v) => { if (id === '__me') this.name = v; else this.names[id] = v; } });
    const houseRow = (h: typeof HOUSE[0]): Row => ({
      label: h.label, kind: 'toggle', opts: [false, true],
      get: () => this.household.includes(h.id),
      set: (v) => {
        if (h.id === 'solo') { this.household = v ? ['solo'] : this.household.filter((x) => x !== 'solo'); }
        else { this.household = this.household.filter((x) => x !== h.id && x !== 'solo'); if (v) this.household.push(h.id); }
        if (!this.household.length) this.household = ['solo'];
      },
    });
    const has = (h: Household) => () => this.household.includes(h);
    const dn = (id: string) => DATA.characters[id]?.name ?? id;
    return [
      [opt('Genere', 'genere', ['uomo', 'donna']), opt('Altezza', 'altezza', [0, 1, 2, 3, 4]), opt('Corporatura', 'corporatura', ['magra', 'media', 'robusta', 'atletica', 'in_carne']),
        opt('Carnagione', 'pelle', SKIN.map((_s: string, i: number) => i))],
      [opt('Forma del viso', 'viso', ['tonda', 'ovale', 'squadrata', 'allungata', 'cuore']), opt('Occhi: forma', 'occhi.forma', ['tondi', 'a_mandorla', 'allungati']),
        opt('Occhi: dimensione', 'occhi.dim', ['piccoli', 'medi', 'grandi']), opt('Occhi: colore', 'occhi.colore', Object.keys(EYES)),
        opt('Occhiali', 'occhiali', ['nessuno', 'tondi', 'squadrati', 'da_sole']), opt('Naso', 'naso', ['piccolo', 'medio', 'pronunciato', 'aquilino', 'patata']),
        opt('Bocca', 'bocca', ['sottile', 'media', 'carnosa']), opt('Espressione', 'espressione', ['sorriso', 'seria', 'stanca'])],
      [opt('Taglio', 'capelli.taglio', ['corti', 'medi', 'lunghi', 'raccolti', 'ricci', 'coda', 'caschetto', 'rasati', 'stempiato', 'calvo']),
        opt('Colore', 'capelli.colore', Object.keys(HAIR)), opt('Barba', 'barba', ['nessuna', 'corta', 'lunga', 'pizzetto']), opt('Baffi', 'baffi', [false, true])],
      [opt('Sopra', 'sopra.tipo', ['tshirt', 'polo', 'camicia', 'felpa', 'maglione', 'canottiera']), opt('  colore', 'sopra.colore', COLORS),
        opt('Sotto', 'sotto.tipo', ['jeans', 'pantaloni', 'pantaloncini', 'gonna', 'tuta']), opt('  colore', 'sotto.colore', COLORS),
        opt('Scarpe', 'scarpe.tipo', ['sneakers', 'scarpe', 'stivali']), opt('  colore', 'scarpe.colore', COLORS),
        opt('Giacca', 'giacca.tipo', ['nessuna', 'giubbotto', 'cappotto', 'gilet', 'blazer']), opt('  colore', 'giacca.colore', COLORS),
        opt('Zaino', 'accessori.zaino', [false, true]), opt('Borsa', 'accessori.borsa', [false, true]), opt('Cappello', 'accessori.cappello', ['nessuno', 'berretto', 'coppola', 'cappellino'])],
      [nameRow('Il tuo nome', '__me', ''), ...HOUSE.map(houseRow),
        nameRow('  Nome compagna/o', 'compagno', dn('compagno'), has('compagno')),
        nameRow('  Nome del primo figlio', 'figlio_1', dn('figlio_1'), has('figli')), nameRow('  Nome del secondo figlio', 'figlio_2', dn('figlio_2'), has('figli')),
        nameRow('  Nome coinquilina/o', 'coinquilino', dn('coinquilino'), has('coinquilini')), nameRow('  Nome del genitore', 'genitore', dn('genitore'), has('genitore'))],
    ];
  }
  buildRows() {
    for (const o of this.rowObjs) o.destroy();
    this.rowObjs = [];
    this.tabBtns.forEach((b, i) => (i === this.tab ? b.t.setTint(C.gold) : b.t.clearTint()));
    this.rows = this.defs()[this.tab].filter((r) => !r.visible || r.visible());
    this.row = Math.min(this.row, this.rows.length - 1);
    const y0 = 70, lh = this.rows.length > 10 ? 20 : 22;
    this.rows.forEach((r, i) => {
      const y = y0 + i * lh;
      const sel = i === this.row;
      const bg = this.add.rectangle(226, y - 2, 394, lh - 2, 0xf4d860, sel ? 0.14 : 0).setOrigin(0).setInteractive({ useHandCursor: true });
      bg.on('pointerdown', () => { this.row = i; if (r.kind === 'name') this.startEdit(); else if (r.kind === 'toggle') this.change(1); this.buildRows(); });
      const lab = text(this, 234, y + 2, r.label, { tint: sel ? C.gold : C.cream });
      let val: string;
      if (r.kind === 'name') val = (r.get() || '…') + (this.editing === r.label ? '_' : '');
      else if (r.kind === 'toggle') val = r.get() ? '[✓]' : '[ ]';
      else val = r.label === 'Carnagione' ? `tono ${r.get() + 1}` : r.label === 'Altezza' ? ['bassa', 'medio-bassa', 'media', 'medio-alta', 'alta'][r.get()] : nice(r.get());
      const vx = 520;
      const v = text(this, vx, y + 2, val, { tint: C.cream }).setOrigin(0.5, 0);
      this.rowObjs.push(bg, lab, v);
      if (!r.kind) {
        const l = text(this, vx - 74, y + 2, '<', { tint: C.gold }).setInteractive({ useHandCursor: true });
        const rr = text(this, vx + 70, y + 2, '>', { tint: C.gold }).setInteractive({ useHandCursor: true });
        l.on('pointerdown', (_p: any, _x: any, _y: any, ev: any) => { ev?.stopPropagation?.(); this.row = i; this.change(-1); });
        rr.on('pointerdown', (_p: any, _x: any, _y: any, ev: any) => { ev?.stopPropagation?.(); this.row = i; this.change(1); });
        this.rowObjs.push(l, rr);
        if (String(r.get()).startsWith('#') || r.label === 'Carnagione' || r.label === 'Colore' || r.label === 'Occhi: colore') {
          const hexc = r.label === 'Carnagione' ? SKIN[r.get()] : r.label === 'Colore' ? HAIR[r.get()] : r.label === 'Occhi: colore' ? EYES[r.get()] : r.get();
          this.rowObjs.push(this.add.rectangle(vx + 48, y + 2, 10, 10, Phaser.Display.Color.HexStringToColor(hexc).color).setOrigin(0).setStrokeStyle(1, 0x000000));
        }
      }
    });
    if (this.tab === 4) this.rowObjs.push(text(this, 234, 300, 'Le scelte si combinano; «Da solo» esclude le altre.', { tint: C.dim, font: 'font' }));
  }
  change(d: number) {
    const r = this.rows[this.row]; if (!r) return;
    if (r.kind === 'name') { this.startEdit(); return; }
    const i = r.opts.findIndex((o) => o === r.get());
    r.set(r.opts[(i + d + r.opts.length) % r.opts.length]);
    AudioManager.sfx('select');
    this.buildRows(); this.refresh();
  }
  startEdit() { const r = this.rows[this.row]; this.editing = r.label; this.buildRows(); }
  key(ev: KeyboardEvent) {
    if (this.editing) {
      const r = this.rows.find((x) => x.label === this.editing)!;
      let v = String(r.get() ?? '');
      if (ev.key === 'Enter' || ev.key === 'Escape' || ev.key === 'Tab') { this.editing = null; }
      else if (ev.key === 'Backspace') v = v.slice(0, -1);
      else if (ev.key.length === 1 && v.length < 14 && /[\p{L} '\-.]/u.test(ev.key)) v += ev.key;
      r.set(v); AudioManager.blip(420, 'square'); this.buildRows(); ev.preventDefault?.(); return;
    }
    if (ev.code === 'ArrowDown' || ev.code === 'KeyS') { this.row = (this.row + 1) % this.rows.length; AudioManager.sfx('select'); this.buildRows(); }
    if (ev.code === 'ArrowUp' || ev.code === 'KeyW') { this.row = (this.row - 1 + this.rows.length) % this.rows.length; AudioManager.sfx('select'); this.buildRows(); }
    if (ev.code === 'ArrowLeft' || ev.code === 'KeyA') this.change(-1);
    if (ev.code === 'ArrowRight' || ev.code === 'KeyD') this.change(1);
    if (ev.code === 'Enter' || ev.code === 'KeyE' || ev.code === 'Space') { const r = this.rows[this.row]; if (r?.kind) this.change(1); }
    if (ev.code === 'KeyQ') { this.tab = (this.tab + 4) % 5; this.row = 0; this.buildRows(); }
    if (ev.code === 'KeyR' || ev.code === 'Tab') { this.tab = (this.tab + 1) % 5; this.row = 0; this.buildRows(); ev.preventDefault?.(); }
  }
  randomize() {
    const pick = <T,>(a: T[]) => a[Math.floor(Math.random() * a.length)];
    for (const tab of this.defs().slice(0, 4)) for (const r of tab) if (!r.kind) r.set(pick(r.opts));
    if (this.look.genere === 'donna') { this.look.barba = 'nessuna'; this.look.baffi = false; }
    AudioManager.sfx('whoosh'); this.buildRows(); this.refresh();
  }
  refresh() {
    bakeCharacter(this, 'editor_char', this.look, this.dream);
    bakePortrait(this, 'editor_portrait', this.look, this.dream, this.dream ? '#3a2e4a' : '#5a5a64');
    this.preview.setTexture('editor_char', 0);
    this.portrait.setTexture('editor_portrait');
    this.animate();
  }
  animate() {
    const dirs = ['S', 'SE', 'E', 'NE', 'N', 'NW', 'W', 'SW'];
    const [row, flip] = (DIR8 as any)[dirs[this.dirIdx]];
    this.frame = (this.frame + 1) % 4;
    this.preview.setFrame(row * 10 + 1 + this.frame).setFlipX(flip);
  }
  finish() {
    GameState.d.look = structuredClone(this.look);
    GameState.d.name = this.name.trim() || 'Eroe';
    GameState.d.household = [...this.household];
    GameState.d.names = Object.fromEntries(Object.entries(this.names).filter(([, v]) => v && v.trim()));
    GameState.setMode('sogno');
    bakePlayer(this);
    SaveManager.save(GameState.d.slot, 'auto');
    AudioManager.sfx('confirm'); AudioManager.stop(0.8);
    this.cameras.main.fadeOut(700, 0, 0, 0);
    this.time.delayedCall(720, () => this.scene.start('Loading', { mapId: 'map01_casa', spawn: 'inizio' }));
  }
}
