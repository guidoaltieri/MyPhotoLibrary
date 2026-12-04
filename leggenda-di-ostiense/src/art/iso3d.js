// Proiezione isometrica 2:1 condivisa: X,Y in tile (64x32), Z in pixel.
export const TW = 64, TH = 32, HALF_W = 32, HALF_H = 16;
export const proj = (X, Y, Z = 0) => [(X - Y) * HALF_W, (X + Y) * HALF_H - Z];
const pv = (V) => [(V[0] - V[1]) * HALF_W, (V[0] + V[1]) * HALF_H - V[2]];

/**
 * Rasterizza un parallelogramma 3D (origine O, lati U e V) sul bitmap.
 * shader(a, b, x, y) riceve le coordinate locali [0,1) e restituisce un colore o null.
 * (ox, oy) è la posizione in pixel del punto 3D (0,0,0).
 */
export function drawPlane(bmp, ox, oy, O, U, V, shader) {
  const o = proj(O[0], O[1], O[2]);
  const u = pv(U), v = pv(V);
  const det = u[0] * v[1] - u[1] * v[0];
  if (Math.abs(det) < 1e-9) return;
  const cs = [[0, 0], u, v, [u[0] + v[0], u[1] + v[1]]].map(([x, y]) => [x + o[0] + ox, y + o[1] + oy]);
  const minX = Math.floor(Math.min(...cs.map((c) => c[0]))), maxX = Math.ceil(Math.max(...cs.map((c) => c[0])));
  const minY = Math.floor(Math.min(...cs.map((c) => c[1]))), maxY = Math.ceil(Math.max(...cs.map((c) => c[1])));
  for (let y = Math.max(0, minY); y <= Math.min(bmp.h - 1, maxY); y++)
    for (let x = Math.max(0, minX); x <= Math.min(bmp.w - 1, maxX); x++) {
      const px = x + 0.5 - ox - o[0], py = y + 0.5 - oy - o[1];
      const a = (px * v[1] - py * v[0]) / det;
      const b = (u[0] * py - u[1] * px) / det;
      if (a >= 0 && a < 1 && b >= 0 && b < 1) {
        const c = shader(a, b, x, y);
        if (c) bmp.set(x, y, c);
      }
    }
}

/** triangolo 3D (per falde dei tetti a padiglione) */
export function drawTri(bmp, ox, oy, A, B, C, color) {
  const pts = [A, B, C].map((p) => { const [x, y] = proj(p[0], p[1], p[2]); return [x + ox, y + oy]; });
  bmp.poly(pts, color);
}
export function drawPoly3(bmp, ox, oy, pts3, color) {
  bmp.poly(pts3.map((p) => { const [x, y] = proj(p[0], p[1], p[2]); return [x + ox, y + oy]; }), color);
}

/** parallelepipedo: disegna tetto, faccia sinistra (+Y, illuminata) e destra (+X, in ombra) */
export function drawBox(bmp, ox, oy, X, Y, Z, w, d, h, { top, left, right }, shaders = {}) {
  drawPlane(bmp, ox, oy, [X, Y + d, Z], [w, 0, 0], [0, 0, h], shaders.left ?? (() => left));
  drawPlane(bmp, ox, oy, [X + w, Y + d, Z], [0, -d, 0], [0, 0, h], shaders.right ?? (() => right));
  if (top) drawPlane(bmp, ox, oy, [X, Y, Z + h], [w, 0, 0], [0, d, 0], shaders.top ?? (() => top));
}
