// Scena di gioco: mappa isometrica generata da file dati, depth sorting, collisioni,
// trasparenza degli edifici, movimento a 8 direzioni o clic con A*, NPC, uscite,
// ciclo giorno-notte e atmosfera del sogno.
import Phaser from 'phaser';
import { tileToWorld, worldToTile, screenVecToTile, dirFromScreen, Dir8 } from '../utils/iso';
import { findPath } from '../utils/pathfinding';
import { Actor, sliceCharSheet } from '../entities/Actor';
import { Npc } from '../entities/Npc';
import { Building } from '../entities/Building';
import { GameState } from '../systems/GameState';
import { Clock } from '../systems/Clock';
import { DialogueManager, cond } from '../systems/DialogueManager';
import { AudioManager } from '../systems/AudioManager';
import { SaveManager } from '../systems/SaveManager';
import { Inventory } from '../systems/Inventory';
import { DATA } from '../systems/Data';
import { bus } from '../systems/Events';
import { mix } from '../art/raster.js';
import { bakePlayer, bakePortrait } from '../systems/PlayerTexture';

const WALK = 2.6, RUN = 4.4; // tile/secondo
const R = 0.22;

interface Interact { id: string; x: number; y: number; w: number; h: number; cursor: string; save?: boolean; activeIf?: any }

export class MapScene extends Phaser.Scene {
  mapId = '';
  meta: any;
  W = 0; H = 0;
  grid!: Uint8Array;
  player!: Actor;
  npcs = new Map<string, Npc>();
  buildings: Building[] = [];
  props = new Map<string, { img: Phaser.GameObjects.Image | Phaser.GameObjects.Sprite; data: any; glow?: Phaser.GameObjects.Image }>();
  interactions: Interact[] = [];
  exits: any[] = [];
  triggers: any[] = [];
  path: [number, number][] = [];
  pathAction: (() => void) | null = null;
  keys!: Record<string, Phaser.Input.Keyboard.Key>;
  overlay!: Phaser.GameObjects.Rectangle;
  gold!: Phaser.GameObjects.Rectangle;
  dreamFx: Phaser.GameObjects.GameObject[] = [];
  zone = '';
  locked = 0;
  uiOpen = false;
  trail: { x: number; y: number }[] = [];
  focus: { kind: 'npc' | 'obj'; id: string; label: string } | null = null;
  hover: { kind: 'npc' | 'obj'; id: string } | null = null;
  useItem: string | null = null;
  stepT = 0;
  padPrev: Record<string, boolean> = {};
  lampGlows: Phaser.GameObjects.Image[] = [];
  sparkles = new Map<string, Phaser.GameObjects.Particles.ParticleEmitter>();
  exitCooldown = 0;

  constructor() { super('Map'); }

  init(data: { mapId: string; spawn?: string; fromSave?: boolean }) {
    this.mapId = data.mapId;
    this.npcs = new Map(); this.buildings = []; this.props = new Map(); this.interactions = []; this.exits = []; this.triggers = [];
    this.path = []; this.trail = []; this.dreamFx = []; this.lampGlows = []; this.sparkles = new Map(); this.locked = 0; this.zone = ''; this.focus = null;
    (this as any).spawnName = data.spawn; (this as any).fromSave = data.fromSave;
  }

  create() {
    const raw = this.cache.json.get('map:' + this.mapId);
    const prop = (o: any) => JSON.parse(o.properties.find((p: any) => p.name === 'data').value);
    this.meta = prop(raw);
    this.W = raw.width; this.H = raw.height;
    GameState.d.mapId = this.mapId;

    // terreno: layer di tile isometrici standard
    const map = this.make.tilemap({ key: 'map:' + this.mapId });
    const ts = map.addTilesetImage('terreno', 'tiles')!;
    map.createLayer('terreno', ts, -32, 0)!.setDepth(-100000);
    map.createLayer('strade', ts, -32, 0)!.setDepth(-99999);
    const coll = raw.layers.find((l: any) => l.name === 'collisione').data as number[];
    this.grid = Uint8Array.from(coll);

    const layer = (n: string) => (raw.layers.find((l: any) => l.name === n)?.objects ?? []).map(prop);
    for (const b of layer('edifici')) this.buildings.push(new Building(this, b));
    for (const p of layer('oggetti')) {
      if (p.household && !GameState.has(p.household)) continue;
      this.addProp(p);
      if (p.household && p.blocking) this.blockRect(p.x, p.y, p.fw, p.fd, 1);
    }
    for (const n of layer('npc')) {
      if (n.activeIf && !cond(n.activeIf)) continue;
      if (GameState.flag(`npc_nascosto_${n.id}`)) continue;
      this.spawnNpc(n);
    }
    this.interactions = layer('interazioni').map((i: any) => ({ w: 1, h: 1, ...i }));
    this.exits = layer('uscite');
    this.triggers = layer('trigger');

    // stato persistente del mondo
    if (GameState.flag('portone_aperto')) this.openGate(true);
    for (const id of ['gatto']) if (GameState.flag('segue_' + id)) { const n = this.npcs.get(id); if (n) n.follow = true; }

    // giocatore
    this.ensurePlayerTexture();
    const spawn = (this as any).fromSave ? null : this.meta.spawns[(this as any).spawnName ?? 'inizio'];
    const pos = spawn ? { x: spawn[0] + 0.5, y: spawn[1] + 0.5, dir: spawn[2] } : GameState.d.pos;
    this.player = new Actor(this, 'player', pos.x, pos.y);
    this.player.face((pos.dir ?? 'S') as Dir8);
    for (const n of this.npcs.values()) if (GameState.flag('segue_' + n.id)) { n.follow = true; n.tx = pos.x - 0.6; n.ty = pos.y + 0.4; n.sync(); }

    // camera
    const cam = this.cameras.main;
    const bx = -this.H * 32 - 64, bw = (this.W + this.H) * 32 + 128;
    cam.setBounds(bx, -260, bw, (this.W + this.H) * 16 + 360);
    cam.startFollow(this.player.sprite, true, 0.12, 0.12);
    cam.setRoundPixels(true);
    cam.setBackgroundColor(this.meta.interior ? '#140e18' : '#87a8c8');

    // luce del giorno
    this.overlay = this.add.rectangle(0, 0, 640, 360, 0xffffff).setOrigin(0).setScrollFactor(0).setDepth(900000).setBlendMode(Phaser.BlendModes.MULTIPLY);
    this.gold = this.add.rectangle(0, 0, 640, 360, 0xffb050).setOrigin(0).setScrollFactor(0).setDepth(900001).setBlendMode(Phaser.BlendModes.ADD).setAlpha(0);
    if (!this.meta.interior) this.sky();
    this.setupDreamFx();

    // input
    const kb = this.input.keyboard!;
    this.keys = kb.addKeys('W,A,S,D,UP,DOWN,LEFT,RIGHT,SHIFT,E,SPACE,ENTER,I,M,TAB,ESC,F9') as any;
    kb.addCapture('TAB,SPACE,UP,DOWN,LEFT,RIGHT');
    kb.on('keydown', (ev: KeyboardEvent) => this.onKey(ev));
    this.input.on('pointerdown', (p: Phaser.Input.Pointer) => this.onClick(p));
    this.input.on('pointermove', (p: Phaser.Input.Pointer) => this.onHover(p));

    // ponte verso il gestore dei dialoghi
    DialogueManager.setWorld({ run: (cmd: string, arg: any) => this.worldCmd(cmd, arg) });
    const offs = [
      bus.on('ui:open', () => { this.uiOpen = true; }), bus.on('ui:close', () => { this.uiOpen = false; }),
    ];
    const onSbrocco = () => this.sbrocco();
    const onUse = (item: string) => this.beginUse(item);
    const onMode = () => this.applyMode();
    bus.on('sbrocco', onSbrocco); bus.on('inventory:use', onUse); bus.on('mode', onMode);
    this.events.once('shutdown', () => { bus.off('sbrocco', onSbrocco); bus.off('inventory:use', onUse); bus.off('mode', onMode); bus.off('ui:open'); bus.off('ui:close'); DialogueManager.setWorld(null); void offs; });

    // ingresso nella mappa
    Clock.running = true;
    this.applyMode();
    this.cameras.main.fadeIn(500, 10, 6, 16);
    bus.emit('map:enter', this.mapId, this.meta);
    this.updateZone(true);
    if (!(this as any).fromSave) SaveManager.save();
    this.time.delayedCall(50, () => this.onEnter());
  }

