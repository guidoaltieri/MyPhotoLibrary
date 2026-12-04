import Phaser from 'phaser';
import { Actor } from './Actor';
import { Dir8 } from '../utils/iso';

export class Npc extends Actor {
  id: string;
  data: any;
  home: { x: number; y: number };
  target: { x: number; y: number } | null = null;
  path: [number, number][] = [];
  wanderTimer = 0;
  follow = false;
  speed = 1.9; // tile al secondo
  onArrive: (() => void) | null = null;
  animal = false;
  constructor(scene: Phaser.Scene, key: string, d: any) {
    super(scene, key, d.x + 0.5, d.y + 0.5);
    this.id = d.id; this.data = d;
    this.home = { x: d.x + 0.5, y: d.y + 0.5 };
    this.face((d.dir ?? 'S') as Dir8);
    this.wanderTimer = 1000 + Math.random() * 3000;
  }
}

/** animali: gatto e piccioni con animazione semplice e flip orizzontale */
export class Critter {
  sprite: Phaser.GameObjects.Sprite;
  tx: number; ty: number;
  constructor(scene: Phaser.Scene, key: string, tx: number, ty: number) {
    this.tx = tx; this.ty = ty;
    this.sprite = scene.add.sprite(0, 0, key, 0).setOrigin(0.5, 1);
  }
}
