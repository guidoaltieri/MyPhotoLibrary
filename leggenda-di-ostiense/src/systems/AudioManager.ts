// Musica chiptune ed effetti sintetizzati con Web Audio. L'audio parte solo dopo il primo
// clic/tasto (regola dei browser). Nel sogno la musica non si ferma mai; nella giornata
// vera solo suoni d'ambiente.
type Note = [number, number, number, number];
interface Song { id: string; bpm: number; stepsPerBeat: number; length: number; loop: boolean; tracks: { wave: string; gain: number; env: string; notes: Note[] }[] }

const ENV: Record<string, [number, number, number, number]> = {
  // attack, decay, sustain, release (secondi / livello)
  lead: [0.005, 0.12, 0.55, 0.08], bass: [0.005, 0.08, 0.7, 0.05], pluck: [0.002, 0.09, 0.0, 0.04],
  brass: [0.03, 0.2, 0.7, 0.15], pad: [0.25, 0.3, 0.7, 0.5], bell: [0.002, 0.6, 0.0, 0.3],
  hat: [0.001, 0.03, 0, 0.02], snare: [0.001, 0.12, 0, 0.05], kick: [0.001, 0.15, 0, 0.05],
};

class AudioManagerImpl {
  ctx: AudioContext | null = null;
  master!: GainNode; musicBus!: GainNode; sfxBus!: GainNode; ambBus!: GainNode;
  songs: Record<string, Song> = {};
  waves: Record<string, PeriodicWave> = {};
  noise!: AudioBuffer;
  current: { song: Song; start: number; step: number; gain: GainNode; id: string; onEnd?: () => void } | null = null;
  fading: GainNode[] = [];
  timer: number | null = null;
  musicVolume = 0.8; sfxVolume = 0.9;
  wanted: string | null = null;
  ambientOn = false; ambTimer: number | null = null; ambNodes: AudioNode[] = [];
  unlocked = false;