  async onEnter() {
    // primo ingresso nel gioco: scena d'apertura; primo ingresso nel reame: titolo
    if (this.mapId === 'map01_casa' && !GameState.flag('intro_vista')) {
      GameState.setFlag('intro_vista');
      await DialogueManager.event('intro');
    } else if (!this.meta.interior && GameState.dream && !GameState.d.realmsVisited.includes(this.meta.realm)) {
      GameState.d.realmsVisited.push(this.meta.realm);
      AudioManager.play(this.meta.music);
      await this.worldCmd('realm_title', { big: true });
      await DialogueManager.event('ingresso_reame_' + this.meta.realm);
    } else if (!this.meta.interior && GameState.dream) {
      bus.emit('ui:realm_title', { big: false, realm: this.meta.realm });
    }
  }

  // ------------------------------------------------------------------ costruzione
  ensurePlayerTexture() {
    const key = 'player';
    if (this.textures.exists(key) && (this.textures.get(key) as any).__mode === GameState.d.mode) return;
    bakePlayer(this);
    bakePortrait(this, 'portrait:protagonista', GameState.d.look, GameState.dream, '#3a4a6a');
  }
  addProp(p: any) {
    const meta = this.cache.json.get('propsMeta')[p.key];
    const T = tileToWorld(p.x, p.y);
    const C = tileToWorld(p.x + p.fw / 2, p.y + p.fd / 2);
    let img: any;
    if (meta.frames > 1) {
      const k = 'p:' + p.key;
      if (!this.anims.exists(k + '-a')) {
        const tex = this.textures.get(k);
        for (let i = 0; i < meta.frames; i++) if (!tex.has(String(i))) tex.add(i, 0, i * meta.w, 0, meta.w, meta.h);
        this.anims.create({ key: k + '-a', frames: Array.from({ length: meta.frames }, (_, i) => ({ key: k, frame: i })), frameRate: 3, repeat: -1, yoyo: true });
      }
      img = this.add.sprite(Math.round(T.x - meta.ox), Math.round(T.y - meta.oy), k, 0).setOrigin(0, 0).play(k + '-a');
    } else img = this.add.image(Math.round(T.x - meta.ox), Math.round(T.y - meta.oy), 'p:' + p.key).setOrigin(0, 0);
    img.setDepth(meta.flat ? C.y - 8 : C.y);
    let glow: Phaser.GameObjects.Image | undefined;
    if (meta.glow) {
      glow = this.add.image(img.x, img.y, 'p:' + p.key + '_glow').setOrigin(0, 0).setBlendMode(Phaser.BlendModes.ADD).setDepth(C.y + 1).setAlpha(0);
      this.lampGlows.push(glow);
    }
    this.props.set(p.id, { img, data: p, glow });
    return img;
  }
  blockRect(x: number, y: number, w: number, d: number, v: number) {
    for (let j = Math.floor(y); j < Math.ceil(y + d); j++) for (let i = Math.floor(x); i < Math.ceil(x + w); i++) if (i >= 0 && j >= 0 && i < this.W && j < this.H) this.grid[j * this.W + i] = v;
  }
  spawnNpc(n: any) {
    let key = 'c:' + n.id;
    if (n.id === 'gatto') key = 'cat';
    const npc = new Npc(this, key, n);
    if (n.id === 'gatto') { npc.animal = true; npc.sprite.setOrigin(0.5, 1); npc.speed = 2.4; }
    if (n.sleeping && !GameState.flag('svegli_' + n.id)) { npc.sprite.setAngle(-90).setOrigin(0.5, 0.75); }
    this.npcs.set(n.id, npc);
    return npc;
  }
  openGate(instant = false) {
    for (const [id, p] of this.props) if (p.data.type === 'cancello_chiuso') {
      const d = { ...p.data, type: 'cancello_aperto', key: 'cancello_aperto', id: id + '_aperto' };
      p.img.setVisible(false);
      this.blockRect(p.data.x, p.data.y, p.data.fw, p.data.fd, 0);
      const img = this.addProp(d);
      if (!instant) { img.setAlpha(0); this.tweens.add({ targets: img, alpha: 1, duration: 600 }); AudioManager.sfx('door'); }
    }
    const g = this.npcs.get('guardiano');
    if (g && !instant) { /* il guardiano si sposta di lato */ }
    if (g && instant) { g.tx = 25.6; g.ty = 20.5; g.home = { x: 25.6, y: 20.5 }; g.sync(); }
  }

