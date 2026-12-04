import Phaser from 'phaser';
import { BootScene } from './scenes/BootScene';
import { PreloadScene } from './scenes/PreloadScene';
import { TitleScene } from './scenes/TitleScene';
import { CharacterEditorScene } from './scenes/CharacterEditorScene';
import { LoadingScene } from './scenes/LoadingScene';
import { MapScene } from './scenes/MapScene';
import { UIScene } from './scenes/UIScene';
import { DialogueScene } from './scenes/DialogueScene';
import { DuelScene } from './scenes/DuelScene';
import { StendereScene } from './scenes/StendereScene';
import { EndingScene } from './scenes/EndingScene';
import { AudioManager } from './systems/AudioManager';
import { GameState } from './systems/GameState';
import { DialogueManager } from './systems/DialogueManager';
import { QuestManager } from './systems/QuestManager';
import { Inventory } from './systems/Inventory';
import { Clock } from './systems/Clock';

const W = 640, H = 360;
const game = new Phaser.Game({
  type: Phaser.WEBGL,
  parent: 'game',
  width: W, height: H,
  backgroundColor: '#000000',
  pixelArt: true,
  roundPixels: true,
  antialias: false,
  scale: { mode: Phaser.Scale.NONE, width: W, height: H, zoom: 1 },
  input: { gamepad: true, activePointers: 1 },
  disableContextMenu: true,
  fps: { target: 60, smoothStep: true },
  scene: [BootScene, PreloadScene, TitleScene, CharacterEditorScene, LoadingScene, MapScene, UIScene, DialogueScene, DuelScene, StendereScene, EndingScene],
});

// zoom intero: il gioco resta pixel perfect a qualsiasi dimensione della finestra
function fit() {
  const z = Math.max(1, Math.floor(Math.min(window.innerWidth / W, window.innerHeight / H)));
  game.scale.setZoom(z);
}
window.addEventListener('resize', fit);
fit();
// l'audio parte solo dopo la prima interazione (regola dei browser)
const unlock = () => AudioManager.unlock();
window.addEventListener('pointerdown', unlock, { once: true });
window.addEventListener('keydown', unlock, { once: true });
(window as any).__game = game;
// agganci per i test automatici (tools/verify)
(window as any).__dbg = { GameState, DialogueManager, QuestManager, Inventory, Clock };