  async loadSongs(ids: string[], base = 'assets/audio/music/') {
    await Promise.all(ids.map(async (id) => { try { this.songs[id] = await (await fetch(base + id + '.json')).json(); } catch { /* ignora */ } }));
  }
  unlock() {
    if (this.unlocked) return;
    try {
      this.ctx = new AudioContext();
      this.master = this.ctx.createGain(); this.master.gain.value = 0.9; this.master.connect(this.ctx.destination);
      const comp = this.ctx.createDynamicsCompressor(); comp.connect(this.master);
      this.musicBus = this.ctx.createGain(); this.musicBus.gain.value = this.musicVolume; this.musicBus.connect(comp);
      this.sfxBus = this.ctx.createGain(); this.sfxBus.gain.value = this.sfxVolume; this.sfxBus.connect(comp);
      this.ambBus = this.ctx.createGain(); this.ambBus.gain.value = 0.6; this.ambBus.connect(comp);
      const pulse = (duty: number) => { const n = 32, re = new Float32Array(n), im = new Float32Array(n); for (let k = 1; k < n; k++) im[k] = (2 / (k * Math.PI)) * Math.sin(k * Math.PI * duty); return this.ctx!.createPeriodicWave(re, im); };
      this.waves.pulse25 = pulse(0.25); this.waves.pulse12 = pulse(0.125); this.waves.square = pulse(0.5);
      const len = this.ctx.sampleRate; this.noise = this.ctx.createBuffer(1, len, this.ctx.sampleRate);
      const d = this.noise.getChannelData(0); for (let i = 0; i < len; i++) d[i] = Math.random() * 2 - 1;
      this.unlocked = true;
      this.timer = window.setInterval(() => this.schedule(), 25);
      if (this.wanted) { const w = this.wanted; this.wanted = null; this.play(w); }
      if (this.ambientOn) this.startAmbient();
    } catch { /* audio non disponibile */ }
  }
  setVolumes(music: number, sfx: number) {
    this.musicVolume = music; this.sfxVolume = sfx;
    if (this.ctx) { this.musicBus.gain.value = music; this.sfxBus.gain.value = sfx; }
  }
  /** avvia un tema con dissolvenza incrociata */
  play(id: string, { fade = 0.8, onEnd }: { fade?: number; onEnd?: () => void } = {}) {
    if (!this.ctx) { this.wanted = id; return; }
    if (this.current?.id === id) return;
    const song = this.songs[id]; if (!song) return;
    this.fadeOutCurrent(fade);
    const g = this.ctx.createGain(); g.gain.setValueAtTime(0.0001, this.ctx.currentTime);
    g.gain.exponentialRampToValueAtTime(1, this.ctx.currentTime + Math.max(0.05, fade));
    g.connect(this.musicBus);
    this.current = { song, start: this.ctx.currentTime + 0.05, step: 0, gain: g, id, onEnd };
  }
  stop(fade = 0.6) { this.fadeOutCurrent(fade); this.current = null; this.wanted = null; }
  get playing() { return this.current?.id ?? null; }
  private fadeOutCurrent(fade: number) {
    if (!this.current || !this.ctx) return;
    const g = this.current.gain; const t = this.ctx.currentTime;
    g.gain.cancelScheduledValues(t); g.gain.setValueAtTime(g.gain.value, t); g.gain.exponentialRampToValueAtTime(0.0001, t + Math.max(0.05, fade));
    setTimeout(() => g.disconnect(), (fade + 0.2) * 1000);
  }
  private schedule() {
    if (!this.ctx || !this.current) return;
    const c = this.current; const s = c.song;
    const stepDur = 60 / s.bpm / s.stepsPerBeat;
    const ahead = this.ctx.currentTime + 0.12;
    while (c.start + c.step * stepDur < ahead) {
      const st = c.step % s.length;
      if (c.step > 0 && st === 0 && !s.loop) {
        const cb = c.onEnd; this.current = null;
        setTimeout(() => { c.gain.disconnect(); cb?.(); }, 300);
        return;
      }
      const when = c.start + c.step * stepDur;
      for (const tr of s.tracks) for (const n of tr.notes) if (n[0] === st) this.voice(tr.wave, n[1], n[2] * stepDur, tr.gain * n[3], tr.env, when, c.gain);
      c.step++;
    }
  }
  private voice(wave: string, midi: number, dur: number, gain: number, env: string, when: number, out: AudioNode) {
    const ctx = this.ctx!;
    const [a, d, s, r] = ENV[env] ?? ENV.lead;
    const g = ctx.createGain();
    g.gain.setValueAtTime(0.0001, when);
    g.gain.linearRampToValueAtTime(gain, when + a);
    g.gain.linearRampToValueAtTime(Math.max(0.0001, gain * s), when + a + d);
    const endT = when + Math.max(dur, a + d) ;
    g.gain.setValueAtTime(Math.max(0.0001, gain * (s || 0.0001)), endT);
    g.gain.linearRampToValueAtTime(0.0001, endT + r);
    g.connect(out);
    const freq = 440 * Math.pow(2, (midi - 69) / 12);
    if (wave === 'noise' || wave === 'snare') {
      const src = ctx.createBufferSource(); src.buffer = this.noise;
      const f = ctx.createBiquadFilter(); f.type = wave === 'noise' ? 'highpass' : 'bandpass'; f.frequency.value = wave === 'noise' ? 7000 : 1800;
      src.connect(f); f.connect(g); src.start(when, Math.random() * 0.5); src.stop(endT + r + 0.05);
      return;
    }
    if (wave === 'kick') {
      const o = ctx.createOscillator(); o.type = 'sine';
      o.frequency.setValueAtTime(150, when); o.frequency.exponentialRampToValueAtTime(40, when + 0.12);
      o.connect(g); o.start(when); o.stop(when + 0.25); return;
    }
    const o = ctx.createOscillator();
    if (this.waves[wave]) o.setPeriodicWave(this.waves[wave]); else o.type = (wave === 'saw' ? 'sawtooth' : wave) as OscillatorType;
    o.frequency.setValueAtTime(freq, when);
    if (env === 'lead' || env === 'brass') { const lfo = ctx.createOscillator(); const lg = ctx.createGain(); lfo.frequency.value = 5.5; lg.gain.value = freq * 0.006; lfo.connect(lg); lg.connect(o.frequency); lfo.start(when + 0.15); lfo.stop(endT + r + 0.05); }
    o.connect(g); o.start(when); o.stop(endT + r + 0.05);
  }

