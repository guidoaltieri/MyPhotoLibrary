// Componenti d'interfaccia riutilizzabili: cornici (dorate nel sogno, grigie nella realtà),
// testo bitmap, pulsanti.
import Phaser from 'phaser';
import { GameState } from '../systems/GameState';

export const frameKey = () => (GameState.dream ? 'frame_gold' : 'frame_grey');
export function panel(scene: Phaser.Scene, x: number, y: number, w: number, h: number, key = frameKey()) {
  return scene.add.nineslice(x, y, key, undefined, w, h, 8, 8, 8, 8).setOrigin(0, 0);
}
export function text(scene: Phaser.Scene, x: number, y: number, s: string, opts: { tint?: number; font?: string; maxW?: number; size?: number } = {}) {
  const t = scene.add.bitmapText(x, y, opts.font ?? 'font_shadow', s, opts.size ?? 11);
  if (opts.tint !== undefined) t.setTint(opts.tint);
  if (opts.maxW) t.setMaxWidth(opts.maxW);
  return t;
}
export const C = {
  gold: 0xf4d860, cream: 0xf4ead0, ink: 0x2a2a5a, blue: 0x2a4ab0, red: 0xe85a4a, green: 0x6ad06a, grey: 0xb8b8c0, dim: 0x8a8090,
};
export function button(scene: Phaser.Scene, x: number, y: number, w: number, label: string, onClick: () => void, opts: { h?: number } = {}) {
  const h = opts.h ?? 18;
  const bg = scene.add.nineslice(x, y, GameState.dream ? 'frame_slot_gold' : 'frame_slot', undefined, w, h, 6, 6, 6, 6).setOrigin(0, 0).setInteractive({ useHandCursor: true });
  const t = scene.add.bitmapText(x + w / 2, y + h / 2 + 1, 'font_shadow', label, 11).setOrigin(0.5);
  bg.on('pointerover', () => t.setTint(C.gold));
  bg.on('pointerout', () => t.clearTint());
  bg.on('pointerdown', (_p: any, _x: any, _y: any, ev: any) => { ev?.stopPropagation?.(); onClick(); });
  return { bg, t, destroy() { bg.destroy(); t.destroy(); }, setVisible(v: boolean) { bg.setVisible(v); t.setVisible(v); } };
}