  sky() {
    // cielo dipinto e foschia all'orizzonte (dietro la mappa)
    const g = this.add.graphics().setScrollFactor(0.2).setDepth(-200000);
    const top = this.dreamCol('#f4b0a0', '#a8c0d8'), bot = this.dreamCol('#ffe0b0', '#d8e0e8');
    for (let i = 0; i < 40; i++) { g.fillStyle(Phaser.Display.Color.HexStringToColor(mix(top, bot, i / 39)).color, 1); g.fillRect(-4000, -1400 + i * 40, 12000, 41); }
  }
  dreamCol(a: string, b: string) { return GameState.dream ? a : b; }

  setupDreamFx() {
    for (const o of this.dreamFx) o.destroy();
    this.dreamFx = [];
    const dream = GameState.dream;
    if (this.meta.interior) {
      if (dream) {
        const e = this.add.particles(0, 0, 'fx_dust', { x: { min: 0, max: 640 }, y: { min: 0, max: 360 }, lifespan: 6000, speedY: { min: -6, max: -2 }, speedX: { min: -3, max: 3 }, alpha: { start: 0, end: 0, ease: (t: number) => Math.sin(t * Math.PI) * 0.9 } as any, frequency: 260, blendMode: 'ADD' }).setScrollFactor(0).setDepth(900002);
        this.dreamFx.push(e);
      }
      return;
    }
    if (dream) {
      // polvere luminosa, petali e foglie, raggi di sole
      const dust = this.add.particles(0, 0, 'fx_dust', { x: { min: -20, max: 660 }, y: { min: -10, max: 370 }, lifespan: 7000, speedX: { min: 4, max: 12 }, speedY: { min: -6, max: 2 }, scale: { min: 0.6, max: 1.2 }, alpha: { start: 0, end: 0, ease: (t: number) => Math.sin(t * Math.PI) } as any, frequency: 90, blendMode: 'ADD' }).setScrollFactor(0).setDepth(900003);
      const petals = this.add.particles(0, 0, 'fx_petal', { x: { min: -40, max: 200 }, y: { min: -20, max: 200 }, lifespan: 9000, speedX: { min: 18, max: 34 }, speedY: { min: 6, max: 14 }, rotate: { min: 0, max: 360 }, frequency: 700, alpha: 0.9 }).setScrollFactor(0).setDepth(900004);
      const leaves = this.add.particles(0, 0, 'fx_leaf', { x: { min: -40, max: 300 }, y: { min: -20, max: 100 }, lifespan: 10000, speedX: { min: 12, max: 26 }, speedY: { min: 8, max: 16 }, rotate: { min: 0, max: 360 }, frequency: 1400 }).setScrollFactor(0).setDepth(900004);
      this.dreamFx.push(dust, petals, leaves);
      for (let i = 0; i < 4; i++) {
        const ray = this.add.image(80 + i * 160, -20, 'fx_ray').setOrigin(0.5, 0).setScrollFactor(0).setDepth(900002).setBlendMode(Phaser.BlendModes.ADD).setAngle(-22).setScale(1.4, 2.2).setAlpha(0.18);
        this.tweens.add({ targets: ray, alpha: { from: 0.08, to: 0.26 }, duration: 3000 + i * 700, yoyo: true, repeat: -1, ease: 'Sine.easeInOut' });
        this.dreamFx.push(ray);
      }
      // stendardi tra i balconi
      for (const [x0, y0, x1, y1] of this.meta.banners) {
        const a = tileToWorld(x0, y0), b = tileToWorld(x1, y1);
        const img = this.add.image((a.x + b.x) / 2, (a.y + b.y) / 2 - 70, 'p:stendardo_' + (1 + ((x0 + y0) % 3))).setDepth((a.y + b.y) / 2 + 400).setOrigin(0.5, 0);
        img.setRotation(Math.atan2(b.y - a.y, b.x - a.x)).setScale(Math.hypot(b.x - a.x, b.y - a.y) / 140, 1);
        this.tweens.add({ targets: img, scaleY: { from: 0.92, to: 1.05 }, duration: 1400, yoyo: true, repeat: -1, ease: 'Sine.easeInOut' });
        this.dreamFx.push(img);
      }
    }
    // piccioni nelle piazze (stormi maestosi nel sogno)
    for (const [px, py] of this.meta.pigeons ?? []) {
      for (let k = 0; k < 5; k++) {
        const w = tileToWorld(px + Math.random() * 3, py + Math.random() * 2);
        const s = this.add.sprite(w.x, w.y, 'pigeon', 0).setOrigin(0.5, 1).setDepth(w.y);
        s.play('pigeon-walk'); s.setFlipX(Math.random() < 0.5);
        (s as any).home = { x: w.x, y: w.y };
        this.dreamFx.push(s);
      }
    }
    // rondoni in volo
    for (let k = 0; k < 6; k++) {
      const s = this.add.sprite(Math.random() * 640, 20 + Math.random() * 80, 'swift', 0).setScrollFactor(0.3).setDepth(900005).play('swift-fly');
      this.tweens.add({ targets: s, x: s.x + 700, duration: 9000 + Math.random() * 6000, repeat: -1, delay: Math.random() * 4000, onRepeat: () => { s.y = 20 + Math.random() * 80; s.x = -60; } });
      this.dreamFx.push(s);
    }
  }

