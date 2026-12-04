// Chiusura del capitolo: il Narratore chiude la pagina, cartiglio con le statistiche della mattina.
import Phaser from 'phaser';
import { GameState } from '../systems/GameState';
import { AudioManager } from '../systems/AudioManager';
import { SaveManager } from '../systems/SaveManager';
import { QuestManager } from '../systems/QuestManager';
import { Clock } from '../systems/Clock';
import { DATA } from '../systems/Data';
import { fmtText } from '../systems/DialogueManager';
import { text, C, button } from '../ui/widgets';

export class EndingScene extends Phaser.Scene {
  constructor() { super('Ending'); }
  create() {
    this.cameras.main.fadeIn(1500, 255, 255, 255);
    this.add.rectangle(0, 0, 640, 360, 0x1a1428).setOrigin(0);
    for (let i = 0; i < 80; i++) { const s = this.add.image(Phaser.Math.Between(0, 640), Phaser.Math.Between(0, 360), 'fx_pixel').setTint(0xf4d860).setAlpha(Math.random() * 0.6); this.tweens.add({ targets: s, alpha: 0.05, duration: Phaser.Math.Between(800, 2400), yoyo: true, repeat: -1 }); }
    AudioManager.play('ending', { fade: 0.2 });
    SaveManager.save(GameState.d.slot, 'auto');
    const lines: string[] = (DATA.texts['ending.cap01'] ?? 'E così l\'Eroe lasciò il Villaggio delle Origini.').split('\n');
    const nar = this.add.bitmapText(320, 60, 'font_gold_small', '', 11).setOrigin(0.5, 0).setCenterAlign().setMaxWidth(520);
    let i = 0;
    const show = () => { nar.setText(fmtText(lines.slice(0, i + 1).join('\n\n'))); nar.setAlpha(0); this.tweens.add({ targets: nar, alpha: 1, duration: 800 }); };
    show();
    this.time.addEvent({ delay: 3200, repeat: lines.length - 1, callback: () => { i = Math.min(lines.length - 1, i + 1); show(); } });
    this.time.delayedCall(3200 * lines.length + 600, () => this.card());
  }
  card() {
    this.children.list.filter((o: any) => o.type === 'BitmapText').forEach((o: any) => this.tweens.add({ targets: o, alpha: 0, duration: 600 }));
    const sc = this.add.nineslice(320, 180, 'frame_parchment', undefined, 20, 230, 8, 8, 8, 8).setOrigin(0.5);
    this.tweens.add({ targets: sc, width: 440, duration: 600, ease: 'Back.easeOut' });
    const d = GameState.d;
    const quests = DATA.quests.cap01?.quests ?? [];
    const side = quests.filter((q: any) => q.side && QuestManager.done(q.id)).length;
    const sideTot = quests.filter((q: any) => q.side && (!q.activeIf || true)).length;
    const favours = ['sora_lella', 'er_dottore', 'ragazzino', 'studentessa'].filter((n) => GameState.flag('favore_' + n)).length;
    const rows = [
      ['Uscito dal Villaggio alle', Clock.fmt()],
      ['Pazienza rimasta', `${Math.round(d.pazienza)}`],
      ['Reputazione di quartiere', `${d.reputazione}`],
      ['Favori ai vicini del Lotto 24', `${favours}/4`],
      ['Missioni secondarie', `${side}/${sideTot}`],
      ['Pagine del diario', `${d.diary.length}`],
      ['Oggetto leggendario', 'Le Chiavi di Casa'],
    ];
    this.time.delayedCall(650, () => {
      this.add.bitmapText(320, 82, 'font_gold', 'FINE DEL CAPITOLO 1', 22).setOrigin(0.5).setScale(0.9);
      this.add.bitmapText(320, 104, 'font', 'Il Risveglio dell\'Eroe', 11).setOrigin(0.5).setTint(0x5a3010);
      rows.forEach(([k, v], j) => {
        const y = 128 + j * 18;
        const a = this.add.bitmapText(130, y, 'font', k, 11).setTint(0x4a2a10).setAlpha(0);
        const b = this.add.bitmapText(510, y, 'font', v, 11).setOrigin(1, 0).setTint(0x8a3010).setAlpha(0);
        this.tweens.add({ targets: [a, b], alpha: 1, duration: 300, delay: j * 220 });
      });
      this.time.delayedCall(rows.length * 220 + 400, () => {
        text(this, 320, 300, 'Continua nel Capitolo 2: La Pianura dell\'Attesa', { tint: C.gold }).setOrigin(0.5);
        button(this, 270, 320, 100, 'Al titolo', () => { AudioManager.stop(); this.scene.start('Title'); });
      });
    });
  }
}
