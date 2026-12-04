// Quest e lista delle cose da fare: stato dei passi, sottoquest attivate dalla situazione familiare.
import { bus } from './Events';
import { GameState } from './GameState';
import { DATA } from './Data';

export const QuestManager = {
  def(id: string) { for (const ch of Object.values(DATA.quests)) { const q = (ch as any).quests.find((q: any) => q.id === id); if (q) return q; } return null; },
  chapter(n = GameState.d.chapter) { return DATA.quests[`cap${String(n).padStart(2, '0')}`]; },
  isActiveIf(q: any) {
    if (!q.activeIf) return true;
    if (q.activeIf.household) return GameState.has(q.activeIf.household);
    return true;
  },
  start(id: string, silent = false) {
    const q = this.def(id);
    if (!q || GameState.d.quests[id] || !this.isActiveIf(q)) return;
    GameState.d.quests[id] = { status: 'active', steps: [] };
    bus.emit('quest:start', id, silent);
  },
  /** completa un passo: "quest/passo" */
  step(path: string) {
    const [id, step] = path.split('/');
    if (!GameState.d.quests[id]) this.start(id, true);
    const st = GameState.d.quests[id];
    if (!st || st.steps.includes(step)) return;
    st.steps.push(step);
    bus.emit('quest:step', id, step);
    const q = this.def(id);
    const required = (q?.steps ?? []).filter((s: any) => !s.optional).map((s: any) => s.id);
    if (q && required.every((s: string) => st.steps.includes(s)) && st.status !== 'done') {
      st.status = 'done';
      if (q.reward?.rep) GameState.addRep(q.reward.rep);
      if (q.reward?.pazienza) GameState.addPazienza(q.reward.pazienza);
      bus.emit('quest:done', id);
    }
  },
  done(id: string) { return GameState.d.quests[id]?.status === 'done'; },
  active(id: string) { return GameState.d.quests[id]?.status === 'active'; },
  stepDone(path: string) { const [id, s] = path.split('/'); return !!GameState.d.quests[id]?.steps.includes(s); },
  /** voci della lista delle cose da fare */
  todo() {
    const ch = this.chapter();
    const out: { title: string; side: boolean; done: boolean; steps: { text: string; done: boolean }[]; id: string }[] = [];
    for (const q of ch?.quests ?? []) {
      const st = GameState.d.quests[q.id];
      if (!st) continue;
      out.push({
        id: q.id, title: q.title, side: !!q.side, done: st.status === 'done',
        steps: (q.steps ?? []).filter((s: any) => !s.hidden || st.steps.includes(s.id)).map((s: any) => ({ text: s.text, done: st.steps.includes(s.id) })),
      });
    }
    return out;
  },
};