  // ---------------- effetti ----------------
  sfx(name: string) {
    if (!this.ctx) return;
    const t = this.ctx.currentTime;
    const tone = (f: number, dt: number, d: number, type: OscillatorType | string = 'square', g = 0.15, f2?: number) => {
      const o = this.ctx!.createOscillator(); const gn = this.ctx!.createGain();
      if (this.waves[type]) o.setPeriodicWave(this.waves[type]); else o.type = type as OscillatorType;
      o.frequency.setValueAtTime(f, t + dt); if (f2) o.frequency.exponentialRampToValueAtTime(f2, t + dt + d);
      gn.gain.setValueAtTime(g, t + dt); gn.gain.exponentialRampToValueAtTime(0.0001, t + dt + d);
      o.connect(gn); gn.connect(this.sfxBus); o.start(t + dt); o.stop(t + dt + d + 0.02);
    };
    const noise = (dt: number, d: number, freq: number, g = 0.2, type: BiquadFilterType = 'bandpass') => {
      const s = this.ctx!.createBufferSource(); s.buffer = this.noise; const f = this.ctx!.createBiquadFilter(); f.type = type; f.frequency.value = freq;
      const gn = this.ctx!.createGain(); gn.gain.setValueAtTime(g, t + dt); gn.gain.exponentialRampToValueAtTime(0.0001, t + dt + d);
      s.connect(f); f.connect(gn); gn.connect(this.sfxBus); s.start(t + dt); s.stop(t + dt + d + 0.02);
    };
    switch (name) {
      case 'select': tone(880, 0, 0.05, 'pulse25', 0.08); break;
      case 'confirm': tone(660, 0, 0.06, 'pulse25', 0.1); tone(990, 0.06, 0.08, 'pulse25', 0.1); break;
      case 'cancel': tone(440, 0, 0.06, 'pulse25', 0.1); tone(330, 0.06, 0.08, 'pulse25', 0.1); break;
      case 'pickup': [523, 659, 784, 1046].forEach((f, i) => tone(f, i * 0.05, 0.1, 'pulse25', 0.12)); break;
      case 'quest': [784, 988, 1175, 1568].forEach((f, i) => tone(f, i * 0.07, 0.18, 'triangle', 0.18)); break;
      case 'error': tone(180, 0, 0.18, 'square', 0.1); break;
      case 'hit': noise(0, 0.15, 1200, 0.3); tone(220, 0, 0.15, 'square', 0.15, 80); break;
      case 'hurt': tone(300, 0, 0.25, 'saw', 0.12, 90); break;
      case 'door': noise(0, 0.25, 400, 0.25, 'lowpass'); tone(90, 0, 0.2, 'triangle', 0.2); break;
      case 'step': noise(0, 0.03, 900, 0.04); break;
      case 'splash': noise(0, 0.35, 2500, 0.18); noise(0.08, 0.3, 1500, 0.12); break;
      case 'bell': [523.25, 1046.5, 1568, 2093].forEach((f, i) => tone(f * 0.5, 0, 2.2 - i * 0.4, 'sine', 0.14 / (i + 1))); break;
      case 'alarm': for (let i = 0; i < 6; i++) tone(1400, i * 0.16, 0.08, 'square', 0.08); break;
      case 'whoosh': noise(0, 0.5, 600, 0.18, 'bandpass'); break;
      case 'drum': tone(120, 0, 0.5, 'sine', 0.4, 40); noise(0, 0.3, 300, 0.25, 'lowpass'); break;
      case 'sbrocco': for (let i = 0; i < 8; i++) tone(600 - i * 55, i * 0.07, 0.1, 'saw', 0.12); break;
      case 'save': [659, 784, 1046].forEach((f, i) => tone(f, i * 0.09, 0.2, 'triangle', 0.15)); break;
      case 'coin': tone(988, 0, 0.06, 'square', 0.1); tone(1319, 0.06, 0.25, 'square', 0.1); break;
      case 'cat': tone(700, 0, 0.3, 'triangle', 0.1, 1100); tone(1100, 0.3, 0.2, 'triangle', 0.08, 600); break;
      case 'pigeons': for (let i = 0; i < 10; i++) noise(i * 0.04, 0.05, 1800 + (i % 3) * 400, 0.1); break;
      case 'radio': for (let i = 0; i < 12; i++) tone(300 + Math.random() * 500, i * 0.06, 0.05, 'square', 0.03); noise(0, 0.8, 3000, 0.04); break;
      case 'scribble': for (let i = 0; i < 5; i++) noise(i * 0.06, 0.05, 4000, 0.06); break;
    }
  }
  /** voce "bla-bla" di un personaggio */
  blip(base = 300, wave = 'square') {
    if (!this.ctx) return;
    const t = this.ctx.currentTime;
    const o = this.ctx.createOscillator(); const g = this.ctx.createGain();
    if (this.waves[wave]) o.setPeriodicWave(this.waves[wave]); else o.type = (wave === 'saw' ? 'sawtooth' : wave) as OscillatorType;
    o.frequency.value = base * (0.85 + Math.random() * 0.35);
    g.gain.setValueAtTime(0.06, t); g.gain.exponentialRampToValueAtTime(0.0001, t + 0.06);
    o.connect(g); g.connect(this.sfxBus); o.start(t); o.stop(t + 0.07);
  }

