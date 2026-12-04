// Dialoghi: riquadro in basso con ritratto in pixel art, nome e testo lettera per lettera
// con la "voce" bla-bla del personaggio. Il Narratore parla su pergamena dorata.
import Phaser from 'phaser';
import { DialogueManager, DialogueUI } from '../systems/DialogueManager';
import { GameState } from '../systems/GameState';
import { AudioManager } from '../systems/AudioManager';
import { DATA } from '../systems/Data';
import { panel, text, C } from '../ui/widgets';

export class DialogueScene extends Phaser.Scene implements DialogueUI {
  box!: Phaser.GameObjects.Container;
  frame!: Phaser.GameObjects.NineSlice;
  portrait!: Phaser.GameObjects.Image;
  pframe!: Phaser.GameObjects.NineSlice;
  nameT!: Phaser.GameObjects.BitmapText;
  body!: Phaser.GameObjects.BitmapText;
  arrow!: Phaser.GameObjects.BitmapText;
  narr!: Phaser.GameObjects.Container;
  narrFrame!: Phaser.GameObjects.NineSlice;
  narrText!: Phaser.GameObjects.BitmapText;
  center!: Phaser.GameObjects.BitmapText;
  black!: Phaser.GameObjects.Rectangle;
  choiceObjs: Phaser.GameObjects.GameObject[] = [];
  advance: (() => void) | null = null;
  typing = false; full = ''; shown = 0; typeEv?: Phaser.Time.TimerEvent;

  constructor() { super('Dialogue'); }
  create() {
    this.black = this.add.rectangle(0, 0, 640, 360, 0x000000).setOrigin(0).setAlpha(0);
    this.frame = panel(this, 0, 0, 600, 78);
    this.pframe = this.add.nineslice(8, 8, 'frame_slot_gold', undefined, 60, 60, 6, 6, 6, 6).setOrigin(0);
    this.portrait = this.add.image(38, 38, 'portrait:sora_lella');
    this.nameT = text(this, 78, 8, '', { tint: C.gold });
    this.body = text(this, 78, 23, '', { tint: C.cream, maxW: 506 });
    this.arrow = text(this, 586, 64, 'v', { tint: C.gold });
    this.tweens.add({ targets: this.arrow, y: 66, duration: 300, yoyo: true, repeat: -1 });
    this.box = this.add.container(20, 276, [this.frame, this.pframe, this.portrait, this.nameT, this.body, this.arrow]).setVisible(false);
    this.narrFrame = this.add.nineslice(0, 0, 'frame_parchment', undefined, 460, 56, 8, 8, 8, 8).setOrigin(0);
    this.narrText = this.add.bitmapText(230, 28, 'font', '', 11).setOrigin(0).setTint(0x4a2a10).setMaxWidth(430);
    this.narr = this.add.container(90, 70, [this.narrFrame, this.narrText]).setVisible(false);
    this.center = this.add.bitmapText(320, 180, 'font_gold_small', '', 11).setOrigin(0).setMaxWidth(460).setVisible(false);
    DialogueManager.setUI(this);
    this.input.keyboard!.on('keydown', (ev: KeyboardEvent) => { if (['KeyE', 'Space', 'Enter'].includes(ev.code)) this.next(); });
    this.input.on('pointerdown', () => { if (!this.choiceObjs.length) this.next(); });
  }
  next() {
    if (this.typing) { this.finishTyping(); return; }
    const a = this.advance; this.advance = null; a?.();
  }
  finishTyping() { this.typeEv?.remove(); this.typing = false; this.shown = this.full.length; this.target().setText(this.full); this.arrow.setVisible(true); }
  targetKind: 'box' | 'narr' | 'center' = 'box';
  target() { return this.targetKind === 'box' ? this.body : this.targetKind === 'narr' ? this.narrText : this.center; }

