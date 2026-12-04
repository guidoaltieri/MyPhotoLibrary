// Il protagonista dell'editor è composto da livelli; all'uscita dall'editor i livelli
// vengono fusi in un'unica texture (una per il Sogno, con l'armatura, e una per la Realtà).
import Phaser from 'phaser';
import { drawCharacterSheet, FW, FH } from '../art/character.js';
import { drawPortrait } from '../art/portrait.js';
import { GameState } from './GameState';

function toCanvas(bmp: any) {
  const c = document.createElement('canvas'); c.width = bmp.w; c.height = bmp.h;
  const ctx = c.getContext('2d')!; ctx.putImageData(bmp.toImageData(ctx), 0, 0);
  return c;
}
export function bakeCharacter(scene: Phaser.Scene, key: string, look: any, dream: boolean) {
  if (scene.textures.exists(key)) scene.textures.remove(key);
  const tex = scene.textures.addCanvas(key, toCanvas(drawCharacterSheet(look, { dream })))!;
  for (let r = 0; r < 5; r++) for (let c = 0; c < 10; c++) tex.add(r * 10 + c, 0, c * FW, r * FH, FW, FH);
  (tex as any).__mode = dream ? 'sogno' : 'realta';
  // le animazioni restano valide: puntano alla chiave
  return tex;
}
export function bakePlayer(scene: Phaser.Scene) {
  const anims = scene.anims;
  const had = anims.exists('player-idle-0');
  bakeCharacter(scene, 'player', GameState.d.look, GameState.dream);
  if (!had) return;
  // rigenera i riferimenti ai frame delle animazioni esistenti
  for (const a of ['idle', 'walk', 'run', 'interact']) for (let r = 0; r < 5; r++) anims.remove(`player-${a}-${r}`);
}
export function bakePortrait(scene: Phaser.Scene, key: string, look: any, dream: boolean, bg = '#3a2e4a') {
  if (scene.textures.exists(key)) scene.textures.remove(key);
  scene.textures.addCanvas(key, toCanvas(drawPortrait(look, { dream, bg })));
}