  // ---------------- ambiente (giornata vera) ----------------
  ambient(on: boolean) { this.ambientOn = on; if (on) this.startAmbient(); else this.stopAmbient(); }
  private startAmbient() {
    if (!this.ctx || this.ambNodes.length) return;
    const s = this.ctx.createBufferSource(); s.buffer = this.noise; s.loop = true;
    const f = this.ctx.createBiquadFilter(); f.type = 'lowpass'; f.frequency.value = 280;
    const g = this.ctx.createGain(); g.gain.value = 0.25;
    s.connect(f); f.connect(g); g.connect(this.ambBus); s.start();
    this.ambNodes = [s, f, g];
    this.ambTimer = window.setInterval(() => {
      const r = Math.random();
      if (r < 0.25) { for (let i = 0; i < 3; i++) setTimeout(() => this.chirp(), i * 120); }
      else if (r < 0.3) this.sfx('bell');
    }, 1800);
  }
  private chirp() {
    if (!this.ctx) return; const t = this.ctx.currentTime;
    const o = this.ctx.createOscillator(); const g = this.ctx.createGain(); o.type = 'sine';
    o.frequency.setValueAtTime(3800, t); o.frequency.exponentialRampToValueAtTime(5200, t + 0.06);
    g.gain.setValueAtTime(0.03, t); g.gain.exponentialRampToValueAtTime(0.0001, t + 0.08);
    o.connect(g); g.connect(this.ambBus); o.start(t); o.stop(t + 0.1);
  }
  private stopAmbient() {
    if (this.ambTimer) clearInterval(this.ambTimer);
    this.ambTimer = null;
    for (const n of this.ambNodes) { try { (n as any).stop?.(); n.disconnect(); } catch { /* */ } }
    this.ambNodes = [];
  }
}
export const AudioManager = new AudioManagerImpl();
