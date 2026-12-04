// Scarica da OpenStreetMap (Overpass API) strade, edifici, piazze e punti notevoli di ogni area di mappa
// e li salva in reference/osm/<mappa>.json come riferimento per le piante in tools/map-specs.
// I dati OSM sono © contributori di OpenStreetMap, licenza ODbL: va citata la fonte nei crediti.
// Uso: npm run osm [id-mappa]
import fs from 'fs';

const AREAS = {
  // sud, ovest, nord, est
  map01_garbatella_alba: { bbox: [41.8565, 12.4830, 41.8640, 12.4930], note: 'Garbatella Vecchia: Lotto 24, Piazza Brin, Scala degli Innamorati, Carlotta, Piazza Sauli, Via delle Sette Chiese' },
  map02_circonvallazione: { bbox: [41.8560, 12.4790, 41.8660, 12.4880], note: 'Circonvallazione Ostiense' },
  map03_piramide: { bbox: [41.8700, 12.4770, 41.8780, 12.4860], note: 'Piramide Cestia e Stazione Ostiense' },
  map04_testaccio: { bbox: [41.8740, 12.4690, 41.8820, 12.4800], note: 'Testaccio' },
  map05_ostiense: { bbox: [41.8580, 12.4700, 41.8700, 12.4820], note: 'Via Ostiense industriale, Gazometro' },
  map06_san_paolo: { bbox: [41.8540, 12.4710, 41.8610, 12.4810], note: 'San Paolo fuori le Mura' },
  map07_lungotevere: { bbox: [41.8530, 12.4620, 41.8620, 12.4720], note: 'Lungotevere e Ponte Marconi' },
  map08_marconi: { bbox: [41.8480, 12.4560, 41.8580, 12.4680], note: 'Viale Marconi' },
  map09_eur: { bbox: [41.8300, 12.4600, 41.8420, 12.4760], note: 'EUR, Palazzo della Civiltà Italiana' },
  map10_garbatella_notte: { bbox: [41.8565, 12.4830, 41.8640, 12.4930], note: 'Garbatella di notte (stessa area della mappa 1)' },
};
const ENDPOINT = process.env.OVERPASS_URL ?? 'https://overpass-api.de/api/interpreter';

function query([s, w, n, e]) {
  const bb = `${s},${w},${n},${e}`;
  return `[out:json][timeout:60];
(
  way["highway"](${bb});
  way["building"](${bb});
  way["leisure"](${bb});
  way["landuse"](${bb});
  way["place"="square"](${bb});
  way["area:highway"](${bb});
  node["amenity"](${bb});
  node["historic"](${bb});
  node["tourism"](${bb});
  node["shop"](${bb});
  node["railway"="subway_entrance"](${bb});
  relation["building"](${bb});
);
out body geom;`;
}

const only = process.argv[2];
fs.mkdirSync('reference/osm', { recursive: true });
for (const [id, a] of Object.entries(AREAS)) {
  if (only && id !== only) continue;
  process.stdout.write(`[osm] ${id} (${a.note})... `);
  try {
    const res = await fetch(ENDPOINT, { method: 'POST', body: 'data=' + encodeURIComponent(query(a.bbox)), headers: { 'Content-Type': 'application/x-www-form-urlencoded', 'User-Agent': 'leggenda-di-ostiense-mapgen/0.1' } });
    if (!res.ok) throw new Error(`HTTP ${res.status}`);
    const data = await res.json();
    data.attribution = '© contributori di OpenStreetMap, ODbL — https://www.openstreetmap.org/copyright';
    data.bbox = a.bbox; data.note = a.note;
    fs.writeFileSync(`reference/osm/${id}.json`, JSON.stringify(data));
    console.log(`${data.elements.length} elementi`);
  } catch (e) {
    console.log(`non disponibile (${e.message}). Le piante restano quelle disegnate a mano in tools/map-specs.`);
  }
}
