import Phaser from 'phaser';
import { DATA } from '../systems/Data';
import { AudioManager } from '../systems/AudioManager';
import { sliceCharSheet } from '../entities/Actor';
import { drawLoading } from '../ui/Loading';

// asset globali: dati JSON, font, interfaccia, personaggi, oggetti di scena, icone
export class PreloadScene extends Phaser.Scene {
  constructor() { super('Preload'); }
  preload() {
    drawLoading(this, 'Il Narratore si schiarisce la voce...');
    const L = this.load;
    L.bitmapFont('font_shadow', 'assets/ui/font_shadow.png', 'assets/ui/font_shadow.xml');
    L.bitmapFont('font_gold_small', 'assets/ui/font_gold_small.png', 'assets/ui/font_gold_small.xml');
    for (const k of ['gold', 'grey', 'paper', 'parchment', 'slot', 'slot_gold']) L.image('frame_' + k, `assets/ui/frame_${k}.png`);
    for (const k of ['dust', 'spark', 'petal', 'leaf', 'pixel', 'ray', 'shadow', 'vignette']) L.image('fx_' + k, `assets/ui/fx_${k}.png`);
    L.image('tiles', 'assets/tilesets/terreno.png');
    L.json('propsMeta', 'assets/props/meta.json');
    L.json('data:items', 'data/items.json');
    L.json('data:characters', 'data/characters.json');
    L.json('data:recipes', 'data/recipes.json');
    L.json('data:quests:cap01', 'data/quests/cap01.json');
    L.json('data:realms', 'data/realms.json');
    L.json('data:bosses', 'data/bosses.json');
    L.json('data:duels', 'data/dialogues/duelli.json');
    L.json('data:texts', 'data/i18n/it.json');
    L.json('data:dialogues:index', 'data/dialogues/index.json');
    L.spritesheet('cat', 'assets/characters/animale_gatto.png', { frameWidth: 20, frameHeight: 14 });
    L.spritesheet('pigeon', 'assets/characters/animale_piccione.png', { frameWidth: 14, frameHeight: 12 });
    L.spritesheet('swift', 'assets/characters/animale_rondone.png', { frameWidth: 12, frameHeight: 6 });
    L.on('filecomplete-json-propsMeta', (_k: string, _t: string, meta: any) => {
      for (const [key, m] of Object.entries<any>(meta)) {
        L.image('p:' + key, `assets/props/${key}.png`);
        if (m.glow) L.image('p:' + key + '_glow', `assets/props/${key}_glow.png`);
      }
    });
    L.on('filecomplete-json-data:characters', (_k: string, _t: string, chars: any) => {
      for (const [id, c] of Object.entries<any>(chars)) if (c.look) { L.image('c:' + id, `assets/characters/${id}.png`); L.image('portrait:' + id, `assets/portraits/${id}.png`); }
    });
    L.on('filecomplete-json-data:items', (_k: string, _t: string, items: any) => { for (const id of Object.keys(items)) L.image('item:' + id, `assets/items/${id}.png`); });
    L.on('filecomplete-json-data:dialogues:index', (_k: string, _t: string, list: string[]) => { for (const id of list) L.json('dlg:' + id, `data/dialogues/${id}.json`); });
  }
  async create() {
    const c = this.cache.json;
    DATA.items = c.get('data:items'); DATA.characters = c.get('data:characters'); DATA.recipes = c.get('data:recipes');
    DATA.quests = { cap01: c.get('data:quests:cap01') }; DATA.realms = c.get('data:realms'); DATA.bosses = c.get('data:bosses');
    DATA.duels = c.get('data:duels'); DATA.texts = c.get('data:texts');
    for (const id of c.get('data:dialogues:index')) DATA.dialogues[id] = c.get('dlg:' + id);
    for (const id of Object.keys(DATA.characters)) if (DATA.characters[id].look) sliceCharSheet(this, 'c:' + id);
    this.anims.create({ key: 'cat-walk', frames: this.anims.generateFrameNumbers('cat', { start: 0, end: 3 }), frameRate: 8, repeat: -1 });
    this.anims.create({ key: 'cat-idle', frames: [{ key: 'cat', frame: 0 }], frameRate: 1 });
    this.anims.create({ key: 'pigeon-walk', frames: this.anims.generateFrameNumbers('pigeon', { start: 0, end: 1 }), frameRate: 3, repeat: -1 });
    this.anims.create({ key: 'pigeon-fly', frames: this.anims.generateFrameNumbers('pigeon', { start: 2, end: 3 }), frameRate: 10, repeat: -1 });
    this.anims.create({ key: 'swift-fly', frames: this.anims.generateFrameNumbers('swift', { start: 0, end: 1 }), frameRate: 8, repeat: -1 });
    await AudioManager.loadSongs(['title', 'realm01', 'realm01_tension', 'realm01_casa', 'boss', 'fanfare', 'victory', 'scala', 'ending']);
    const params = new URLSearchParams(location.search);
    if (params.get('dev') === 'map') { this.scene.start('Title', { dev: true }); return; }
    this.scene.start('Title');
  }
}
