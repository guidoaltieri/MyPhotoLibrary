import Phaser from 'phaser';
// carica il minimo per la schermata di caricamento a tema
export class BootScene extends Phaser.Scene {
  constructor() { super('Boot'); }
  preload() {
    this.load.bitmapFont('font', 'assets/ui/font.png', 'assets/ui/font.xml');
    this.load.bitmapFont('font_gold', 'assets/ui/font_gold.png', 'assets/ui/font_gold.xml');
    this.load.image('frame_gold', 'assets/ui/frame_gold.png');
  }
  create() { this.scene.start('Preload'); }
}
