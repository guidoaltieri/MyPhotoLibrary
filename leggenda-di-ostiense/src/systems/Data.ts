// Dati di gioco esterni al codice (JSON in public/data), caricati dal Preload.
export const DATA: {
  items: Record<string, any>;
  characters: Record<string, any>;
  recipes: any[];
  quests: Record<string, any>;
  dialogues: Record<string, any>;
  realms: Record<string, any>;
  bosses: Record<string, any>;
  duels: Record<string, any>;
  texts: Record<string, string>;
} = { items: {}, characters: {}, recipes: [], quests: {}, dialogues: {}, realms: {}, bosses: {}, duels: {}, texts: {} };

/** testo dell'interfaccia (i18n) con segnaposto {chiave} */
export function T(key: string, vars: Record<string, string | number> = {}): string {
  let s = DATA.texts[key] ?? key;
  for (const [k, v] of Object.entries(vars)) s = s.split(`{${k}}`).join(String(v));
  return s;
}
