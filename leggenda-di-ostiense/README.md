# Leggenda di Ostiense — Capitolo 1 (vertical slice)

Action-adventure isometrico in pixel art: una giornata qualunque a Roma vissuta come una leggenda epica.
Questo repository contiene il **capitolo 1, «Il Risveglio dell'Eroe»** (Garbatella all'alba, *Il Villaggio delle Origini*),
giocabile dal risveglio all'uscita da Via delle Sette Chiese.

Stack: **Phaser 4 + TypeScript + Vite**. Tutta la grafica, le mappe e la musica sono generate dal codice:
non ci sono file disegnati a mano né campioni audio.

## Comandi

```bash
npm install
npm run assets   # disegna tileset, edifici, oggetti, personaggi, ritratti, icone, UI, font + compone la musica
npm run maps     # genera le mappe (JSON compatibile con Tiled), le piante in reference/plans e le minimappe
npm run dev      # gioco su http://localhost:5173
npm run build    # controllo dei tipi + build di produzione in dist/
npm run osm      # (facoltativo) scarica i dati OpenStreetMap delle aree in reference/osm
npm run verify   # screenshot automatici con Playwright (con npm run dev attivo)
node tools/verify/playthrough.mjs figli,compagno   # partita automatica del capitolo
```

Parametri di sviluppo nell'URL: `?dev=editor` (apre l'editor), `?dev=map` (salta l'editor),
`?dev=map&map=map01_garbatella_alba&casa=figli,compagno` (mappa e situazione familiare). In gioco, **F9**
alterna l'anteprima Sogno/Realtà.

## Controlli

| Azione | Tastiera e mouse | Controller |
| --- | --- | --- |
| Muoversi | WASD/frecce o clic sul punto di arrivo | stick sinistro / croce |
| Interagire, parlare | E, Spazio o clic | A |
| Correre | Shift | grilletto destro |
| Inventario | I (E usa, C combina, Q esamina) | Y |
| Mappa | M | Select |
| Lista delle cose da fare | Tab | X |
| Pausa (salva, carica, export/import, volume, velocità orologio) | Esc | Start |

## Il capitolo

- **Apertura:** schermo nero, il Narratore, la sveglia che segna le 7:12. Tutorial di movimento in casa.
- **Casa:** moka vuota (Pazienza a 60), porta chiusa senza chiavi, telefono sotto il cuscino, portafoglio nella giacca, uscita dalla finestra sul ballatoio.
- **Cortile del Lotto 24:** i quattro favori (stendere i panni di Sora Lella, minigioco a incastro sui fili; occhiali di Er Dottore nel lavatoio → Pacco; pallone del ragazzino contrattando con l'Ortolano negli Orti; abbonamento Atac della studentessa → Bolletta), la radiolina della guardiola, la Portiera Oracolo.
- **Boss — Il Guardiano del Lotto:** presentazione con bordi scuri, zoom, colpo di musica e cartiglio; duello a parole in 3 turni con Ostinazione e attacchi; risposta speciale «Le ho portato un caffè» se si sono fatti tutti e quattro i favori.
- **Scala degli Innamorati** con sequenza epica, **Fontana della Carlotta**: le chiavi sul bordo dell'orcio, fanfara dell'oggetto leggendario, tre sorsi e un desiderio (Pazienza piena).
- **La Locanda:** il Barista Saggio, il Vicino Rivale che passa avanti, la profezia della giornata.
- **Missioni secondarie:** il gatto della Chiesoletta, i tre murales, l'alba dal Pincetto, la lapide di Piazza Brin, la Torre del Tempo Fermo, il Narratore al Palladium.
- **Sottoquest «con chi vivi»:** La Scorta Reale (figli: sveglia, vestiti, zaino, permesso da firmare, merenda dal fornaio, la Rappresentante di Classe come boss davanti alla Cesare Battisti), Il Patto del Mattino (compagna/o), Il Lupo Solitario (da solo: aiutare il fornaio), Il Turno della Differenziata (coinquilini), L'Elisir del Mattino (genitore anziano). Si combinano.
- **Uscita** da Via delle Sette Chiese, chiusura del Narratore e cartiglio con le statistiche.

Sistemi: Pazienza con «sbrocco» (scena comica e ritorno all'ultimo salvataggio), orologio (1 minuto di gioco = 10 s, regolabile in pausa), salvataggi automatici e manuali sulle panchine e al bar (3 slot, export/import JSON), modalità Sogno/Realtà (palette, cornici dorate o grigie, Narratore muto e solo suoni d'ambiente nella realtà), reputazione di quartiere, scelte registrate, diario.

## Struttura

```
tools/
  generate-assets/   disegno pixel per pixel di tutti gli sprite (PNG + atlas/meta JSON)
  generate-maps/     dalle descrizioni in map-specs alle mappe Tiled JSON, piante e minimappe
  map-specs/         la pianta di ogni mappa: strade, lotti, edifici, oggetti, NPC, interazioni, uscite, trigger
  generate-audio/    composizione dei brani chiptune (JSON per il sequencer Web Audio)
  fetch-osm/         dati OpenStreetMap di riferimento
  verify/            screenshot e partita automatica con Playwright
reference/
  osm/  plans/  photos/
public/
  assets/            (generati) tilesets, buildings, props, characters, portraits, items, ui, maps, audio
  data/              testi e dati esterni al codice: dialoghi, quest, oggetti, personaggi, reami, boss, i18n
src/
  art/               rasterizzatore e pittori condivisi tra Node e browser (il protagonista è "cotto" a runtime)
  scenes/            Boot, Preload, Title, CharacterEditor, Loading, Map, UI, Dialogue, Duel, Stendere, Ending
  systems/           GameState, Clock, Inventory, QuestManager, DialogueManager, SaveManager, AudioManager
  entities/ ui/ utils/
```

## Riferimenti cartografici e crediti

La pianta del capitolo 1 è stata disegnata in `tools/map-specs/map01_garbatella_alba.mjs` seguendo la disposizione
reale dei luoghi della Garbatella (Lotto 24, Piazza Benedetto Brin, Scala degli Innamorati, Piazza Ricoldo da
Montecroce, Piazza Bartolomeo Romano, Piazza Damiano Sauli, Via delle Sette Chiese…), semplificata per il gioco.
`npm run osm` scarica i dati di riferimento da OpenStreetMap: **© contributori di OpenStreetMap**, dati con licenza
ODbL (https://www.openstreetmap.org/copyright). In questo ambiente di sviluppo l'accesso a Overpass e Wikimedia
era bloccato dalla rete, quindi `reference/osm` e `reference/photos` sono vuote: lo script va lanciato in locale.
Le fotografie di riferimento eventualmente aggiunte in `reference/photos` vanno elencate con autore e licenza in
`reference/photos/CREDITS.md`.