  say(who: string, s: string, opts: { center?: boolean } = {}): Promise<void> {
    return new Promise((resolve) => {
      this.scene.bringToTop();
      const isNarr = who === 'narratore';
      if (isNarr && !GameState.dream) { resolve(); return; } // nella giornata vera il narratore tace
      this.box.setVisible(false); this.narr.setVisible(false); this.center.setVisible(false);
      let voice = DATA.characters[who]?.voice ?? { base: 300, wave: 'square' };
      if (opts.center) {
        this.targetKind = 'center';
        this.black.setAlpha(1); this.center.setVisible(true);
      } else if (isNarr) {
        this.targetKind = 'narr';
        this.narr.setVisible(true);
        this.black.setAlpha(0);
      } else {
        this.targetKind = 'box';
        this.black.setAlpha(0);
        this.frame.setTexture(GameState.dream ? 'frame_gold' : 'frame_grey');
        this.pframe.setTexture(GameState.dream ? 'frame_slot_gold' : 'frame_slot');
        const c = DATA.characters[who];
        let nm = c?.household ? GameState.nameOf(who, c.name) : (GameState.dream && c?.epic ? c.epic : c?.name ?? who);
        if (who === 'protagonista') { nm = GameState.d.name; voice = { base: GameState.d.look.genere === 'donna' ? 420 : 300, wave: 'square' }; }
        const pk = 'portrait:' + who;
        const hasP = this.textures.exists(pk);
        this.portrait.setVisible(hasP).setTexture(hasP ? pk : 'portrait:sora_lella');
        this.pframe.setVisible(hasP);
        this.nameT.setX(hasP ? 78 : 12); this.body.setX(hasP ? 78 : 12).setMaxWidth(hasP ? 506 : 570);
        this.nameT.setText(nm);
        this.box.setVisible(true);
      }
      this.full = s; this.shown = 0; this.typing = true; this.arrow.setVisible(false);
      const tgt = this.target();
      // il blocco di testo viene centrato una volta sola sul testo completo, su pixel interi
      if (this.targetKind !== 'box') {
        tgt.setText(s);
        const [cx, cy] = this.targetKind === 'narr' ? [230, 28] : [320, 180];
        tgt.setPosition(Math.round(cx - tgt.width / 2), Math.round(cy - tgt.height / 2));
      }
      tgt.setText('');
      const speed = isNarr ? 34 : 22;
      this.typeEv = this.time.addEvent({
        delay: speed, loop: true, callback: () => {
          this.shown++;
          tgt.setText(this.full.slice(0, this.shown));
          const ch = this.full[this.shown - 1];
          if (ch && ch !== ' ' && this.shown % 2 === 0) AudioManager.blip(voice.base, voice.wave);
          if (this.shown >= this.full.length) this.finishTyping();
        },
      });
      this.advance = () => { if (opts.center) this.center.setVisible(false); resolve(); };
      const auto = (window as any).__auto;
      if (auto) { auto.log?.push(`${who}: ${s}`); this.time.delayedCall(auto.delay ?? 20, () => { this.finishTyping(); this.next(); }); }
    });
  }
  choose(options: string[]): Promise<number> {
    return new Promise((resolve) => {
      this.scene.bringToTop();
      this.arrow.setVisible(false);
      const w = Math.min(560, Math.max(200, ...options.map((o) => o.length * 6 + 40)));
      const h = options.length * 16 + 14;
      const x = 620 - w, y = (this.box.visible ? 270 : 330) - h;
      const bg = panel(this, x, y, w, h);
      this.choiceObjs.push(bg);
      let k = 0;
      const rows = options.map((o, i) => {
        const t = text(this, x + 22, y + 8 + i * 16, o, { tint: C.cream, maxW: w - 30 });
        const hit = this.add.rectangle(x + 4, y + 5 + i * 16, w - 8, 16, 0xffffff, 0.001).setOrigin(0).setInteractive({ useHandCursor: true });
        hit.on('pointerover', () => { k = i; hl(); });
        hit.on('pointerdown', () => done(i));
        this.choiceObjs.push(t, hit);
        return t;
      });
      const cur = text(this, x + 10, y + 8, '>', { tint: C.gold });
      this.choiceObjs.push(cur);
      const hl = () => { rows.forEach((r, i) => (i === k ? r.setTint(C.gold) : r.setTint(C.cream))); cur.setY(y + 8 + k * 16); AudioManager.sfx('select'); };
      const onKey = (ev: KeyboardEvent) => {
        if (ev.code === 'ArrowDown' || ev.code === 'KeyS') { k = (k + 1) % options.length; hl(); }
        else if (ev.code === 'ArrowUp' || ev.code === 'KeyW') { k = (k + options.length - 1) % options.length; hl(); }
        else if (['KeyE', 'Space', 'Enter'].includes(ev.code)) done(k);
        else { const n = parseInt(ev.key, 10); if (n >= 1 && n <= options.length) done(n - 1); }
      };
      const done = (i: number) => {
        this.input.keyboard!.off('keydown', onKey);
        for (const o of this.choiceObjs) o.destroy();
        this.choiceObjs = [];
        AudioManager.sfx('confirm');
        // evita che lo stesso tasto faccia avanzare il dialogo successivo
        this.advance = null;
        this.time.delayedCall(30, () => resolve(i));
      };
      this.time.delayedCall(60, () => this.input.keyboard!.on('keydown', onKey));
      rows[0].setTint(C.gold);
      const auto = (window as any).__auto;
      if (auto) {
        // nei test: sceglie la prima opzione che contiene una delle parole preferite
        const pref: string[] = auto.prefer ?? [];
        let pick = 0;
        for (const p of pref) { const i = options.findIndex((o) => o.includes(p)); if (i >= 0) { pick = i; break; } }
        auto.log?.push(`> ${options[pick]}`);
        this.time.delayedCall(auto.delay ?? 20, () => done(pick));
      }
    });
  }
  close() {
    this.box.setVisible(false); this.narr.setVisible(false); this.center.setVisible(false);
    this.tweens.add({ targets: this.black, alpha: 0, duration: 500 });
  }
}
