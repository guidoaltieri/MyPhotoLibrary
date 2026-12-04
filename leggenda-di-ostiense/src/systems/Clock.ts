// Orologio della giornata: 1 minuto di gioco = N secondi reali (regolabile per capitolo).
import { bus } from './Events';
import { GameState } from './GameState';

export const Clock = {
  secondsPerMinute: 10,
  running: false,
  deadlines: [] as { at: number; id: string; fired?: boolean }[],
  tick(dtMs: number) {
    if (!this.running) return;
    const before = Math.floor(GameState.d.minutes);
    GameState.d.minutes += dtMs / 1000 / this.secondsPerMinute;
    GameState.d.playSeconds += dtMs / 1000;
    const now = Math.floor(GameState.d.minutes);
    if (now !== before) {
      bus.emit('clock:minute', now);
      for (const d of this.deadlines) if (!d.fired && now >= d.at) { d.fired = true; bus.emit('clock:deadline', d.id); }
    }
  },
  addMinutes(m: number) { GameState.d.minutes += m; bus.emit('clock:minute', Math.floor(GameState.d.minutes)); },
  get minutes() { return GameState.d.minutes; },
  fmt(m = GameState.d.minutes) { const h = Math.floor(m / 60) % 24, mm = Math.floor(m % 60); return `${String(h).padStart(2, '0')}:${String(mm).padStart(2, '0')}`; },
  parse(s: string) { const [h, m] = s.split(':').map(Number); return h * 60 + m; },
};
