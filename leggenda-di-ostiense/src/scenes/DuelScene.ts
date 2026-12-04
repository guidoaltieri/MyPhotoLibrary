// Presentazione del boss (bordi scuri, zoom, colpo di musica, cartiglio con nome e titoli)
// e duello a parole: risposte giuste tolgono Ostinazione, quelle sbagliate Pazienza.
import Phaser from 'phaser';
import { DATA } from '../systems/Data';
import { GameState } from '../systems/GameState';
import { AudioManager } from '../systems/AudioManager';
import { DialogueManager, cond, fmtText } from '../systems/DialogueManager';
import { text, C } from '../ui/widgets';

export class DuelScene extends Phaser.Scene {
  cfg: any; done!: () => void;
  ost = 0; pips: Phaser.GameObjects.Image[] = [];
  constructor() { super('Duel'); }
  init(d: { id: string; done: () => void }) { this.cfg = DATA.duels[d.id]; this.done = d.done; }

  async create() {
    const map = this.scene.get('Map') as any;
    const boss = DATA.bosses[this.cfg.boss];
    const npc = map.npcs.get(this.cfg.npc);
    const cam = map.cameras.main as Phaser.Cameras.Scene2D.Camera;
    const prevMusic = AudioManager.playing;
    this.scene.bringToTop(); this.scene.bringToTop('Dialogue');
    // 1. presentazione
    AudioManager.stop(0.1);
    AudioManager.sfx('drum');
    const vig = this.add.image(320, 180, 'fx_vignette').setDisplaySize(640, 360).setAlpha(0);
    this.tweens.add({ targets: vig, alpha: 1, duration: 400 });
    if (npc) { cam.stopFollow(); cam.pan(npc.sprite.x, npc.sprite.y - 20, 600, 'Sine.easeOut'); cam.zoomTo(2, 600, 'Sine.easeOut'); }
    await this.wait(800);
    AudioManager.play('boss', { fade: 0.05 });
    // cartiglio
    const scroll = this.add.nineslice(320, 232, 'frame_parchment', undefined, 10, 70, 8, 8, 8, 8).setOrigin(0.5);
    this.tweens.add({ targets: scroll, width: 420, duration: 500, ease: 'Back.easeOut' });
    await this.wait(450);
    const name = this.add.bitmapText(320, 214, 'font_gold', boss.name, 22).setOrigin(0.5).setAlpha(0).setScale(1.6);
    const titles = this.add.bitmapText(320, 244, 'font', boss.titles.join(' · '), 11).setOrigin(0.5).setTint(0x5a3010).setAlpha(0);
    this.tweens.add({ targets: name, alpha: 1, scale: 1, duration: 400, ease: 'Back.easeOut' });
    this.tweens.add({ targets: titles, alpha: 1, duration: 500, delay: 350 });
    this.cameras.main.shake(250, 0.01);
    AudioManager.sfx('hit');
    await this.wait(2600);
    this.tweens.add({ targets: [scroll, name, titles], alpha: 0, duration: 400 });
    await this.wait(400);
    scroll.destroy(); name.destroy(); titles.destroy();
    if (npc) { cam.zoomTo(1.5, 500); }

    // 2. barra dell'Ostinazione
    this.ost = this.cfg.ostinazione;
    const hdr = this.add.nineslice(320, 24, 'frame_gold', undefined, 300, 34, 8, 8, 8, 8).setOrigin(0.5, 0);
    const bn = text(this, 320, 30, boss.name, { tint: C.gold }).setOrigin(0.5, 0);
    const ol = text(this, 210, 43, 'OSTINAZIONE', { tint: C.cream, font: 'font' });
    this.pips = [];
    for (let i = 0; i < this.ost; i++) this.pips.push(this.add.image(300 + i * 16, 47, 'fx_spark').setScale(1.4).setTint(0xe85a3a));
    void hdr; void bn; void ol;

    // 3. duello
    await DialogueManager.runNode({ nodes: { default: this.cfg.intro } }, 'default', this.cfg.npc);
    let turn = 0, won = false, retreat = false;
    while (turn < this.cfg.turns.length && GameState.d.pazienza > 0) {
      const T = this.cfg.turns[turn];
      await DialogueManager.runNode({ nodes: { default: [{ say: T.line }] } }, 'default', this.cfg.npc);
      const opts = Phaser.Utils.Array.Shuffle((T.choices as any[]).filter((c) => !c.requires || cond(c.requires)).slice());
      const special = this.cfg.special && cond(this.cfg.special.if) ? this.cfg.special : null;
      const list = [...opts, ...(special ? [{ ...special, special: true }] : []), { text: this.cfg.retreat ?? 'Lasciamo perdere, torno dopo.', retreat: true }];
      this.depthHold(true);
      const pick = await DialogueManager.ask(list.map((o) => o.text));
      this.depthHold(false);
      const c = list[pick];
      if (c.retreat) { retreat = true; break; }
      if (c.special) {
        await DialogueManager.runNode({ nodes: { default: c.reply } }, 'default', this.cfg.npc);
        while (this.ost > 0) this.hitBoss();
        won = true; break;
      }
      if (c.correct) {
        await DialogueManager.runNode({ nodes: { default: [...(c.reply ?? [])] } }, 'default', this.cfg.npc);
        for (let k = 0; k < (c.damage ?? 1); k++) this.hitBoss();
        await this.wait(400);
        if (this.ost <= 0) { won = true; break; }
        turn++;
      } else {
        const atk = this.cfg.attacks[c.attack] ?? { text: '...', damage: 10 };
        AudioManager.sfx('hurt');
        this.cameras.main.shake(200, 0.006);
        await DialogueManager.runNode({ nodes: { default: [...(c.reply ?? []), { say: atk.text }, { pazienza: -atk.damage }] } }, 'default', this.cfg.npc);
        if (GameState.d.pazienza <= 0) break;
      }
    }
    // 4. esito
    for (const o of this.children.list.slice()) o.destroy();
    if (npc) { cam.zoomTo(1, 500); cam.startFollow(map.player.sprite, true, 0.12, 0.12); }
    if (won) {
      AudioManager.play('victory', { fade: 0.05, onEnd: () => AudioManager.play(prevMusic ?? 'realm01') });
      const t = this.add.bitmapText(320, 150, 'font_gold', 'VITTORIA!', 22).setOrigin(0.5).setScale(0.2);
      this.tweens.add({ targets: t, scale: 1.3, duration: 500, ease: 'Back.easeOut' });
      await this.wait(1600); t.destroy();
      GameState.setFlag('duello_vinto_' + this.cfg.boss);
      await DialogueManager.runNode({ nodes: { default: this.cfg.win } }, 'default', this.cfg.npc);
    } else {
      AudioManager.play(prevMusic ?? 'realm01');
      if (retreat && GameState.d.pazienza > 0) await DialogueManager.runNode({ nodes: { default: this.cfg.lose ?? [] } }, 'default', this.cfg.npc);
    }
    this.scene.stop();
    this.done();
  }
  depthHold(on: boolean) { DialogueManager.depth += on ? 1 : -1; }
  hitBoss() {
    if (this.ost <= 0) return;
    this.ost--;
    const p = this.pips[this.ost];
    if (p) { this.tweens.add({ targets: p, scale: 3, alpha: 0, duration: 400 }); }
    AudioManager.sfx('hit');
    this.cameras.main.flash(150, 255, 230, 160);
    const map = this.scene.get('Map') as any;
    map.cameras.main.shake(200, 0.006);
  }
  wait(ms: number) { return new Promise<void>((r) => this.time.delayedCall(ms, r)); }
}
export { fmtText };
