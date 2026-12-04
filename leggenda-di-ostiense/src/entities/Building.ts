// Edificio composto: lo sprite è tagliato in strisce verticali, ognuna ordinata per
// profondità sul bordo anteriore dell'impronta, così personaggi e palazzi si coprono
// correttamente. Quando il giocatore passa dietro, l'edificio scende al 35% di opacità.
import Phaser from 'phaser';
import { tileToWorld } from '../utils/iso';

const STRIP = 32;

export class Building {
  id: string;
  strips: Phaser.GameObjects.Image[] = [];
  lights: Phaser.GameObjects.Image[] = [];
  left: number; top: number; w: number; h: number;
  texKey: string;
  L: { x: number; y: number }; B: { x: number; y: number }; R: { x: number; y: number };
  faded = false;
  tween?: Phaser.Tweens.Tween;
  scene: Phaser.Scene;
  interior: boolean;
  constructor(scene: Phaser.Scene, d: any) {
    this.scene = scene;
    this.id = d.id;
    this.interior = !!d.interior;
    this.texKey = 'b:' + d.texture;
    const T = tileToWorld(d.x, d.y);
    this.left = Math.round(T.x - d.ox); this.top = Math.round(T.y - d.oy);
    this.w = d.iw; this.h = d.ih;
    this.L = tileToWorld(d.x, d.y + d.d); this.B = tileToWorld(d.x + d.w, d.y + d.d); this.R = tileToWorld(d.x + d.w, d.y);
    const tex = scene.textures.get(this.texKey);
    const ltex = d.lights ? scene.textures.get(this.texKey + '_l') : null;
    for (let sx = 0; sx < this.w; sx += STRIP) {
      const sw = Math.min(STRIP, this.w - sx);
      const fname = 's' + sx;
      if (!tex.has(fname)) tex.add(fname, 0, sx, 0, sw, this.h);
      const depth = this.frontY(this.left + sx + sw / 2);
      const img = scene.add.image(this.left + sx, this.top, this.texKey, fname).setOrigin(0, 0).setDepth(depth);
      this.strips.push(img);
      if (ltex) {
        if (!ltex.has(fname)) ltex.add(fname, 0, sx, 0, sw, this.h);
        const li = scene.add.image(this.left + sx, this.top, this.texKey + '_l', fname).setOrigin(0, 0).setDepth(depth + 0.01).setBlendMode(Phaser.BlendModes.ADD).setAlpha(0);
        this.lights.push(li);
      }
    }
  }
  /** y del bordo anteriore dell'impronta alla x data (mondo) */
  frontY(x: number) {
    const { L, B, R } = this;
    if (x <= L.x) return L.y;
    if (x >= R.x) return R.y;
    if (x <= B.x) return L.y + ((x - L.x) / Math.max(1, B.x - L.x)) * (B.y - L.y);
    return B.y + ((x - B.x) / Math.max(1, R.x - B.x)) * (R.y - B.y);
  }
  /** il punto (mondo) è coperto dall'edificio e sta dietro di esso? */
  covers(x: number, y: number, feetY: number) {
    if (x < this.left || x >= this.left + this.w || y < this.top || y >= this.top + this.h) return false;
    if (x < this.L.x - 4 || x > this.R.x + 4) return false;
    if (feetY >= this.frontY(x) - 1) return false;
    const a = this.scene.textures.getPixelAlpha(Math.floor(x - this.left), Math.floor(y - this.top), this.texKey);
    return (a ?? 0) > 0;
  }
  setFaded(f: boolean) {
    if (f === this.faded) return;
    this.faded = f;
    this.tween?.stop();
    const targets = this.strips;
    this.tween = this.scene.tweens.add({ targets, alpha: f ? 0.35 : 1, duration: 220, ease: 'Sine.easeOut' });
  }
  setLight(a: number) { for (const l of this.lights) l.setAlpha(a * (this.faded ? 0.35 : 1)); }
}
