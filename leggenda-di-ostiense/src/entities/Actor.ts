// Base per protagonista e NPC: sprite a 8 direzioni con animazioni condivise.
import Phaser from 'phaser';
import { tileToWorld, Dir8 } from '../utils/iso';
import { DIR8, FW, FH, FEET } from '../art/character.js';

export function ensureCharAnims(scene: Phaser.Scene, key: string) {
  if (scene.anims.exists(`${key}-idle-0`)) return;
  if (scene.textures.get(key).frameTotal < 50) return; // non è un personaggio (es. il gatto)
  for (let row = 0; row < 5; row++) {
    const f = (i: number) => ({ key, frame: row * 10 + i });
    scene.anims.create({ key: `${key}-idle-${row}`, frames: [f(0)], frameRate: 1 });
    scene.anims.create({ key: `${key}-walk-${row}`, frames: [1, 2, 3, 4].map(f), frameRate: 8, repeat: -1 });
    scene.anims.create({ key: `${key}-run-${row}`, frames: [5, 6, 7, 8].map(f), frameRate: 12, repeat: -1 });
    scene.anims.create({ key: `${key}-interact-${row}`, frames: [f(9), f(0)], frameRate: 3 });
  }
}
/** registra uno spritesheet personaggio da una texture/canvas già caricata */
export function sliceCharSheet(scene: Phaser.Scene, key: string) {
  const tex = scene.textures.get(key);
  if (tex.has('0') || tex.frameTotal > 2) return;
  for (let r = 0; r < 5; r++) for (let c = 0; c < 10; c++) tex.add(r * 10 + c, 0, c * FW, r * FH, FW, FH);
}

export class Actor {
  scene: Phaser.Scene;
  sprite: Phaser.GameObjects.Sprite;
  shadow: Phaser.GameObjects.Image;
  tx: number; ty: number;
  dir: Dir8 = 'S';
  key: string;
  state: 'idle' | 'walk' | 'run' | 'interact' = 'idle';
  constructor(scene: Phaser.Scene, key: string, tx: number, ty: number) {
    this.scene = scene; this.key = key; this.tx = tx; this.ty = ty;
    ensureCharAnims(scene, key);
    this.shadow = scene.add.image(0, 0, 'fx_shadow').setOrigin(0.5, 0.5);
    this.sprite = scene.add.sprite(0, 0, key, 0).setOrigin(0.5, FEET / FH);
    this.sync();
    this.play('idle');
  }
  setKey(key: string) { this.key = key; ensureCharAnims(this.scene, key); this.sprite.setTexture(key, 0); this.play(this.state, true); }
  get world() { return tileToWorld(this.tx, this.ty); }
  sync() {
    const w = this.world;
    this.sprite.setPosition(Math.round(w.x), Math.round(w.y));
    this.shadow.setPosition(Math.round(w.x), Math.round(w.y));
    this.sprite.setDepth(w.y + 0.3);
    this.shadow.setDepth(w.y - 6);
  }
  face(d: Dir8) { if (d !== this.dir) { this.dir = d; this.play(this.state, true); } }
  play(state: Actor['state'], force = false) {
    if (this.state === state && !force && this.sprite.anims.isPlaying) return;
    this.state = state;
    const [row, flip] = DIR8[this.dir] as [number, boolean];
    const anim = `${this.key}-${state}-${row}`;
    if (!this.scene.anims.exists(anim)) return;
    this.sprite.setFlipX(flip);
    this.sprite.play(anim, true);
  }
  faceTowards(tx: number, ty: number) {
    const a = tileToWorld(this.tx, this.ty), b = tileToWorld(tx, ty);
    const dx = b.x - a.x, dy = b.y - a.y;
    const ang = Math.atan2(dy, dx); const k = Math.round(ang / (Math.PI / 4));
    this.face((['E', 'SE', 'S', 'SW', 'W', 'NW', 'N', 'NE'] as Dir8[])[((k % 8) + 8) % 8]);
  }
  setVisible(v: boolean) { this.sprite.setVisible(v); this.shadow.setVisible(v); }
  destroy() { this.sprite.destroy(); this.shadow.destroy(); }
}
