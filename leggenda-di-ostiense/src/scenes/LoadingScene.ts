import Phaser from 'phaser';
import { drawLoading } from '../ui/Loading';
import { DATA } from '../systems/Data';

// carica gli asset di una mappa solo quando serve (edifici del capitolo), poi avvia la mappa
const LINES = [
  'Il Narratore gira pagina...', 'Le campane di San Francesco Saverio rintoccano...', 'I piccioni si radunano in Piazza Brin...',
  'La Sora Lella stende i panni...', 'Il Barista Saggio scalda la macchina del caffè...',
];
export class LoadingScene extends Phaser.Scene {
  target: any;
  constructor() { super('Loading'); }
  init(d: any) { this.target = d; }
  preload() {
    drawLoading(this, DATA.texts['loading.' + this.target.mapId] ?? LINES[Math.floor(Math.random() * LINES.length)]);
    const id = this.target.mapId;
    if (!this.cache.tilemap.exists('map:' + id)) this.load.tilemapTiledJSON('map:' + id, `assets/maps/${id}.json`);
    if (!this.cache.json.exists('map:' + id)) this.load.json('map:' + id, `assets/maps/${id}.json`);
    this.load.json('bmeta:' + id, `assets/buildings/${id}/meta.json`);
    this.load.image('mini:' + id, `assets/maps/${id}_mini.png`);
    this.load.on('filecomplete-json-bmeta:' + id, (_k: string, _t: string, meta: any) => {
      for (const [bid, m] of Object.entries<any>(meta)) {
        const key = `b:${id}/${bid}`;
        if (!this.textures.exists(key)) this.load.image(key, `assets/buildings/${id}/${bid}.png`);
        if (m.lights && !this.textures.exists(key + '_l')) this.load.image(key + '_l', `assets/buildings/${id}/${bid}_lights.png`);
      }
    });
  }
  create() {
    if (!this.scene.isActive('UI')) this.scene.launch('UI');
    this.scene.start('Map', this.target);
    this.scene.bringToTop('UI');
  }
}
