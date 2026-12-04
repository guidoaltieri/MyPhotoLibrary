// Mappa 1 — Garbatella Vecchia all'alba ("Il Villaggio delle Origini").
// Griglia 72x72 tile isometrici. Il vertice superiore della griglia è il Nord.
// La pianta segue l'ordine reale dei luoghi (Piazza Brin a nord-ovest, i lotti in
// collina, la Scala degli Innamorati che scende alla Carlotta, Piazza Sauli a sud-est,
// gli Alberghi Suburbani a est, Via delle Sette Chiese verso la Circonvallazione),
// semplificata per il gameplay. Quando la rete lo consente, `npm run osm` scarica i dati
// OpenStreetMap dell'area in reference/osm/ per raffinare la pianta.

const R = (x, y, w, h) => [x, y, w, h];
let n = 0;
const P = (id, x, y, w, d, o = {}) => ({ id, x, y, w, d, floors: 3, roof: 'tegole', seed: id, ...o });
const pal = ['ocra', 'rosa', 'rosso_pompeiano', 'giallo', 'ocra_chiaro', 'rosa_antico', 'arancio', 'crema'];
const auto = (o = {}) => ({ wall: pal[n++ % pal.length], ...o });

export default {
  id: 'map01_garbatella_alba',
  realm: 1,
  width: 72,
  height: 72,
  mode: 'sogno',
  music: 'realm01',
  ground: [
    { rect: R(0, 0, 72, 72), tile: 'erba' },
    { rect: R(7, 0, 7, 10), tile: 'erba_fiori' },                // Pincetto
    { rect: R(14, 3, 21, 7), tile: 'travertino' },              // Piazza Benedetto Brin
    { rect: R(8, 13, 6, 12), tile: 'orto' },                    // Orti urbani
    { rect: R(8, 13, 1, 12), tile: 'terra' }, { rect: R(11, 13, 1, 12), tile: 'terra' },
    { rect: R(18, 15, 13, 7), tile: 'cortile' },                // cortile del Lotto 24
    { rect: R(14, 20, 4, 1), tile: 'cortile' },
    { rect: R(22, 16, 3, 1), tile: 'ghiaia' },
    { rect: R(14, 36, 17, 7), tile: 'travertino' },             // Piazza Ricoldo da Montecroce
    { rect: R(20, 48, 15, 11), tile: 'sampietrini' },           // Piazza Giovanni da Triora
    { rect: R(39, 7, 16, 4), tile: 'ghiaia' },                  // Piazza Nicola Lombardi
    { rect: R(39, 20, 16, 12), tile: 'sampietrini' },           // Piazza Bartolomeo Romano
    { rect: R(59, 11, 13, 6), tile: 'travertino' },             // Piazza Eugenio Biffi
    { rect: R(48, 37, 7, 7), tile: 'terra' },                   // campetto dell'oratorio
    { rect: R(40, 44, 15, 9), tile: 'sampietrini' },            // Piazza Sant'Eurosia
    { rect: R(59, 45, 13, 8), tile: 'travertino' },             // Piazza Damiano Sauli
    { rect: R(34, 49, 6, 2), tile: 'sampietrini' },             // passaggio dell'arco
    { rect: R(20, 47, 3, 1), tile: 'aiuola' },
    { rect: R(43, 27, 2, 2), tile: 'aiuola' }, { rect: R(50, 27, 2, 2), tile: 'aiuola' },
    { rect: R(63, 47, 2, 2), tile: 'aiuola' }, { rect: R(67, 47, 2, 2), tile: 'aiuola' },
  ],
  roads: [
    { rect: R(0, 62, 72, 3), tile: 'asfalto' }, { rect: R(0, 61, 72, 1), tile: 'marciapiede' }, { rect: R(0, 65, 72, 1), tile: 'marciapiede' },
    { rect: R(4, 0, 2, 61), tile: 'asfalto' }, { rect: R(3, 0, 1, 61), tile: 'marciapiede' }, { rect: R(6, 0, 1, 61), tile: 'marciapiede' },
    { rect: R(7, 33, 65, 2), tile: 'sampietrini' }, { rect: R(7, 32, 65, 1), tile: 'marciapiede' }, { rect: R(7, 35, 65, 1), tile: 'marciapiede' },
    { rect: R(36, 0, 2, 61), tile: 'sampietrini' }, { rect: R(35, 0, 1, 61), tile: 'marciapiede' }, { rect: R(38, 0, 1, 61), tile: 'marciapiede' },
    { rect: R(56, 0, 2, 61), tile: 'sampietrini' }, { rect: R(55, 0, 1, 61), tile: 'marciapiede' }, { rect: R(58, 0, 1, 61), tile: 'marciapiede' },
    { rect: R(7, 10, 28, 2), tile: 'sampietrini' },
    { rect: R(23, 25, 3, 7), tile: 'scala_y' },                 // Scala degli Innamorati
    { rect: R(24, 22, 1, 3), tile: 'sampietrini' },             // androne del portone
    { rect: R(12, 62, 1, 3), tile: 'strisce' }, { rect: R(36, 62, 2, 3), tile: 'strisce' }, { rect: R(64, 62, 1, 3), tile: 'strisce' },
    { rect: R(4, 33, 2, 2), tile: 'sampietrini' },
  ],
  buildings: [
    // --- Piazza Benedetto Brin (nord-ovest) ---
    P('dar_moschino', 14, 0, 7, 3, auto({ openings: [{ face: 'left', seg: 2, ground: 'bar', insegna: 'DAR MOSCHINO', span: 3, insegnaColor: '#7a2a2a' }] })),
    P('brin_2', 21, 0, 7, 3, auto({ roof: 'terrazzo' })),
    P('brin_3', 28, 0, 7, 3, auto({ openings: [{ face: 'left', seg: 3, ground: 'portone' }] })),
    // --- Lotto 24 ---
    P('lotto_n1', 14, 12, 8, 3, { wall: 'ocra', ivy: { face: 'left', at: 40 }, openings: [{ face: 'left', seg: 3, ground: 'portone' }] }),
    P('casa_eroe', 22, 12, 8, 3, { wall: 'rosa', openings: [{ face: 'left', seg: 4, ground: 'portone' }, { face: 'left', seg: 1, ground: 'loggia' }], litChance: 0.6 }),
    P('lotto_n3', 30, 12, 5, 3, { wall: 'rosso_pompeiano', roof: 'terrazzo' }),
    P('lotto_w1', 14, 15, 4, 5, { wall: 'giallo', floors: 2 }),
    P('lotto_w2', 14, 21, 4, 4, { wall: 'giallo', floors: 2, roof: 'terrazzo' }),
    P('lotto_e1', 31, 15, 4, 10, { wall: 'ocra_chiaro', openings: [{ face: 'right', seg: 2, ground: 'portone' }] }),
    P('lotto_s1', 18, 22, 6, 3, { wall: 'rosa_antico', groundDefault: 'arco' }),
    P('lotto_s2', 25, 22, 6, 3, { wall: 'rosa_antico', groundDefault: 'arco' }),
    P('guardiola', 27, 19, 2, 2, { wall: 'crema', floors: 1, roof: 'piano', openings: [{ face: 'left', seg: 0, ground: 'portone' }] }),
    // --- Piazza Ricoldo e Piazza Giovanni da Triora ---
    P('forno', 8, 36, 6, 7, auto({ openings: [{ face: 'right', seg: 1, ground: 'vetrina', insegna: 'FORNO', span: 2, insegnaColor: '#8a5a2a' }, { face: 'right', seg: 4, ground: 'serranda', insegna: 'VINI', insegnaColor: '#5a1a3a' }] })),
    P('ricoldo_s1', 14, 43, 8, 4, auto({ openings: [{ face: 'left', seg: 2, ground: 'vetrina', insegna: 'DOLCI', span: 2, insegnaColor: '#c85a7a' }] })),
    P('ricoldo_s2', 22, 43, 8, 4, auto({ roof: 'terrazzo', openings: [{ face: 'left', seg: 4, ground: 'serranda', insegna: 'BARBIERE', span: 2, insegnaColor: '#2a4a8a' }] })),
    P('ricoldo_s3', 30, 43, 5, 4, auto()),
    P('bar_triora', 14, 48, 6, 8, { wall: 'ocra', openings: [{ face: 'right', seg: 3, ground: 'bar', insegna: 'BAR ROMA CLUB', span: 3, insegnaColor: '#8a1a1a' }], litChance: 0.7 }),
    P('ricoldo_w2', 8, 44, 6, 7, auto({ roof: 'terrazzo' })),
    P('triora_e', 30, 52, 5, 6, auto({ floors: 2 })),
    // --- Piazza Nicola Lombardi e Piazza Bartolomeo Romano ---
    P('scoletta', 40, 1, 7, 6, { wall: 'crema', floors: 2, tower: { floors: 1, w: 1.5, d: 1.5 }, arched: true, roofColor: '#a85a3a', openings: [{ face: 'left', seg: 3, ground: 'portone' }] }),
    P('lombardi_2', 48, 0, 7, 6, auto({ roof: 'terrazzo' })),
    P('palladium', 41, 13, 11, 6, { wall: '#e4c8a0', floors: 2, height: 80, style: 'classico', arched: true, roof: 'piano', pediment: false, balconyChance: 0, laundry: false, closedChance: 0, openings: [{ face: 'left', seg: 4, ground: 'vetrina', insegna: 'PALLADIUM', span: 3, insegnaColor: '#6a2a1a' }] }),
    P('romano_w', 39, 13, 2, 6, auto({ floors: 2 })),
    P('romano_e', 52, 13, 3, 6, auto({ floors: 2 })),
    // --- Alberghi Suburbani ---
    P('albergo_rosso', 59, 2, 11, 9, { wall: 'mattone', brick: true, floors: 5, roofColor: '#9a4a32', tower: { floors: 2, clock: '11:25', w: 2, d: 2, x: 4.5, y: 7 }, groundDefault: 'arco', closedChance: 0.15 }),
    P('albergo_giallo', 59, 17, 7, 8, { wall: 'giallo', floors: 4, groundDefault: 'arco', roof: 'tegole' }),
    P('moby_dick', 66, 18, 6, 6, { wall: '#d8b890', floors: 2, arched: true, openings: [{ face: 'left', seg: 1, ground: 'vetrina', insegna: 'BIBLIOTECA', span: 4, insegnaColor: '#2a5a6a' }] }),
    // --- Sant'Eurosia ---
    P('chiesoletta', 41, 37, 6, 5, { wall: '#ead8b8', floors: 2, height: 52, roof: 'tegole', gable: 'left', windows: 'chiesa', rose: true, balconyChance: 0, laundry: false, groundDefault: 'muro', openings: [{ face: 'left', seg: 2, ground: 'portone', span: 2 }] }),
    P('eurosia_w', 39, 44, 1, 3, auto({ floors: 2 })),
    P('eurosia_s1', 40, 54, 7, 6, auto({ openings: [{ face: 'left', seg: 2, ground: 'serranda', insegna: 'PANE', insegnaColor: '#8a5a2a' }] })),
    P('eurosia_s2', 47, 54, 8, 6, auto({ roof: 'terrazzo' })),
    // --- Piazza Damiano Sauli ---
    P('san_francesco', 59, 36, 6, 9, { wall: '#e8dcc0', floors: 2, height: 72, roof: 'tegole', gable: 'left', windows: 'chiesa', rose: true, balconyChance: 0, laundry: false, groundDefault: 'muro', openings: [{ face: 'left', seg: 2, ground: 'portone', span: 2 }], roofColor: '#a8603a' }),
    P('campanile', 66, 40, 2, 2, { wall: '#e8dcc0', floors: 6, roof: 'nessuno', campanile: true, cross: true, windows: 'slit', groundDefault: 'muro', balconyChance: 0, laundry: false, closedChance: 0 }),
    P('sauli_ne', 68, 36, 4, 6, auto({ floors: 3 })),
    P('scuola_battisti', 59, 53, 13, 8, { wall: 'ocra_chiaro', floors: 3, balconyChance: 0, laundry: false, closedChance: 0.05, openings: [{ face: 'left', seg: 5, ground: 'portone', span: 1 }, { face: 'left', seg: 6, ground: 'vetrina', insegna: 'SCUOLA C. BATTISTI', span: 5, insegnaColor: '#3a4a7a' }] }),
    // --- fronte sud di Via delle Sette Chiese ---
    P('sette_1', 0, 66, 10, 6, auto({ floors: 4 })),
    P('sette_2', 10, 66, 9, 6, auto({ floors: 4, roof: 'terrazzo', openings: [{ face: 'left', seg: 3, ground: 'serranda', insegna: 'EDICOLA', span: 2 }] })),
    P('sette_3', 19, 66, 10, 6, auto({ floors: 5 })),
    P('sette_4', 29, 66, 9, 6, auto({ floors: 4, roof: 'terrazzo' })),
    P('sette_5', 38, 66, 10, 6, auto({ floors: 5 })),
    P('sette_6', 48, 66, 11, 6, auto({ floors: 4 })),
    P('albergo_bianco', 59, 66, 13, 6, { wall: 'bianco', floors: 5, groundDefault: 'arco' }),
    // --- bordo ovest (verso la ferrovia e Ostiense) ---
    P('ovest_1', 0, 8, 3, 9, auto({ floors: 4 })),
    P('ovest_2', 0, 24, 3, 10, auto({ floors: 4, roof: 'terrazzo' })),
    P('ovest_3', 0, 40, 3, 12, auto({ floors: 4 })),
  ],
  walls: [
    // muraglione della collina: il lotto sta in alto, la piazza in basso
    { id: 'muraglione_o', x: 7, y: 25, w: 16, d: 0.6, h: 26, wall: '#c8b08a', cap: true },
    { id: 'muraglione_e', x: 26, y: 25, w: 9, d: 0.6, h: 26, wall: '#c8b08a', cap: true },
    { id: 'parapetto_o', x: 22.4, y: 25.6, w: 0.6, d: 6.4, h: 12, wall: '#d8c8a8', cap: true },
    { id: 'parapetto_e', x: 26, y: 25.6, w: 0.6, d: 6.4, h: 12, wall: '#d8c8a8', cap: true },
    // recinto degli orti
    { id: 'recinto_o', x: 7, y: 12, w: 0.4, d: 13, h: 14, wall: '#8a6a44', fence: true },
    { id: 'recinto_n', x: 7, y: 12, w: 7, d: 0.4, h: 14, wall: '#8a6a44', fence: true },
    // muretti
    { id: 'muretto_pincetto', x: 7, y: 9.6, w: 7, d: 0.4, h: 8, wall: '#d0c4a8', cap: true },
    { id: 'muretto_campetto', x: 47.6, y: 37, w: 0.4, d: 7, h: 8, wall: '#d0c4a8', cap: true },
  ],
  props: [
    // Pincetto
    ['pino', 8, 1, 'a'], ['pino', 12, 2, 'b'], ['pino', 8, 7, 'c'], ['cespuglio', 10, 8, 'a'], ['nasone', 11, 5], ['panchina', 12, 6],
    // Piazza Brin
    ['albero', 15, 4, 'a'], ['albero', 33, 4, 'b'], ['albero', 15, 8, 'c'], ['albero', 33, 8, 'd'], ['lapide', 22, 6], ['panchina', 18, 7], ['panchina', 28, 7], ['vaso', 20, 3], ['vaso', 24, 3], ['lampione', 25, 9], ['vespa', 30, 3, 'a'],
    // cortile del lotto
    ['lavatoio', 19, 16], ['stenditoio', 22, 18], ['panchina', 29, 16], ['fico', 18, 21, 'a'], ['limone', 30, 21], ['vaso', 18, 15], ['vaso', 30, 15], ['cespuglio', 26, 15, 'b'], ['cancello_chiuso', 24, 23],
    // orti
    ['fico', 9, 15, 'orto'], ['spaventapasseri', 12, 19], ['canne', 9, 22], ['canne', 12, 23], ['cespuglio', 13, 14, 'c'],
    // giardino sotto il muraglione
    ['pino', 10, 28, 'd'], ['pino', 16, 27, 'e'], ['pino', 31, 28, 'f'], ['cespuglio', 20, 29, 'd'], ['cespuglio', 28, 30, 'e'], ['albero', 13, 30, 'e'],
    // Piazza Ricoldo
    ['carlotta', 23, 36], ['albero', 15, 37, 'f'], ['albero', 30, 37, 'g'], ['panchina', 17, 40], ['panchina', 28, 40], ['nasone', 29, 38], ['lampione', 20, 41], ['lampione', 27, 41], ['vespa', 14, 39, 'b'], ['cassonetti', 31, 36],
    // Piazza Triora
    ['tavolino', 21, 50], ['tavolino', 21, 53], ['tavolino', 23, 51], ['albero', 27, 49, 'h'], ['albero', 33, 49, 'i'], ['albero', 27, 57, 'j'], ['panchina', 25, 55], ['murale', 31, 58, '2'], ['lampione', 24, 58], ['vespa', 20, 56, 'c'],
    // metro e ponte
    ['metro', 8, 57], ['transenna', 1, 62], ['transenna', 1, 63], ['transenna', 1, 64],
    // Lombardi e Bartolomeo Romano
    ['albero', 40, 8, 'k'], ['albero', 53, 8, 'l'], ['panchina', 46, 9], ['albero', 40, 22, 'm'], ['albero', 53, 22, 'n'], ['albero', 40, 30, 'o'], ['albero', 53, 30, 'p'], ['panchina', 44, 25], ['panchina', 49, 25], ['murale', 51, 30, '1'], ['lampione', 46, 21], ['nasone', 47, 29],
    // Biffi e alberghi
    ['albero', 60, 13, 'q'], ['albero', 70, 13, 'r'], ['panchina', 63, 14], ['pino', 60, 27, 'g'], ['pino', 66, 28, 'h'], ['murale', 69, 26, '3'], ['cespuglio', 63, 29, 'f'], ['lampione', 66, 15],
    // Sant'Eurosia
    ['cancello_aperto', 38, 49], ['vespa', 46, 48, 'eurosia'], ['albero', 41, 46, 'r'], ['albero', 53, 46, 's'], ['panchina', 50, 50], ['nasone', 52, 45], ['lampione', 44, 51],
    // Sauli
    ['albero', 60, 46, 't'], ['albero', 71, 46, 'u'], ['albero', 60, 51, 'v'], ['albero', 71, 51, 'w'], ['panchina', 66, 48], ['lampione', 62, 49], ['lampione', 69, 49],
    // lungo le strade
    ['lampione', 6, 15], ['lampione', 6, 30], ['lampione', 6, 45], ['lampione', 6, 58], ['lampione', 35, 5], ['lampione', 35, 20], ['lampione', 35, 45], ['lampione', 55, 10], ['lampione', 55, 25], ['lampione', 55, 45],
    ['lampione', 15, 61], ['lampione', 30, 61], ['lampione', 45, 61], ['lampione', 58, 61], ['lampione', 70, 61],
    ['auto', 18, 62, 'a'], ['auto', 41, 62, 'b'], ['auto', 51, 64, 'c'], ['auto', 26, 64, 'd'], ['auto', 4, 20, 'e', 'y'], ['vespa', 7, 33, 'd'], ['cassonetti', 39, 61], ['cassonetti', 8, 61],
    ['pino', 1, 2, 'i'], ['pino', 1, 20, 'j'], ['pino', 1, 36, 'k'], ['pino', 1, 55, 'l'], ['albero', 10, 59, 'x'],
  ],
  npcs: [
    { id: 'sora_lella', x: 21, y: 18, dir: 'SE' },
    { id: 'er_dottore', x: 28, y: 16, dir: 'SW' },
    { id: 'ragazzino', x: 16, y: 20, dir: 'E', wander: 1 },
    { id: 'studentessa', x: 25, y: 18, dir: 'S' },
    { id: 'portiera', x: 20, y: 20, dir: 'E' },
    { id: 'guardiano', x: 24, y: 21, dir: 'N' },
    { id: 'ortolano', x: 10, y: 19, dir: 'E', wander: 1 },
    { id: 'barista', x: 20, y: 52, dir: 'E' },
    { id: 'vicino_rivale', x: 22, y: 49, dir: 'W' },
    { id: 'fornaio', x: 14, y: 39, dir: 'E' },
    { id: 'vespista', x: 45, y: 47, dir: 'S' },
    { id: 'rappresentante', x: 64, y: 61, dir: 'N', activeIf: { household: 'figli' } },
    { id: 'gatto', x: 9, y: 5, dir: 'E', animal: true },
    // la Scorta Reale: i figli compaiono fuori solo se sono pronti e non sono ancora a scuola
    { id: 'figlio_1', x: 25, y: 16, dir: 'S', activeIf: { all: [{ household: 'figli' }, { flag: 'figli_fuori' }] } },
    { id: 'figlio_2', x: 27, y: 16, dir: 'S', activeIf: { all: [{ household: 'figli' }, { flag: 'figli_fuori' }] } },
    { id: 'bimbo_scoletta', x: 43, y: 8, dir: 'S', wander: 2 },
    { id: 'ragazzo_oratorio', x: 51, y: 40, dir: 'W', wander: 2 },
    { id: 'ragazza_oratorio', x: 52, y: 42, dir: 'N', wander: 2 },
    { id: 'anziana_brin', x: 27, y: 6, dir: 'S', wander: 2 },
    { id: 'passante_1', x: 30, y: 34, dir: 'W', wander: 4 },
    { id: 'passante_2', x: 56, y: 30, dir: 'S', wander: 4 },
    { id: 'passante_3', x: 64, y: 50, dir: 'W', wander: 3 },
  ],
  interactions: [
    { id: 'lapide_brin', x: 22, y: 7, cursor: 'eye' },
    { id: 'pincetto', x: 9, y: 3, cursor: 'eye' },
    { id: 'dar_moschino', x: 17, y: 3, cursor: 'eye' },
    { id: 'lavatoio', x: 19, y: 17, w: 2, cursor: 'hand' },
    { id: 'radiolina', x: 27, y: 21, w: 2, cursor: 'eye' },
    { id: 'stenditoio', x: 22, y: 19, w: 2, cursor: 'hand' },
    { id: 'fico_orto', x: 10, y: 15, cursor: 'hand' },
    { id: 'portone_casa', x: 26, y: 15, cursor: 'hand' },
    { id: 'panchina_cortile', x: 29, y: 17, cursor: 'hand', save: true },
    { id: 'panchina_brin', x: 18, y: 8, cursor: 'hand', save: true },
    { id: 'panchina_romano', x: 44, y: 26, cursor: 'hand', save: true },
    { id: 'panchina_sauli', x: 66, y: 49, cursor: 'hand', save: true },
    { id: 'carlotta', x: 23, y: 38, w: 2, cursor: 'hand' },
    { id: 'orologio_rosso', x: 64, y: 12, w: 3, cursor: 'eye' },
    { id: 'moby_dick', x: 68, y: 24, w: 2, cursor: 'eye' },
    { id: 'palladium', x: 45, y: 19, w: 3, cursor: 'eye' },
    { id: 'murale_1', x: 51, y: 31, w: 2, cursor: 'eye' },
    { id: 'murale_2', x: 31, y: 59, w: 2, cursor: 'eye' },
    { id: 'murale_3', x: 69, y: 27, w: 2, cursor: 'eye' },
    { id: 'chiesoletta', x: 43, y: 42, w: 2, cursor: 'eye' },
    { id: 'san_francesco', x: 61, y: 45, w: 2, cursor: 'eye' },
    { id: 'scuola', x: 64, y: 61, w: 2, cursor: 'eye' },
    { id: 'forno', x: 14, y: 38, cursor: 'hand' },
    { id: 'sacchi_forno', x: 15, y: 42, cursor: 'hand', activeIf: { household: 'solo' } },
    { id: 'cassonetti_ricoldo', x: 31, y: 37, w: 3, cursor: 'hand' },
    { id: 'metro', x: 10, y: 58, cursor: 'eye' },
    { id: 'ponte', x: 2, y: 63, cursor: 'eye' },
    { id: 'scoletta', x: 43, y: 7, cursor: 'eye' },
    { id: 'campetto', x: 49, y: 39, cursor: 'eye' },
  ],
  exits: [
    { id: 'uscita_sette_chiese', rect: R(71, 61, 1, 5), script: 'uscita_villaggio' },
  ],
  triggers: [
    { id: 'scala_innamorati', rect: R(23, 25, 3, 2), script: 'scala_epica', once: true },
    { id: 'piazza_ricoldo', rect: R(14, 36, 17, 2), script: 'arrivo_carlotta', once: true },
    { id: 'orti_ingresso', rect: R(13, 13, 1, 12), script: 'arrivo_orti', once: true },
  ],
  zones: [
    { rect: R(18, 15, 13, 7), name: 'Cortile del Lotto 24' },
    { rect: R(8, 13, 6, 12), name: 'Orti Urbani' },
    { rect: R(14, 3, 21, 7), name: 'Piazza Benedetto Brin' },
    { rect: R(7, 0, 7, 10), name: 'Il Pincetto' },
    { rect: R(23, 25, 3, 7), name: 'Scala degli Innamorati' },
    { rect: R(14, 36, 17, 7), name: 'Piazza Ricoldo da Montecroce' },
    { rect: R(20, 48, 15, 11), name: 'Piazza Giovanni da Triora' },
    { rect: R(39, 7, 16, 4), name: 'Piazza Nicola Lombardi' },
    { rect: R(39, 20, 16, 12), name: 'Piazza Bartolomeo Romano' },
    { rect: R(59, 11, 13, 6), name: 'Piazza Eugenio Biffi' },
    { rect: R(40, 44, 15, 9), name: "Piazza Sant'Eurosia" },
    { rect: R(48, 37, 7, 7), name: "Oratorio dei Santi Teodoro ed Eurosia" },
    { rect: R(59, 45, 13, 8), name: 'Piazza Damiano Sauli' },
    { rect: R(0, 61, 72, 5), name: 'Via delle Sette Chiese' },
    { rect: R(3, 0, 4, 61), name: 'Via Rosa Raimondi Garibaldi' },
    { rect: R(0, 0, 72, 72), name: 'Garbatella' },
  ],
  spawns: {
    finestra: [26, 16, 'S'],
    porta: [26, 16, 'S'],
    inizio: [26, 16, 'S'],
  },
  pigeons: [[22, 6], [24, 39], [27, 52], [46, 26], [65, 49]],
  banners: [[16, 15, 20, 15], [26, 36, 31, 36], [41, 20, 50, 20], [60, 45, 70, 45], [21, 3, 31, 3], [42, 44, 52, 44]],
};
