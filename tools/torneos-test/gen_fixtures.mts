// Genera cuadros de ejemplo con el motor del servidor (supabase/functions/_shared/bracket.ts) para probar el cliente.
// Uso: SRV=/ruta/al/servidor node tools/torneos-test/gen_fixtures.mts      (Node 22 o superior)
// Escribe tools/torneos-test/fixtures/<formato>_<n>.json = {players, timeline: [cuadro, cuadro, ...]}; cada cuadro es
// el estado tras cada «oleada» de partidas (como lo recibiría el cliente de tournament_get).
import { writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const srv = process.env.SRV || "/home/claude/srv-o2-torneos";
const B = await import(join(srv, "supabase/functions/_shared/bracket.ts"));

function rng(seed: number) {
  let s = seed >>> 0 || 1;
  return () => ((s = (Math.imul(s, 1664525) + 1013904223) >>> 0) / 4294967296);
}
const uuid = (i: number) => `00000000-0000-4000-8000-${String(i + 1).padStart(12, "0")}`;
const NOW = "2030-01-01T00:00:00.000Z";

function run(format: string, n: number, bestOf: number, keepAll: boolean) {
  const rnd = rng(n * 131 + format.length);
  const players = Array.from({ length: n }, (_, i) => uuid(i));
  const b = B.createBracket(format, players, "rating", { best_of: bestOf, max_forfeits: 2 });
  const timeline: unknown[] = [];
  const snap = () => timeline.push(JSON.parse(JSON.stringify(b)));
  B.settle(b);
  snap();
  let guard = 0;
  while (!b.champion && guard++ < 400) {
    const ready = B.readyMatches(b);
    if (!ready.length) break;
    ready.forEach((x: any, i: number) => B.markPlaying(b, x.match.id, `real-${guard}-${i}`, NOW));
    if (keepAll) snap();
    for (const x of ready) {
      const m = B.findMatch(b, x.match.id);
      const aWins = rnd() < 0.5;
      const need = B.winsNeeded(bestOf);
      const lose = Math.floor(rnd() * need);
      B.recordResult(b, m.id, { winner: aWins ? m.a : m.b, score: aWins ? { a: need, b: lose } : { a: lose, b: need } });
    }
    B.settle(b);
    if (keepAll || b.champion) snap();
  }
  // como mucho 9 instantáneas repartidas (primera y última siempre)
  if (timeline.length > 9) {
    const keep = new Set<number>();
    for (let i = 0; i < 9; i++) keep.add(Math.round((i * (timeline.length - 1)) / 8));
    return { players, timeline: timeline.filter((_, i) => keep.has(i)) };
  }
  return { players, timeline };
}

const formats = ["single_elim", "double_elim", "round_robin", "swiss", "groups_then_elim"];
for (const f of formats) {
  for (const n of f === "round_robin" ? [6, 8] : [6, 8, 11]) writeFileSync(join(here, "fixtures", `${f}_${n}.json`), JSON.stringify(run(f, n, n === 8 ? 3 : 1, true)));
  const big = run(f, 32, 1, false);
  writeFileSync(join(here, "fixtures", `${f}_32.json`), JSON.stringify({ players: big.players, timeline: [big.timeline[0], big.timeline[big.timeline.length - 1]] }));
}
console.log("fixtures listos");