  applyMode() {
    this.ensurePlayerTexture();
    if (this.player) this.player.setKey('player');
    if (GameState.dream) { AudioManager.ambient(false); AudioManager.play(this.music()); }
    else { AudioManager.stop(); AudioManager.ambient(true); }
    this.setupDreamFx();
  }
  music() {
    if (this.meta.interior) return this.meta.music;
    const late = Clock.minutes >= Clock.parse('07:50') && !GameState.flag('capitolo_finito');
    return late ? 'realm01_tension' : this.meta.music;
  }

  // ------------------------------------------------------------------ luce
  lighting() {
    const m = Clock.minutes;
    const K: [number, string, number, number][] = [
      [0, '#22306a', 0.62, 1], [300, '#2a3a7a', 0.58, 1], [390, '#ff9aa8', 0.3, 0.7], [450, '#ffc8a0', 0.18, 0.35],
      [540, '#ffffff', 0, 0], [1050, '#ffe0b0', 0.1, 0], [1140, '#ff9060', 0.32, 0.4], [1230, '#3a3a8a', 0.48, 0.9], [1320, '#1a2a6a', 0.6, 1], [1440, '#22306a', 0.62, 1],
    ];
    let i = 0; while (i < K.length - 2 && m >= K[i + 1][0]) i++;
    const [m0, c0, s0, l0] = K[i], [m1, c1, s1, l1] = K[i + 1];
    const t = Math.max(0, Math.min(1, (m - m0) / (m1 - m0)));
    let col = mix(c0, c1, t); let str = s0 + (s1 - s0) * t; const lights = l0 + (l1 - l0) * t;
    if (!GameState.dream) { col = mix(col, '#c8d8f0', 0.5); str = Math.max(str, 0.12); }
    if (this.meta.interior) str *= 0.45;
    this.overlay.fillColor = Phaser.Display.Color.HexStringToColor(mix('#ffffff', col, str)).color;
    this.gold.setAlpha(GameState.dream ? 0.07 + (lights > 0.2 ? 0.03 : 0) : 0);
    for (const b of this.buildings) b.setLight(lights * 0.85);
    for (const g of this.lampGlows) g.setAlpha(lights);
  }

  // ------------------------------------------------------------------ input
  get inputLocked() { return this.locked > 0 || DialogueManager.busy || this.uiOpen; }
  onKey(ev: KeyboardEvent) {
    AudioManager.unlock();
    if (DialogueManager.busy || this.locked) return;
    const k = ev.code;
    if (k === 'Escape' && this.useItem) { this.endUse(); return; }
    if (k === 'KeyI') bus.emit('ui:toggle', 'inventory');
    else if (k === 'KeyM') bus.emit('ui:toggle', 'map');
    else if (k === 'Tab') { ev.preventDefault(); bus.emit('ui:toggle', 'todo'); }
    else if (k === 'Escape') bus.emit('ui:toggle', 'pause');
    else if (k === 'F9') { GameState.setMode(GameState.dream ? 'realta' : 'sogno'); bus.emit('toast', GameState.dream ? 'Modalità: Sogno' : 'Modalità: Realtà (anteprima)'); }
    else if (!this.uiOpen && (k === 'KeyE' || k === 'Space' || k === 'Enter')) this.interact();
  }
  pointerTile(p: Phaser.Input.Pointer) { const wp = this.cameras.main.getWorldPoint(p.x, p.y); return { wp, ...worldToTile(wp.x, wp.y) }; }
  pick(p: Phaser.Input.Pointer): { kind: 'npc' | 'obj'; id: string } | null {
    const { wp, tx, ty } = this.pointerTile(p);
    for (const n of this.npcs.values()) {
      if (!n.sprite.visible) continue;
      const b = n.sprite.getBounds();
      if (b.contains(wp.x, wp.y)) return { kind: 'npc', id: n.id };
    }
    for (const it of this.activeInteractions()) {
      if (tx >= it.x - 0.3 && tx < it.x + it.w + 0.3 && ty >= it.y - 0.3 && ty < it.y + it.h + 0.3) return { kind: 'obj', id: it.id };
      // anche cliccando sul volume sopra il punto (oggetti alti)
      for (let up = 16; up <= 48; up += 16) { const t2 = worldToTile(wp.x, wp.y + up); if (t2.tx >= it.x && t2.tx < it.x + it.w && t2.ty >= it.y && t2.ty < it.y + it.h) return { kind: 'obj', id: it.id }; }
    }
    return null;
  }
  activeInteractions() { return this.interactions.filter((i) => !i.activeIf || cond(i.activeIf)); }
  onHover(p: Phaser.Input.Pointer) {
    if (this.inputLocked) return;
    const h = this.pick(p);
    this.hover = h;
    let c = 'default';
    if (this.useItem) c = 'use';
    else if (h?.kind === 'npc') c = 'talk';
    else if (h?.kind === 'obj') c = this.interactions.find((i) => i.id === h.id)?.cursor ?? 'eye';
    else {
      const { tx, ty } = this.pointerTile(p);
      if (this.exits.some((e) => tx >= e.rect[0] && tx < e.rect[0] + e.rect[2] && ty >= e.rect[1] && ty < e.rect[1] + e.rect[3])) c = 'exit';
    }
    bus.emit('cursor', c);
  }
  onClick(p: Phaser.Input.Pointer) {
    AudioManager.unlock();
    if (this.inputLocked || p.rightButtonDown()) { if (p.rightButtonDown() && this.useItem) this.endUse(); return; }
    const h = this.pick(p);
    if (h) {
      const target = h.kind === 'npc' ? this.npcs.get(h.id)! : null;
      const it = h.kind === 'obj' ? this.interactions.find((i) => i.id === h.id)! : null;
      const tx = target ? target.tx : it!.x + it!.w / 2, ty = target ? target.ty : it!.y + it!.h / 2;
      const act = () => (this.useItem ? this.applyUse(h) : this.interactWith(h));
      if (Math.hypot(this.player.tx - tx, this.player.ty - ty) < 1.7) act();
      else this.walkTo(tx, ty, act);
      return;
    }
    if (this.useItem) { this.endUse(); return; }
    const { tx, ty } = this.pointerTile(p);
    this.walkTo(tx, ty, null);
  }
  walkTo(tx: number, ty: number, then: (() => void) | null) {
    const p = findPath(this.grid, this.W, this.H, Math.floor(this.player.tx), Math.floor(this.player.ty), Math.floor(tx), Math.floor(ty));
    if (!p) { AudioManager.sfx('error'); return; }
    this.path = p.slice(1).map(([x, y]) => [x + 0.5, y + 0.5]);
    this.pathAction = then;
  }

