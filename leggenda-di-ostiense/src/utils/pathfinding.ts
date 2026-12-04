// A* sulla griglia isometrica (8 direzioni, niente tagli d'angolo).
export function findPath(grid: Uint8Array, W: number, H: number, sx: number, sy: number, gx: number, gy: number, maxNodes = 12000): [number, number][] | null {
  if (gx < 0 || gy < 0 || gx >= W || gy >= H) return null;
  if (grid[gy * W + gx]) {
    // destinazione bloccata: cerca il tile libero più vicino
    let best: [number, number] | null = null; let bd = Infinity;
    for (let r = 1; r < 4 && !best; r++) for (let y = gy - r; y <= gy + r; y++) for (let x = gx - r; x <= gx + r; x++) {
      if (x < 0 || y < 0 || x >= W || y >= H || grid[y * W + x]) continue;
      const d = (x - sx) ** 2 + (y - sy) ** 2 + ((x - gx) ** 2 + (y - gy) ** 2) * 4;
      if (d < bd) { bd = d; best = [x, y]; }
    }
    if (!best) return null;
    [gx, gy] = best;
  }
  const N = W * H;
  const g = new Float32Array(N).fill(Infinity);
  const f = new Float32Array(N).fill(Infinity);
  const came = new Int32Array(N).fill(-1);
  const closed = new Uint8Array(N);
  const open: number[] = [];
  const h = (i: number) => { const x = i % W, y = (i / W) | 0; const dx = Math.abs(x - gx), dy = Math.abs(y - gy); return Math.max(dx, dy) + 0.414 * Math.min(dx, dy); };
  const s = sy * W + sx, goal = gy * W + gx;
  g[s] = 0; f[s] = h(s); open.push(s);
  let count = 0;
  while (open.length && count++ < maxNodes) {
    let bi = 0; for (let k = 1; k < open.length; k++) if (f[open[k]] < f[open[bi]]) bi = k;
    const cur = open[bi]; open.splice(bi, 1);
    if (cur === goal) {
      const path: [number, number][] = [];
      for (let c = cur; c !== -1; c = came[c]) path.push([c % W, (c / W) | 0]);
      return path.reverse();
    }
    closed[cur] = 1;
    const cx = cur % W, cy = (cur / W) | 0;
    for (let dy = -1; dy <= 1; dy++) for (let dx = -1; dx <= 1; dx++) {
      if (!dx && !dy) continue;
      const nx = cx + dx, ny = cy + dy;
      if (nx < 0 || ny < 0 || nx >= W || ny >= H) continue;
      const ni = ny * W + nx;
      if (grid[ni] || closed[ni]) continue;
      if (dx && dy && (grid[cy * W + nx] || grid[ny * W + cx])) continue;
      const ng = g[cur] + (dx && dy ? 1.414 : 1);
      if (ng < g[ni]) { came[ni] = cur; g[ni] = ng; f[ni] = ng + h(ni); if (!open.includes(ni)) open.push(ni); }
    }
  }
  return null;
}
