import Phaser from 'phaser';
/** schermata di caricamento a tema: pergamena con frase del Narratore e barra dorata */
export function drawLoading(scene: Phaser.Scene, line: string) {
  scene.cameras.main.setBackgroundColor('#140e18');
  const g = scene.add.graphics();
  for (let i = 0; i < 60; i++) { const t = i / 59; g.fillStyle(Phaser.Display.Color.GetColor(20 + t * 30, 14 + t * 14, 24 + t * 20), 1); g.fillRect(0, i * 6, 640, 6); }
  scene.add.nineslice(320, 180, 'frame_gold', undefined, 360, 70, 8, 8, 8, 8).setOrigin(0.5);
  scene.add.bitmapText(320, 164, 'font', line, 11).setOrigin(0.5).setTint(0xf4e8c8);
  const bar = scene.add.rectangle(160, 192, 0, 6, 0xe8b830).setOrigin(0, 0.5);
  scene.add.rectangle(320, 192, 322, 10).setStrokeStyle(1, 0x6a4a20).setOrigin(0.5);
  scene.load.on('progress', (v: number) => (bar.width = 320 * v));
}