  // ------------------------------------------------------------------ interazioni
  computeFocus() {
    let best: any = null, bd = 1.75;
    const facing = (tx: number, ty: number) => { const a = tileToWorld(this.player.tx, this.player.ty), b = tileToWorld(tx, ty); return dirFromScreen(b.x - a.x, b.y - a.y) === this.player.dir ? -0.35 : 0; };
    for (const n of this.npcs.values()) {
      if (!n.sprite.visible || n.animal && !DialogueManager.source(n.id)) continue;
      const d = Math.hypot(n.tx - this.player.tx, n.ty - this.player.ty) + facing(n.tx, n.ty);
      if (d < bd) { bd = d; best = { kind: 'npc', id: n.id }; }
    }
    for (const it of this.activeInteractions()) {
      const nx = Math.max(it.x, Math.min(it.x + it.w, this.player.tx)), ny = Math.max(it.y, Math.min(it.y + it.h, this.player.ty));
      const d = Math.hypot(nx - this.player.tx, ny - this.player.ty) + facing(it.x + it.w / 2, it.y + it.h / 2) + 0.1;
      if (d < bd) { bd = d; best = { kind: 'obj', id: it.id }; }
    }
    const label = best ? this.labelFor(best) : '';
    const changed = (best?.id ?? null) !== (this.focus?.id ?? null) || label !== this.focus?.label;
    this.focus = best ? { ...best, label } : null;
    if (changed) bus.emit('prompt', this.focus ? (this.useItem ? `Usa ${Inventory.displayName(this.useItem)} su: ${label}` : label) : this.useItem ? `Usa ${Inventory.displayName(this.useItem)} su...` : '');
  }
  labelFor(f: { kind: string; id: string }) {
    if (f.kind === 'npc') {
      const c = DATA.characters[f.id];
      const nm = c?.household ? GameState.nameOf(f.id, c.name) : (GameState.dream && c?.epic ? c.epic : c?.name ?? f.id);
      return `Parla: ${nm}`;
    }
    const src = DialogueManager.source(f.id);
    const it = this.interactions.find((i) => i.id === f.id);
    const verb = it?.cursor === 'eye' ? 'Guarda' : it?.cursor === 'talk' ? 'Parla' : it?.cursor === 'exit' ? 'Esci' : 'Usa';
    return `${verb}: ${(GameState.dream && src?.epicName) || src?.name || f.id}`;
  }
  interact() {
    if (this.useItem) { if (this.focus) this.applyUse(this.focus); else this.endUse(); return; }
    if (this.focus) this.interactWith(this.focus);
  }
  async interactWith(f: { kind: 'npc' | 'obj'; id: string }) {
    this.path = [];
    this.player.play('idle');
    if (f.kind === 'npc') {
      const n = this.npcs.get(f.id)!;
      this.player.faceTowards(n.tx, n.ty);
      if (!n.animal) n.faceTowards(this.player.tx, this.player.ty);
      n.path = [];
      n.play('idle');
    } else {
      const it = this.interactions.find((i) => i.id === f.id)!;
      this.player.faceTowards(it.x + it.w / 2, it.y + it.h / 2);
      this.player.play('interact', true);
    }
    bus.emit('prompt', '');
    await DialogueManager.talk(f.id);
    this.player.play('idle');
    this.focus = null;
  }
  beginUse(item: string) { this.useItem = item; bus.emit('cursor', 'use'); this.focus = null; bus.emit('prompt', `Usa ${Inventory.displayName(item)} su...`); }
  endUse() { this.useItem = null; bus.emit('cursor', 'default'); this.focus = null; bus.emit('prompt', ''); }
  async applyUse(f: { kind: 'npc' | 'obj'; id: string }) {
    const item = this.useItem!;
    this.endUse();
    this.path = [];
    const n = f.kind === 'npc' ? this.npcs.get(f.id) : null;
    if (n) { this.player.faceTowards(n.tx, n.ty); if (!n.animal) n.faceTowards(this.player.tx, this.player.ty); }
    this.player.play('interact', true);
    await DialogueManager.use(f.id, item);
  }

