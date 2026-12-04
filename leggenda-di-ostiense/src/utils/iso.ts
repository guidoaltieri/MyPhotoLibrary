// Conversioni isometriche: tile 64x32, il vertice superiore del tile (0,0) è l'origine del mondo.
export const TILE_W = 64;
export const TILE_H = 32;
export const HW = 32;
export const HH = 16;

export function tileToWorld(tx: number, ty: number): { x: number; y: number } {
  return { x: (tx - ty) * HW, y: (tx + ty) * HH };
}
/** centro del tile */
export function tileCenter(tx: number, ty: number) {
  return tileToWorld(tx + 0.5, ty + 0.5);
}
export function worldToTile(x: number, y: number): { tx: number; ty: number } {
  return { tx: (x / HW + y / HH) / 2, ty: (y / HH - x / HW) / 2 };
}
/** vettore schermo (px) -> vettore in coordinate di tile */
export function screenVecToTile(sx: number, sy: number) {
  return { dx: (sx / HW + sy / HH) / 2, dy: (sy / HH - sx / HW) / 2 };
}
export type Dir8 = 'S' | 'SE' | 'E' | 'NE' | 'N' | 'NW' | 'W' | 'SW';
/** direzione a 8 settori da un vettore schermo */
export function dirFromScreen(sx: number, sy: number): Dir8 {
  const a = Math.atan2(sy, sx); // 0 = destra, PI/2 = giù
  const k = Math.round(a / (Math.PI / 4));
  return (['E', 'SE', 'S', 'SW', 'W', 'NW', 'N', 'NE'] as Dir8[])[((k % 8) + 8) % 8];
}
export function dirVector(d: Dir8) {
  const m: Record<Dir8, [number, number]> = { E: [1, 0], SE: [1, 1], S: [0, 1], SW: [-1, 1], W: [-1, 0], NW: [-1, -1], N: [0, -1], NE: [1, -1] };
  return m[d];
}
