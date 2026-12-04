// Minigioco di Sora Lella: stendere i panni su tre fili di lunghezza diversa.
// Ogni capo occupa da 1 a 4 mollette; i fili ne tengono 7, 6 e 5: bisogna incastrarli tutti.
import Phaser from 'phaser';
import { GameState } from '../systems/GameState';
import { AudioManager } from '../systems/AudioManager';
import { panel, text, C, button } from '../ui/widgets';

const CAP = [7, 6, 5];
const PIECES = [
  { size: 4, name: 'lenzuolo', color: 0xf0f0f8 },
  { size: 3, name: 'tovaglia', color: 0xe86a5a },
  { size: 3, name: 'asciugamano', color: 0x6ab0e8 },
  { size: 2, name: 'camicia', color: 0xf4e080 },
  { size: 2, name: 'gonna', color: 0x8a5ac8 },
  { size: 2, name: 'pantaloni', color: 0x4a6aa8 },
  { size: 1, name: 'calzino', color: 0xe8a0c0 },
  { size: 1, name: 'canottiera', color: 0xffffff },
];
const SLOT = 30, LX = 150, LY = [92, 150, 208];

export class StendereScene extends Phaser.Scene {
  done!: () => void;
  where: (number | null)[] = []; // indice filo o null (cesta)
  pos: number[] = [];
  objs: Phaser.GameObjects.Container[] = [];
  sel = 0; left = 60; timerT!: Phaser.GameObjects.BitmapText; ended = false;
  constructor() { super('Stendere'); }
  init(d: { done: () => void }) { this.done = d.done; this.ended = false; }
  create() {
    this.scene.bringToTop();
    const dream = GameState.dream;
    this.add.rectangle(0, 0, 640, 360, dream ? 0x6ab0e8 : 0x9ab0c0).setOrigin(0);
    // cielo e palazzo sullo sfondo
    for (let i = 0; i < 6; i++) this.add.ellipse(80 + i * 110, 40 + (i % 2) * 14, 90, 22, 0xffffff, 0.55);
    this.add.rectangle(0, 250, 640, 110, dream ? 0xe8a070 : 0xb89070).setOrigin(0);
    for (let x = 20; x < 640; x += 70) this.add.rectangle(x, 270, 30, 40, 0x4a3a5a).setOrigin(0);
    panel(this, 10, 8, 620, 30);
    text(this, 22, 16, 'Stendi tutti i panni di Sora Lella: ogni filo deve essere pieno.', { tint: C.cream });
    this.timerT = text(this, 560, 16, '60', { tint: C.gold });
    for (let l = 0; l < 3; l++) {
      const w = CAP[l] * SLOT;
      this.add.rectangle(LX - 6, LY[l] - 10, 4, 30, 0x5a3a1a).setOrigin(0.5, 0);
      this.add.rectangle(LX + w + 6, LY[l] - 10, 4, 30, 0x5a3a1a).setOrigin(0.5, 0);
      this.add.line(0, 0, LX - 6, LY[l], LX + w + 6, LY[l], 0x3a3a3a).setOrigin(0).setLineWidth(1.5);
      for (let k = 0; k <= CAP[l]; k++) this.add.rectangle(LX + k * SLOT, LY[l], 1, 4, 0x3a3a3a, 0.5);
      text(this, LX - 46, LY[l] - 4, `${l + 1}·${CAP[l]}`, { tint: C.ink, font: 'font' });
      const z = this.add.zone(LX, LY[l] - 12, w, 60).setOrigin(0).setInteractive({ useHandCursor: true });
      z.on('pointerdown', (p: Phaser.Input.Pointer) => this.hang(l, Math.floor((p.x - LX) / SLOT)));
    }
    this.add.ellipse(320, 318, 300, 50, 0x9a6a3a).setStrokeStyle(2, 0x5a3a1a);
    text(this, 20, 340, 'Clic/←→ scegli · clic sul filo o 1-2-3 stendi · R ricomincia', { tint: C.cream, font: 'font' });
    button(this, 520, 334, 110, 'Lascia stare', () => this.finish(false));
    this.where = PIECES.map(() => null); this.pos = PIECES.map(() => 0);
    this.objs = PIECES.map((p, i) => this.makePiece(p, i));
    this.layout();
    this.input.keyboard!.on('keydown', (ev: KeyboardEvent) => {
      if (this.ended) return;
      if (ev.code === 'ArrowRight') { this.sel = (this.sel + 1) % PIECES.length; this.layout(); }
      if (ev.code === 'ArrowLeft') { this.sel = (this.sel + PIECES.length - 1) % PIECES.length; this.layout(); }
      if (['Digit1', 'Digit2', 'Digit3'].includes(ev.code)) this.hang(+ev.code.slice(5) - 1, -1);
      if (ev.code === 'KeyR') this.reset();
      if (ev.code === 'Escape') this.finish(false);
    });
    this.time.addEvent({ delay: 1000, loop: true, callback: () => this.tick() });
    if ((window as any).__auto) this.time.delayedCall(300, () => this.solve());
  }
  /** soluzione (usata dai test automatici): 4+3 / 3+2+1 / 2+2+1 */
  solve() {
    const plan: [number, number][] = [[0, 0], [1, 0], [2, 1], [3, 1], [4, 2], [5, 2], [6, 1], [7, 2]];
    const fill = [0, 0, 0];
    plan.forEach(([i, l]) => { this.where[i] = l; this.pos[i] = fill[l]; fill[l] += PIECES[i].size; });
    this.layout();
    this.finish(true);
  }
  makePiece(p: typeof PIECES[0], i: number) {
    const w = p.size * SLOT - 4;
    const g = this.add.graphics();
    g.fillStyle(p.color); g.lineStyle(1, 0x2a2a3a);
    if (p.name === 'camicia' || p.name === 'canottiera') {
      g.fillRect(-w / 2, 4, w, 30); g.fillTriangle(-w / 2, 4, -w / 2 - 6, 14, -w / 2, 16); g.fillTriangle(w / 2, 4, w / 2 + 6, 14, w / 2, 16); g.strokeRect(-w / 2, 4, w, 30);
    } else if (p.name === 'pantaloni') {
      g.fillRect(-w / 2, 2, w, 10); g.fillRect(-w / 2, 12, w / 2 - 2, 26); g.fillRect(2, 12, w / 2 - 2, 26); g.strokeRect(-w / 2, 2, w, 36);
    } else if (p.name === 'gonna') {
      g.fillTriangle(-w / 4, 2, w / 4, 2, w / 2, 34); g.fillTriangle(-w / 4, 2, -w / 2, 34, w / 2, 34);
    } else if (p.name === 'calzino') {
      g.fillRect(-6, 2, 10, 20); g.fillRect(-6, 18, 16, 8);
    } else {
      g.fillRect(-w / 2, 2, w, p.size >= 3 ? 40 : 30); g.strokeRect(-w / 2, 2, w, p.size >= 3 ? 40 : 30);
      for (let k = -w / 2 + 6; k < w / 2; k += 10) g.lineStyle(1, 0xffffff, 0.3).lineBetween(k, 4, k, 40);
    }
    g.fillStyle(0xc8a070); for (let k = 0; k < Math.max(2, p.size); k++) g.fillRect(-w / 2 + 2 + (k * (w - 6)) / Math.max(1, Math.max(2, p.size) - 1), -3, 3, 7);
    const c = this.add.container(0, 0, [g]);
    c.setSize(w + 8, 44).setInteractive({ useHandCursor: true });
    c.on('pointerdown', (_p: any, _x: any, _y: any, ev: any) => {
      ev?.stopPropagation?.();
      if (this.ended) return;
      if (this.where[i] !== null) { this.where[i] = null; AudioManager.sfx('cancel'); }
      this.sel = i; AudioManager.sfx('select'); this.layout();
    });
    return c;
  }
  used(l: number) {
    const occ = new Array(CAP[l]).fill(false);
    PIECES.forEach((p, i) => { if (this.where[i] === l) for (let k = 0; k < p.size; k++) occ[this.pos[i] + k] = true; });
    return occ;
  }
  hang(l: number, at: number) {
    if (this.ended) return;
    const i = this.sel; const p = PIECES[i];
    if (this.where[i] !== null) { this.where[i] = null; }
    const occ = this.used(l);
    const fits = (s: number) => s >= 0 && s + p.size <= CAP[l] && occ.slice(s, s + p.size).every((o) => !o);
    let s = -1;
    if (at >= 0) { for (const c of [at, at - 1, at - 2, at - 3]) if (fits(c)) { s = c; break; } }
    if (s < 0) for (let c = 0; c < CAP[l]; c++) if (fits(c)) { s = c; break; }
    if (s < 0) { AudioManager.sfx('error'); this.cameras.main.shake(80, 0.003); this.layout(); return; }
    this.where[i] = l; this.pos[i] = s; AudioManager.sfx('pickup');
    const next = PIECES.findIndex((_q, j) => this.where[j] === null);
    if (next >= 0) this.sel = next;
    this.layout();
    if (this.where.every((w) => w !== null)) this.finish(true);
  }
  layout() {
    let bx = 190;
    PIECES.forEach((p, i) => {
      const c = this.objs[i];
      let x: number, y: number;
      if (this.where[i] === null) { x = bx + (p.size * SLOT) / 2 - 30; y = 290; bx += Math.max(26, p.size * 14); }
      else { x = LX + this.pos[i] * SLOT + (p.size * SLOT) / 2; y = LY[this.where[i]!]; }
      this.tweens.add({ targets: c, x, y, duration: 160, ease: 'Sine.easeOut' });
      c.setScale(this.where[i] === null ? 0.6 : 1).setDepth(i === this.sel ? 10 : 1);
      (c.list[0] as Phaser.GameObjects.Graphics).setAlpha(i === this.sel && this.where[i] === null ? 1 : this.where[i] === null ? 0.75 : 1);
    });
    this.selMark?.destroy();
    const c = this.objs[this.sel];
    if (this.where[this.sel] === null) this.selMark = this.add.image(c.x, 262, 'fx_spark').setScale(1.5).setTint(C.gold).setDepth(20);
  }
  selMark?: Phaser.GameObjects.Image;
  tick() {
    if (this.ended) return;
    this.left--; this.timerT.setText(String(this.left)).setTint(this.left <= 10 ? C.red : C.gold);
    if (this.left <= 0) {
      AudioManager.sfx('hurt'); GameState.addPazienza(-5);
      this.cameras.main.flash(200, 255, 80, 80);
      if (GameState.d.pazienza <= 0) { this.finish(false); return; }
      this.reset();
    }
  }
  reset() { this.where = PIECES.map(() => null); this.left = 60; this.sel = 0; this.layout(); }
  finish(ok: boolean) {
    if (this.ended) return; this.ended = true;
    if (ok) {
      AudioManager.sfx('quest'); GameState.setFlag('panni_stesi');
      const t = this.add.bitmapText(320, 180, 'font_gold', 'PANNI STESI!', 22).setOrigin(0.5).setScale(0.3).setDepth(50);
      this.tweens.add({ targets: t, scale: 1, duration: 400, ease: 'Back.easeOut' });
    }
    this.time.delayedCall(ok ? 1400 : 200, () => { this.scene.stop(); this.done(); });
  }
}