  // ------------------------------------------------------------------ comandi del mondo (dagli script)
  async worldCmd(cmd: string, arg: any): Promise<void> {
    switch (cmd) {
      case 'gate_open': GameState.setFlag('portone_aperto'); this.openGate(false); {
        const g = this.npcs.get('guardiano'); if (g) await this.moveNpc(g, 25.6, 20.5); } return;
      case 'npc_move': { const n = this.npcs.get(arg.id); if (n) await this.moveNpc(n, arg.x + 0.5, arg.y + 0.5); return; }
      case 'npc_hide': { const n = this.npcs.get(arg); if (n) { this.tweens.add({ targets: [n.sprite, n.shadow], alpha: 0, duration: 400, onComplete: () => n.setVisible(false) }); GameState.setFlag('npc_nascosto_' + arg); } return; }
      case 'npc_face': { const n = this.npcs.get(arg.id); n?.face(arg.dir); return; }
      case 'npc_wake': { const n = this.npcs.get(arg); if (n) { n.sprite.setAngle(0).setOrigin(0.5, 53 / 56); GameState.setFlag('svegli_' + arg); } return; }
      case 'follow': { const n = this.npcs.get(arg.id); if (n) { n.follow = arg.on; GameState.setFlag('segue_' + arg.id, arg.on); if (!arg.on && arg.x !== undefined) { n.home = { x: arg.x + 0.5, y: arg.y + 0.5 }; await this.moveNpc(n, arg.x + 0.5, arg.y + 0.5); } } return; }
      case 'camera_pan': { const w = tileToWorld(arg.x, arg.y); this.cameras.main.stopFollow(); await new Promise<void>((r) => this.cameras.main.pan(w.x, w.y, arg.ms ?? 1500, 'Sine.easeInOut', false, (_c: any, p: number) => { if (p >= 1) r(); })); if (arg.hold) await this.wait(arg.hold); return; }
      case 'camera_back': this.cameras.main.startFollow(this.player.sprite, true, 0.12, 0.12); return;
      case 'panorama': {
        const cam = this.cameras.main; cam.stopFollow();
        const c = tileToWorld(this.W / 2, this.H / 2);
        await new Promise<void>((r) => { cam.pan(c.x, c.y, 2000, 'Sine.easeInOut'); cam.zoomTo(0.25, 2000, 'Sine.easeInOut', false, (_c: any, p: number) => { if (p >= 1) r(); }); });
        await this.wait(arg?.hold ?? 3000);
        await new Promise<void>((r) => { cam.zoomTo(1, 1500, 'Sine.easeInOut', false, (_c: any, p: number) => { if (p >= 1) r(); }); cam.pan(this.player.sprite.x, this.player.sprite.y, 1500, 'Sine.easeInOut'); });
        cam.startFollow(this.player.sprite, true, 0.12, 0.12); return;
      }
      case 'shake': this.cameras.main.shake(arg?.ms ?? 400, arg?.i ?? 0.008); return;
      case 'flash': this.cameras.main.flash(arg?.ms ?? 400, 255, 240, 200); return;
      case 'goto_map': this.gotoMap(arg.map, arg.spawn); return;
      case 'realm_title': await new Promise<void>((r) => bus.emit('ui:realm_title', { big: arg?.big ?? true, realm: this.meta.realm, done: r })); return;
      case 'fanfare': {
        const prev = this.music();
        await new Promise<void>((r) => { AudioManager.play('fanfare', { fade: 0.05, onEnd: () => { AudioManager.play(prev); } }); bus.emit('ui:legendary', { item: arg, done: r }); });
        return;
      }
      case 'music': AudioManager.play(arg); return;
      case 'music_back': AudioManager.play(this.music()); return;
      case 'scala_epica': {
        AudioManager.play('scala', { fade: 0.4, onEnd: () => AudioManager.play(this.music()) });
        const e = this.add.particles(0, 0, 'fx_spark', { x: { min: 0, max: 640 }, y: { min: 0, max: 360 }, lifespan: 1800, scale: { start: 0.8, end: 0 }, frequency: 60, blendMode: 'ADD' }).setScrollFactor(0).setDepth(900006);
        this.time.delayedCall(6000, () => e.destroy());
        return;
      }
      case 'sparkle': { const w = tileToWorld(arg.x, arg.y); const e = this.add.particles(w.x, w.y - (arg.z ?? 20), 'fx_spark', { lifespan: 900, speed: { min: 8, max: 26 }, scale: { start: 0.7, end: 0 }, frequency: 220, blendMode: 'ADD' }).setDepth(w.y + 50); this.sparkles.set(arg.id, e); return; }
      case 'sparkle_off': { this.sparkles.get(arg)?.destroy(); this.sparkles.delete(arg); return; }
      case 'prop_hide': { for (const [, p] of this.props) if (p.data.type === arg || p.data.id === arg) p.img.setVisible(false); return; }
      case 'duel': await new Promise<void>((r) => { this.scene.launch('Duel', { id: arg, done: r }); }); return;
      case 'minigame': await new Promise<void>((r) => { this.scene.launch('Stendere', { done: r }); this.scene.pause(); }); this.scene.resume(); return;
      case 'end_chapter': GameState.setFlag('capitolo_finito'); Clock.running = false; this.cameras.main.fadeOut(1200, 255, 255, 255); await this.wait(1300); this.scene.stop('UI'); this.scene.start('Ending'); return;
      case 'timer': bus.emit('ui:timer', arg); return;
      case 'timer_stop': bus.emit('ui:timer', null); return;
      case 'bells': for (let i = 0; i < 3; i++) this.time.delayedCall(i * 700, () => AudioManager.sfx('bell')); return;
      case 'pigeons_fly': this.scarePigeons(true); AudioManager.sfx('pigeons'); return;
      case 'player_face': this.player.face(arg); return;
      case 'player_to': { await this.movePlayer(arg.x + 0.5, arg.y + 0.5); return; }
      case 'lock': this.locked++; return;
      case 'unlock': this.locked = Math.max(0, this.locked - 1); return;
      case 'save_point': bus.emit('ui:save_menu'); await new Promise<void>((r) => bus.once('ui:save_done', r)); return;
      case 'fade_out': this.cameras.main.fadeOut(arg ?? 600, 10, 6, 16); await this.wait(arg ?? 600); return;
      case 'fade_in': this.cameras.main.fadeIn(arg ?? 600, 10, 6, 16); await this.wait(arg ?? 600); return;
      case 'black': this.cameras.main.fadeOut(1, 0, 0, 0); return;
    }
  }
  sbroccoPending = false;
  wait(ms: number) { return new Promise<void>((r) => this.time.delayedCall(ms, r)); }
  moveNpc(n: Npc, x: number, y: number) {
    return new Promise<void>((resolve) => {
      const p = findPath(this.grid, this.W, this.H, Math.floor(n.tx), Math.floor(n.ty), Math.floor(x), Math.floor(y));
      n.path = p ? p.slice(1).map(([a, b]) => [a + 0.5, b + 0.5]) : [];
      if (n.path.length) n.path[n.path.length - 1] = [x, y]; else n.path = [[x, y]];
      n.onArrive = resolve;
    });
  }
  movePlayer(x: number, y: number) {
    return new Promise<void>((resolve) => { this.walkTo(x, y, () => resolve()); if (!this.path.length) resolve(); });
  }
  gotoMap(map: string, spawn: string) {
    GameState.d.pos = { x: this.player.tx, y: this.player.ty, dir: this.player.dir };
    this.locked++;
    this.cameras.main.fadeOut(400, 10, 6, 16);
    this.time.delayedCall(420, () => this.scene.start('Loading', { mapId: map, spawn }));
  }
  scarePigeons(all = false) {
    for (const o of this.dreamFx) {
      const s = o as any;
      if (!s.home || s.flying) continue;
      if (!all && Phaser.Math.Distance.Between(s.x, s.y, this.player.sprite.x, this.player.sprite.y) > 50) continue;
      s.flying = true; s.play('pigeon-fly');
      this.tweens.add({ targets: s, x: s.x + (Math.random() < 0.5 ? -1 : 1) * (200 + Math.random() * 200), y: s.y - 260 - Math.random() * 120, duration: 2200 + Math.random() * 800, ease: 'Sine.easeIn', onComplete: () => { this.time.delayedCall(8000, () => { s.setPosition(s.home.x, s.home.y); s.flying = false; s.play('pigeon-walk'); }); } });
      s.setDepth(800000);
      if (!all && Math.random() < 0.3) AudioManager.sfx('pigeons');
    }
  }

