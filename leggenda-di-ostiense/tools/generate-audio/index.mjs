// npm run assets genera anche la musica: temi chiptune per reame, composti qui in notazione
// compatta e salvati come JSON; il gioco li suona con un sintetizzatore Web Audio.
import { saveJSON } from '../lib/png.mjs';

const NOTE = { C: 0, 'C#': 1, Db: 1, D: 2, 'D#': 3, Eb: 3, E: 4, F: 5, 'F#': 6, Gb: 6, G: 7, 'G#': 8, Ab: 8, A: 9, 'A#': 10, Bb: 10, B: 11 };
const midi = (n) => { const m = n.match(/^([A-G][b#]?)(-?\d)$/); return 12 * (+m[2] + 1) + NOTE[m[1]]; };
/** "C5/4 -/4 E5/8" -> [[step, midi, len, vel]] */
function seq(str, start = 0, vel = 1) {
  const out = []; let t = start;
  for (const tok of str.trim().split(/\s+/)) {
    if (tok === '|') continue;
    const [n, l] = tok.split('/'); const len = +l;
    if (n !== '-') out.push([t, midi(n), len, vel]);
    t += len;
  }
  return out;
}
const CH = { maj: [0, 4, 7], min: [0, 3, 7], dom7: [0, 4, 7, 10], m7: [0, 3, 7, 10], dim: [0, 3, 6], sus: [0, 5, 7] };
function chordNotes(sym) { // "F", "Dm", "C7", "Bb", "A"
  const m = sym.match(/^([A-G][b#]?)(m7|m|7|dim|sus)?$/);
  const root = NOTE[m[1]]; const q = m[2] === 'm' ? 'min' : m[2] === '7' ? 'dom7' : m[2] === 'm7' ? 'm7' : m[2] === 'dim' ? 'dim' : m[2] === 'sus' ? 'sus' : 'maj';
  return { root, tones: CH[q] };
}
/** accompagnamento: basso, arpeggio, accordi tenuti */
function accomp(chords, { barSteps = 16, bassOct = 2, arpOct = 4, bassPattern = [0, 8], arpRate = 2, arpShape = [0, 1, 2, 1], pad = false, padOct = 4 } = {}) {
  const bass = [], arp = [], pads = [];
  chords.forEach((bar, i) => {
    const parts = bar.split(' ');
    const per = barSteps / parts.length;
    parts.forEach((sym, k) => {
      const t0 = i * barSteps + k * per;
      const { root, tones } = chordNotes(sym);
      const base = 12 * (bassOct + 1) + root;
      for (const p of bassPattern) if (p < per) bass.push([t0 + p, base + (p % 8 === 4 ? 7 : 0), Math.min(per - p, bassPattern.length > 2 ? 2 : 6), 1]);
      for (let s = 0; s < per; s += arpRate) {
        const idx = arpShape[(s / arpRate) % arpShape.length] % tones.length;
        arp.push([t0 + s, 12 * (arpOct + 1) + root + tones[idx] + (idx === 0 && s % (arpRate * 4) === arpRate * 2 ? 12 : 0), arpRate, 0.8]);
      }
      if (pad) for (const tt of tones.slice(0, 3)) pads.push([t0, 12 * (padOct + 1) + root + tt, per, 0.6]);
    });
  });
  return { bass, arp, pads };
}
function drums(bars, { barSteps = 16, kick = [0, 8], snare = [8], hat = [0, 2, 4, 6, 8, 10, 12, 14], fill = true } = {}) {
  const k = [], s = [], h = [];
  for (let b = 0; b < bars; b++) {
    const o = b * barSteps;
    kick.forEach((x) => k.push([o + x, 36, 1, 1]));
    snare.forEach((x) => s.push([o + x, 38, 1, 1]));
    hat.forEach((x, i) => h.push([o + x, 42, 1, i % 2 ? 0.5 : 0.8]));
    if (fill && b % 4 === 3) [12, 13, 14, 15].forEach((x) => s.push([o + x, 38, 1, 0.6]));
  }
  return { k, s, h };
}
function song(id, bpm, bars, tracks, loop = true, barSteps = 16) {
  saveJSON(`public/assets/audio/music/${id}.json`, { id, bpm, stepsPerBeat: 4, length: bars * barSteps, loop, tracks });
  console.log('[audio]', id, bars, 'battute');
}

// ---------- Reame 1: Il Villaggio delle Origini (Fa maggiore, pastorale) ----------
{
  const chords = ['F', 'C', 'Dm', 'Bb', 'F', 'C', 'Bb C', 'F', 'Dm', 'A', 'Bb', 'F', 'Gm', 'C', 'A', 'C7'];
  const mel = seq(`A4/4 C5/4 F5/6 E5/2 | D5/4 C5/4 G4/8 | A4/4 D5/4 F5/4 E5/4 | D5/6 C5/2 Bb4/8 |
    A4/4 C5/4 F5/4 A5/4 | G5/6 F5/2 E5/8 | D5/4 F5/4 E5/4 G5/4 | F5/12 -/4 |
    F5/4 E5/4 D5/4 A4/4 | C#5/6 E5/2 A5/8 | Bb5/4 A5/4 G5/4 F5/4 | A5/8 F5/8 |
    G5/4 F5/4 D5/4 Bb4/4 | C5/6 D5/2 E5/8 | E5/4 C#5/4 A4/4 C#5/4 | E5/8 G5/6 -/2`);
  const counter = seq(`-/8 F4/8 | -/8 E4/8 | -/8 F4/8 | -/8 D4/8 | -/8 C4/8 | -/8 E4/8 | -/8 G4/8 | A4/8 C5/8 |
    -/8 A4/8 | -/8 C#5/8 | -/8 D5/8 | -/8 C5/8 | -/8 Bb4/8 | -/8 G4/8 | -/8 E4/8 | -/8 Bb4/8`, 0, 0.6);
  const a = accomp(chords, { bassPattern: [0, 6, 8, 12], arpShape: [0, 1, 2, 1, 0, 2, 1, 2] });
  const d = drums(16, { kick: [0, 8], snare: [], hat: [4, 12], fill: false });
  song('realm01', 104, 16, [
    { wave: 'pulse25', gain: 0.11, env: 'lead', notes: mel },
    { wave: 'triangle', gain: 0.07, env: 'lead', notes: counter },
    { wave: 'triangle', gain: 0.16, env: 'bass', notes: a.bass },
    { wave: 'pulse12', gain: 0.035, env: 'pluck', notes: a.arp },
    { wave: 'noise', gain: 0.05, env: 'hat', notes: d.h },
    { wave: 'kick', gain: 0.18, env: 'kick', notes: d.k },
  ]);
  // variante "il tempo stringe"
  const ct = ['Dm', 'Bb', 'C', 'A', 'Dm', 'Bb', 'Gm', 'A'];
  const melT = seq(`D5/2 -/2 D5/2 F5/2 A5/4 G5/4 | F5/2 -/2 F5/2 D5/2 Bb4/8 | C5/2 -/2 C5/2 E5/2 G5/4 F5/4 | E5/4 C#5/4 A4/8 |
    D5/2 -/2 D5/2 F5/2 A5/4 D6/4 | C6/4 Bb5/4 F5/8 | G5/4 Bb5/4 D6/4 C6/4 | A5/8 C#6/8`);
  const at = accomp(ct, { bassPattern: [0, 2, 4, 6, 8, 10, 12, 14], arpRate: 1, arpShape: [0, 1, 2, 3] });
  const dt = drums(8, { kick: [0, 4, 8, 12], snare: [4, 12] });
  song('realm01_tension', 138, 8, [
    { wave: 'pulse25', gain: 0.1, env: 'lead', notes: melT },
    { wave: 'triangle', gain: 0.16, env: 'bass', notes: at.bass },
    { wave: 'pulse12', gain: 0.03, env: 'pluck', notes: at.arp },
    { wave: 'noise', gain: 0.05, env: 'hat', notes: dt.h },
    { wave: 'snare', gain: 0.08, env: 'snare', notes: dt.s },
    { wave: 'kick', gain: 0.2, env: 'kick', notes: dt.k },
  ]);
}
// ---------- casa: carillon del risveglio ----------
{
  const chords = ['F', 'Dm', 'Bb', 'C', 'F', 'Dm', 'Gm', 'C'];
  const mel = seq(`C6/4 A5/4 F5/4 A5/4 | D6/4 A5/4 F5/8 | D6/4 C6/4 Bb5/4 A5/4 | G5/12 -/4 |
    C6/4 A5/4 F5/4 C6/4 | F6/6 E6/2 D6/8 | Bb5/4 D6/4 G5/4 Bb5/4 | C6/8 E5/8`);
  const a = accomp(chords, { bassOct: 3, arpOct: 4, arpRate: 4, arpShape: [0, 1, 2, 1], bassPattern: [0] });
  song('realm01_casa', 84, 8, [
    { wave: 'sine', gain: 0.16, env: 'bell', notes: mel },
    { wave: 'triangle', gain: 0.1, env: 'pluck', notes: a.arp },
    { wave: 'triangle', gain: 0.12, env: 'bass', notes: a.bass },
  ]);
}
// ---------- titolo: fanfara solenne ----------
{
  const chords = ['C', 'G', 'Am', 'F', 'C', 'G', 'F G', 'C'];
  const mel = seq(`E5/8 G5/8 | D5/8 B4/8 | C5/4 E5/4 A5/8 | A5/4 G5/4 F5/8 | E5/4 G5/4 C6/8 | B5/8 D5/8 | A5/8 B5/8 | C6/16`);
  const harm = seq(`C5/8 E5/8 | B4/8 G4/8 | A4/8 C5/8 | F5/4 E5/4 C5/8 | C5/8 E5/8 | G5/8 B4/8 | F5/8 G5/8 | E5/16`, 0, 0.7);
  const a = accomp(chords, { bassPattern: [0, 8], arpRate: 2, pad: true });
  const d = drums(8, { kick: [0], snare: [], hat: [0, 8], fill: true });
  song('title', 78, 8, [
    { wave: 'saw', gain: 0.06, env: 'brass', notes: mel },
    { wave: 'pulse25', gain: 0.05, env: 'brass', notes: harm },
    { wave: 'triangle', gain: 0.16, env: 'bass', notes: a.bass },
    { wave: 'pulse12', gain: 0.03, env: 'pluck', notes: a.arp },
    { wave: 'snare', gain: 0.05, env: 'snare', notes: d.s },
    { wave: 'kick', gain: 0.2, env: 'kick', notes: d.k },
  ]);
}
// ---------- boss: duello ----------
{
  const chords = ['Em', 'C', 'D', 'B', 'Em', 'C', 'Am', 'B'];
  const mel = seq(`E5/2 -/2 E5/2 G5/2 B5/4 A5/4 | G5/4 E5/4 C5/8 | D5/2 -/2 D5/2 F#5/2 A5/4 G5/4 | F#5/4 D#5/4 B4/8 |
    E5/2 -/2 G5/2 B5/2 E6/4 D6/4 | C6/4 B5/4 G5/8 | A5/4 C6/4 E6/4 C6/4 | B5/8 D#6/8`);
  const a = accomp(chords, { bassPattern: [0, 2, 4, 6, 8, 10, 12, 14], arpRate: 1, arpShape: [0, 2, 1, 2] });
  const d = drums(8, { kick: [0, 6, 8, 14], snare: [4, 12] });
  song('boss', 150, 8, [
    { wave: 'saw', gain: 0.06, env: 'lead', notes: mel },
    { wave: 'pulse25', gain: 0.04, env: 'lead', notes: mel.map(([t, m, l, v]) => [t, m - 12, l, v * 0.6]) },
    { wave: 'triangle', gain: 0.17, env: 'bass', notes: a.bass },
    { wave: 'pulse12', gain: 0.03, env: 'pluck', notes: a.arp },
    { wave: 'noise', gain: 0.05, env: 'hat', notes: d.h },
    { wave: 'snare', gain: 0.09, env: 'snare', notes: d.s },
    { wave: 'kick', gain: 0.22, env: 'kick', notes: d.k },
  ]);
}
// ---------- fanfara dell'oggetto leggendario ----------
song('fanfare', 120, 3, [
  { wave: 'saw', gain: 0.08, env: 'brass', notes: seq(`Bb4/2 Bb4/2 Bb4/2 F5/10 | D5/4 F5/4 Bb5/8 | Bb5/16`) },
  { wave: 'pulse25', gain: 0.06, env: 'brass', notes: seq(`D4/2 D4/2 D4/2 A4/10 | F4/4 A4/4 D5/8 | F5/16`) },
  { wave: 'triangle', gain: 0.16, env: 'bass', notes: seq(`Bb2/6 -/10 | F2/8 Bb2/8 | Bb2/16`) },
  { wave: 'snare', gain: 0.08, env: 'snare', notes: seq(`C3/1 C3/1 C3/1 C3/1 C3/1 C3/1 -/10 | -/16 | C3/16`) },
], false);
// ---------- vittoria del duello ----------
song('victory', 132, 2, [
  { wave: 'pulse25', gain: 0.1, env: 'lead', notes: seq(`C5/2 E5/2 G5/2 C6/6 -/4 | G5/2 C6/2 E6/12`) },
  { wave: 'triangle', gain: 0.16, env: 'bass', notes: seq(`C3/8 G2/8 | C3/16`) },
], false);
// ---------- la Scala degli Innamorati: crescendo epico ----------
{
  const chords = ['Bb', 'C', 'Dm', 'F', 'Bb', 'C', 'F', 'F'];
  const a = accomp(chords, { arpRate: 1, arpShape: [0, 1, 2, 1, 2, 0, 1, 2], pad: true, padOct: 4 });
  const mel = seq(`-/16 | -/16 | D5/8 F5/8 | A5/16 | Bb5/8 A5/4 G5/4 | E5/8 G5/8 | A5/16 | F5/16`);
  song('scala', 96, 8, [
    { wave: 'saw', gain: 0.055, env: 'brass', notes: mel },
    { wave: 'pulse25', gain: 0.03, env: 'pad', notes: a.pads },
    { wave: 'pulse12', gain: 0.035, env: 'pluck', notes: a.arp.map(([t, m, l, v]) => [t, m, l, v * (0.4 + t / 128 * 0.8)]) },
    { wave: 'triangle', gain: 0.17, env: 'bass', notes: a.bass },
    { wave: 'snare', gain: 0.06, env: 'snare', notes: drums(8, { kick: [], snare: [], hat: [], fill: true }).s.filter(([t]) => t > 64) },
  ], false);
}
// ---------- fine capitolo ----------
{
  const chords = ['C', 'Am', 'F', 'G', 'C', 'Am', 'F G', 'C'];
  const mel = seq(`G5/6 E5/2 C5/8 | A5/6 G5/2 E5/8 | F5/4 A5/4 C6/6 B5/2 | B5/8 G5/8 | G5/6 E5/2 C6/8 | E6/6 D6/2 C6/8 | A5/8 B5/8 | C6/16`);
  const a = accomp(chords, { arpRate: 2, pad: true });
  song('ending', 88, 8, [
    { wave: 'pulse25', gain: 0.1, env: 'lead', notes: mel },
    { wave: 'triangle', gain: 0.16, env: 'bass', notes: a.bass },
    { wave: 'sine', gain: 0.06, env: 'pad', notes: a.pads },
    { wave: 'pulse12', gain: 0.03, env: 'pluck', notes: a.arp },
  ]);
}
