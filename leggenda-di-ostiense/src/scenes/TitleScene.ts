// Schermata del titolo: alba sui tetti della Garbatella, titolo dorato e menu.
import Phaser from 'phaser';
import { GameState } from '../systems/GameState';
import { SaveManager } from '../systems/SaveManager';
import { AudioManager } from '../systems/AudioManager';
import { bakePlayer } from '../systems/PlayerTexture';
import { panel, text, button, C } from '../ui/widgets';
import { fmtMin, mapName } from './UIScene';

export class TitleScene extends Phaser.Scene {
  menu: { destroy(): void }[] = [];
  sel = 0; items: [string, () => void][] = []; labels: Phaser.GameObjects.BitmapText[] = [];
  constructor() { super('Title'); }
  create() {
    GameState.setMode('sogno');
    if (!this.scene.isActive('Dialogue')) this.scene.launch('Dialogue');
    this.scene.sendToBack();
    this.drawBackdrop();
    const t1 = this.add.bitmapText(320, 70, 'font_gold', 'LA LEGGENDA', 22).setOrigin(0.5).setScale(1.3);
    const t2 = this.add.bitmapText(320, 104, 'font_gold', 'DI OSTIENSE', 22).setOrigin(0.5).setScale(1.3);
    this.add.bitmapText(320, 132, 'font_shadow', 'Capitolo 1 · Il Risveglio dell\'Eroe', 11).setOrigin(0.5).setTint(C.cream);
    for (const t of [t1, t2]) { t.setAlpha(0); this.tweens.add({ targets: t, alpha: 1, duration: 1200, delay: t === t1 ? 200 : 600 }); }
    this.add.bitmapText(320, 346, 'font', '© contributori di OpenStreetMap · tutto disegnato dal codice', 11).setOrigin(0.5).setTint(0xc8b8a0).setAlpha(0.7);
    this.mainMenu();
    const start = () => { AudioManager.unlock(); if (AudioManager.playing !== 'title') AudioManager.play('title'); };
    this.input.once('pointerdown', start); this.input.keyboard!.once('keydown', start);
    AudioManager.play('title');
    this.input.keyboard!.on('keydown', (ev: KeyboardEvent) => {
      if (!this.items.length) return;
      if (ev.code === 'ArrowDown' || ev.code === 'KeyS') this.move(1);
      if (ev.code === 'ArrowUp' || ev.code === 'KeyW') this.move(-1);
      if (ev.code === 'Enter' || ev.code === 'Space' || ev.code === 'KeyE') { AudioManager.sfx('confirm'); this.items[this.sel][1](); }
      if (ev.code === 'Escape') this.mainMenu();
    });
    const pad = () => {
      this.input.gamepad?.on('down', (_p: any, b: any) => {
        if (b.index === 12) this.move(-1); if (b.index === 13) this.move(1);
        if (b.index === 0) this.items[this.sel]?.[1](); if (b.index === 1) this.mainMenu();
      });
    };
    pad();
    const q = new URLSearchParams(location.search);
    if (q.get('dev') === 'map') this.time.delayedCall(50, () => this.newGame(1, true));
    if (q.get('dev') === 'editor') this.time.delayedCall(50, () => this.newGame(1, false));
  }
  drawBackdrop() {
    const g = this.add.graphics();
    const top = [0x2a2a5a, 0x6a4a8a, 0xd87a8a, 0xf8c890];
    for (let y = 0; y < 360; y++) {
      const t = y / 360 * 3; const i = Math.min(2, Math.floor(t));
      const c = Phaser.Display.Color.Interpolate.ColorWithColor(Phaser.Display.Color.ValueToColor(top[i]), Phaser.Display.Color.ValueToColor(top[i + 1]), 100, (t - i) * 100);
      g.fillStyle(Phaser.Display.Color.GetColor(c.r, c.g, c.b)).fillRect(0, y, 640, 1);
    }
    const sun = this.add.circle(420, 300, 46, 0xffe8a0);
    this.tweens.add({ targets: sun, y: 250, duration: 9000, ease: 'Sine.easeOut' });
    this.add.circle(420, 250, 90, 0xffd890, 0.15).setBlendMode(Phaser.BlendModes.ADD);
    // skyline dei lotti, con campanile e torre dell'orologio
    const s = this.add.graphics();
    const r = new Phaser.Math.RandomDataGenerator(['garbatella']);
    const back = 0x4a2e4a, front = 0x2e1a2e;
    let x = 0;
    while (x < 640) { const w = r.between(40, 80), h = r.between(40, 70); s.fillStyle(back).fillRect(x, 360 - 110 - h, w, h + 110); s.fillTriangle(x - 4, 250 - h, x + w / 2, 236 - h, x + w + 4, 250 - h); x += w + r.between(0, 8); }
    s.fillStyle(back).fillRect(130, 120, 18, 140); s.fillTriangle(126, 120, 139, 96, 152, 120); // campanile di S. Francesco Saverio
    s.fillStyle(back).fillRect(520, 150, 26, 110); s.fillStyle(0xf4e0b0).fillCircle(533, 165, 6); // torre dell'Albergo Rosso
    s.lineStyle(1, back).lineBetween(533, 165, 533, 161).lineBetween(533, 165, 536, 166);
    x = -10;
    while (x < 640) {
      const w = r.between(60, 110), h = r.between(20, 50);
      s.fillStyle(front).fillRect(x, 300 - h, w, 60 + h);
      for (let wy = 306 - h; wy < 340; wy += 14) for (let wx = x + 8; wx < x + w - 8; wx += 16) if (r.frac() < 0.22) s.fillStyle(0xf8c860).fillRect(wx, wy, 5, 7);
      x += w + r.between(4, 14);
    }
    for (let i = 0; i < 6; i++) {
      const sw = this.add.sprite(r.between(0, 640), r.between(150, 230), 'swift').play('swift-fly').setScale(1.5);
      this.tweens.add({ targets: sw, x: sw.x + r.between(200, 500), y: sw.y + r.between(-60, 40), duration: r.between(6000, 12000), repeat: -1, yoyo: true, onYoyo: () => sw.setFlipX(!sw.flipX), onRepeat: () => sw.setFlipX(!sw.flipX) });
    }
  }
  clear() { for (const m of this.menu) m.destroy(); this.menu = []; this.labels = []; this.items = []; this.sel = 0; }
  list(items: [string, () => void][], x = 240, y = 172, w = 160) {
    this.clear();
    this.items = items;
    const p = panel(this, x - 12, y - 12, w + 24, items.length * 24 + 18);
    this.menu.push(p);
    items.forEach(([label, fn], i) => {
      const b = button(this, x, y + i * 24, w, label, () => { AudioManager.sfx('confirm'); fn(); });
      b.bg.on('pointerover', () => { this.sel = i; this.highlight(); });
      this.menu.push(b); this.labels.push(b.t);
    });
    this.highlight();
  }
  move(d: number) { this.sel = (this.sel + d + this.items.length) % this.items.length; AudioManager.sfx('select'); this.highlight(); }
  highlight() { this.labels.forEach((t, i) => (i === this.sel ? t.setTint(C.gold) : t.clearTint())); }
  mainMenu() {
    const saves = SaveManager.list().filter((s) => s.data);
    const items: [string, () => void][] = [];
    if (saves.length) {
      const last = saves.sort((a, b) => (b.data!.savedAt ?? 0) - (a.data!.savedAt ?? 0))[0];
      items.push(['Continua', () => this.loadSlot(last.slot)]);
    }
    items.push(['Nuova partita', () => this.slots('new')]);
    if (saves.length) items.push(['Carica', () => this.slots('load')]);
    items.push(['Importa salvataggio', () => this.slots('import')]);
    this.list(items);
  }
  slots(mode: 'new' | 'load' | 'import') {
    const entries = SaveManager.list();
    const items: [string, () => void][] = entries.map(({ slot, data }) => {
      const label = data ? `${slot}. ${data.name} · ${fmtMin(data.minutes)} · ${mapName(data.mapId)}` : `${slot}. — vuoto —`;
      return [label, () => {
        if (mode === 'new') this.newGame(slot, false);
        else if (mode === 'load') { if (data) this.loadSlot(slot); else AudioManager.sfx('error'); }
        else SaveManager.importFile(slot).then((ok) => { AudioManager.sfx(ok ? 'save' : 'error'); this.slots('import'); });
      }];
    });
    items.push(['Indietro', () => this.mainMenu()]);
    this.list(items, 170, 166, 300);
    this.menu.push(text(this, 170, 150, mode === 'new' ? 'Scegli uno slot (quello occupato verrà sovrascritto)' : mode === 'load' ? 'Quale leggenda vuoi riprendere?' : 'In quale slot importare il file?', { tint: C.cream }));
  }
  loadSlot(slot: number) {
    if (!SaveManager.load(slot)) { AudioManager.sfx('error'); return; }
    bakePlayer(this);
    AudioManager.stop(0.5);
    this.cameras.main.fadeOut(500);
    this.time.delayedCall(520, () => this.scene.start('Loading', { mapId: GameState.d.mapId, fromSave: true }));
  }
  newGame(slot: number, skipEditor: boolean) {
    GameState.reset();
    GameState.d.slot = slot;
    if (skipEditor) {
      const house = new URLSearchParams(location.search).get('casa');
      if (house) GameState.d.household = house.split(',') as any;
      bakePlayer(this);
      this.scene.start('Loading', { mapId: new URLSearchParams(location.search).get('map') ?? 'map01_casa', spawn: 'inizio' });
      return;
    }
    this.cameras.main.fadeOut(400);
    this.time.delayedCall(420, () => this.scene.start('CharacterEditor'));
  }
}