  async sbrocco() {
    if (this.sbroccoPending) return;
    this.sbroccoPending = true;
    // se è in corso un dialogo (o un duello) si aspetta che finisca
    while (DialogueManager.busy) await new Promise<void>((r) => bus.once('dialogue:busy', () => r()));
    await this.wait(200);
    this.sbroccoPending = false;
    this.locked++;
    this.path = [];
    AudioManager.stop(0.1);
    AudioManager.sfx('sbrocco');
    this.cameras.main.shake(900, 0.02);
    this.cameras.main.flash(300, 255, 60, 60);
    await new Promise<void>((r) => bus.emit('ui:sbrocco', r));
    this.locked = 0;
    const slot = GameState.d.slot;
    if (SaveManager.load(slot)) { if (GameState.d.pazienza < 30) GameState.d.pazienza = 50; this.scene.start('Loading', { mapId: GameState.d.mapId, fromSave: true }); }
    else { GameState.setPazienza(50); AudioManager.play(this.music()); }
  }

  // ------------------------------------------------------------------ ciclo
  blocked(x: number, y: number, ignore?: Npc) {
    for (const [ox, oy] of [[-R, -R], [R, -R], [-R, R], [R, R]]) {
      const tx = Math.floor(x + ox), ty = Math.floor(y + oy);
      if (tx < 0 || ty < 0 || tx >= this.W || ty >= this.H) return true;
      if (this.grid[ty * this.W + tx]) return true;
    }
    for (const n of this.npcs.values()) {
      if (n === ignore || !n.sprite.visible || n.follow || n.animal) continue;
      if (Math.hypot(n.tx - x, n.ty - y) < 0.55) return true;
    }
    return false;
  }
  update(_t: number, dtMs: number) {
    const dt = Math.min(0.05, dtMs / 1000);
    if (!this.player) return;
    if (!DialogueManager.busy && !this.uiOpen && !this.locked) Clock.tick(dtMs);
    this.exitCooldown -= dtMs;

    // movimento del giocatore
    let sx = 0, sy = 0, run = false;
    const pad = this.input.gamepad?.pad1;
    if (!this.inputLocked) {
      const k = this.keys;
      if (k.A.isDown || k.LEFT.isDown) sx -= 1;
      if (k.D.isDown || k.RIGHT.isDown) sx += 1;
      if (k.W.isDown || k.UP.isDown) sy -= 1;
      if (k.S.isDown || k.DOWN.isDown) sy += 1;
      run = k.SHIFT.isDown;
      if (pad) {
        if (Math.abs(pad.leftStick.x) > 0.25 || Math.abs(pad.leftStick.y) > 0.25) { sx = pad.leftStick.x; sy = pad.leftStick.y; }
        if (pad.R2 > 0.3) run = true;
        this.padButtons(pad);
      }
    }
    if (sx || sy) this.path = [];
    if (!sx && !sy && this.path.length && !this.inputLocked) {
      const [px, py] = this.path[0];
      const a = tileToWorld(this.player.tx, this.player.ty), b = tileToWorld(px, py);
      sx = b.x - a.x; sy = b.y - a.y;
      if (Math.hypot(px - this.player.tx, py - this.player.ty) < 0.12) { this.path.shift(); if (!this.path.length) { const act = this.pathAction; this.pathAction = null; this.player.play('idle'); act?.(); } }
    }
    if ((sx || sy) && !this.inputLocked) {
      const len = Math.hypot(sx, sy); const nx = sx / len, ny = sy / len;
      this.player.face(dirFromScreen(nx, ny));
      const sp = (run ? RUN : WALK) * dt;
      // velocità costante sullo schermo: il vettore unitario schermo viene scalato su un tile
      const v = screenVecToTile(nx * 32 * 1.15, ny * 32 * 1.15 * 0.75);
      const vl = Math.hypot(v.dx, v.dy) || 1;
      const dx = (v.dx / vl) * sp, dy = (v.dy / vl) * sp;
      const p = this.player;
      if (!this.blocked(p.tx + dx, p.ty + dy)) { p.tx += dx; p.ty += dy; }
      else if (!this.blocked(p.tx + dx, p.ty)) p.tx += dx;
      else if (!this.blocked(p.tx, p.ty + dy)) p.ty += dy;
      p.play(run ? 'run' : 'walk');
      this.stepT -= dtMs; if (this.stepT <= 0) { AudioManager.sfx('step'); this.stepT = run ? 230 : 330; }
      this.trail.push({ x: p.tx, y: p.ty }); if (this.trail.length > 120) this.trail.shift();
      this.checkTriggers();
    } else if (this.player.state === 'walk' || this.player.state === 'run') this.player.play('idle');
    this.player.sync();

    this.updateNpcs(dt, dtMs);
    this.updateTransparency();
    if (!this.inputLocked) this.computeFocus();
    this.lighting();
    this.updateZone(false);
    if (!this.meta.interior && GameState.dream) { const want = this.music(); if (AudioManager.playing && AudioManager.playing !== want && ['realm01', 'realm01_tension'].includes(AudioManager.playing)) AudioManager.play(want, { fade: 1.5 }); }
    if (Math.random() < 0.05) this.scarePigeons(false);
    GameState.d.pos = { x: this.player.tx, y: this.player.ty, dir: this.player.dir };
  }
  padButtons(pad: Phaser.Input.Gamepad.Gamepad) {
    const b = (i: number) => !!pad.buttons[i]?.pressed;
    const edge = (name: string, v: boolean) => { const was = this.padPrev[name]; this.padPrev[name] = v; return v && !was; };
    if (edge('A', b(0))) this.interact();
    if (edge('Y', b(3))) bus.emit('ui:toggle', 'inventory');
    if (edge('X', b(2))) bus.emit('ui:toggle', 'todo');
    if (edge('SEL', b(8))) bus.emit('ui:toggle', 'map');
    if (edge('START', b(9))) bus.emit('ui:toggle', 'pause');
  }
  updateNpcs(dt: number, dtMs: number) {
    for (const n of this.npcs.values()) {
      if (!n.sprite.visible) continue;
      // seguaci (figli, gatto)
      if (n.follow) {
        const tgt = this.trail[Math.max(0, this.trail.length - (n.animal ? 22 : 14))] ?? { x: this.player.tx, y: this.player.ty };
        const d = Math.hypot(tgt.x - n.tx, tgt.y - n.ty);
        if (d > 0.9 || (d > 0.15 && Math.hypot(this.player.tx - n.tx, this.player.ty - n.ty) > 1.2)) {
          const sp = Math.min(d, (d > 3 ? 5 : 2.8) * dt);
          n.tx += ((tgt.x - n.tx) / d) * sp; n.ty += ((tgt.y - n.ty) / d) * sp;
          if (n.animal) { n.sprite.setFlipX(tileToWorld(tgt.x, tgt.y).x < tileToWorld(n.tx, n.ty).x); n.sprite.play('cat-walk', true); }
          else { n.faceTowards(tgt.x, tgt.y); n.play('walk'); }
        } else if (n.animal) n.sprite.play('cat-idle', true); else n.play('idle');
        n.sync(); continue;
      }
      if (n.path.length) {
        const [px, py] = n.path[0];
        const d = Math.hypot(px - n.tx, py - n.ty);
        if (d < 0.08) { n.path.shift(); if (!n.path.length) { n.play('idle'); const cb = n.onArrive; n.onArrive = null; cb?.(); } }
        else {
          const sp = Math.min(d, n.speed * dt);
          n.tx += ((px - n.tx) / d) * sp; n.ty += ((py - n.ty) / d) * sp;
          if (n.animal) { n.sprite.setFlipX(tileToWorld(px, py).x < tileToWorld(n.tx, n.ty).x); n.sprite.play('cat-walk', true); }
          else { n.faceTowards(px, py); n.play('walk'); }
        }
        n.sync(); continue;
      }
      if (n.animal) n.sprite.play('cat-idle', true);
      // passeggiata nei dintorni
      const wander = n.data.wander ?? 0;
      if (wander && !DialogueManager.busy) {
        n.wanderTimer -= dtMs;
        if (n.wanderTimer <= 0) {
          n.wanderTimer = 2500 + Math.random() * 4000;
          const x = Math.floor(n.home.x + (Math.random() * 2 - 1) * wander), y = Math.floor(n.home.y + (Math.random() * 2 - 1) * wander);
          if (x >= 0 && y >= 0 && x < this.W && y < this.H && !this.grid[y * this.W + x] && Math.hypot(x - this.player.tx, y - this.player.ty) > 1.2) this.moveNpc(n, x + 0.5, y + 0.5);
        }
      }
      n.sync();
    }
    for (const o of this.dreamFx) { const s = o as any; if (s.home && !s.flying && Math.random() < 0.005) { s.x = s.home.x + (Math.random() * 16 - 8); s.setFlipX(Math.random() < 0.5); } }
  }
  updateTransparency() {
    const p = this.player.sprite;
    const fx = p.x, feet = p.y;
    for (const b of this.buildings) {
      const near = fx > b.left - 10 && fx < b.left + b.w + 10 && feet > b.top && feet - 50 < b.top + b.h;
      if (!near) { if (b.faded) b.setFaded(false); continue; }
      const covered = b.covers(fx, feet - 22, feet) || b.covers(fx, feet - 6, feet) || b.covers(fx - 6, feet - 14, feet) || b.covers(fx + 6, feet - 14, feet);
      b.setFaded(covered);
    }
  }
  checkTriggers() {
    const x = this.player.tx, y = this.player.ty;
    const inR = (r: number[]) => x >= r[0] && x < r[0] + r[2] && y >= r[1] && y < r[1] + r[3];
    for (const t of this.triggers) {
      if (t.once && GameState.flag('trig_' + t.id)) continue;
      if (inR(t.rect)) { GameState.setFlag('trig_' + t.id); this.path = []; this.player.play('idle'); DialogueManager.event(t.script); return; }
    }
    if (this.exitCooldown > 0) return;
    for (const e of this.exits) {
      if (inR(e.rect)) {
        this.exitCooldown = 1500; this.path = []; this.player.play('idle');
        if (e.script) DialogueManager.event(e.script);
        else if (e.to) this.gotoMap(e.to, e.spawn);
        return;
      }
    }
  }
  updateZone(force: boolean) {
    const x = this.player.tx, y = this.player.ty;
    const z = this.meta.zones.find((z: any) => x >= z.rect[0] && x < z.rect[0] + z.rect[2] && y >= z.rect[1] && y < z.rect[1] + z.rect[3]);
    const name = z?.name ?? '';
    if (force || name !== this.zone) { this.zone = name; bus.emit('zone', name); }
  }
}
