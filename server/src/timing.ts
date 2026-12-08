import { AsyncLocalStorage } from "node:async_hooks";
import pg from "pg";

/**
 * Per-request timing: total handler time plus how many database queries ran and how long they took.
 * Reported in a Server-Timing header so the client (and devtools) can tell server time from network time.
 */
type Stats = { queries: number; dbMs: number };
const store = new AsyncLocalStorage<Stats>();

let patched = false;
function patchPg() {
  if (patched) return;
  patched = true;
  // Pool.query and PoolClient.query both end up in Client.prototype.query.
  const orig = pg.Client.prototype.query as (...args: unknown[]) => unknown;
  pg.Client.prototype.query = function (this: pg.Client, ...args: unknown[]) {
    const stats = store.getStore();
    const out = orig.apply(this, args);
    if (stats && out && typeof (out as Promise<unknown>).then === "function") {
      const t0 = performance.now();
      stats.queries++;
      (out as Promise<unknown>).then(
        () => (stats.dbMs += performance.now() - t0),
        () => (stats.dbMs += performance.now() - t0),
      );
    }
    return out;
  } as typeof pg.Client.prototype.query;
}

export function runTimed<T>(fn: () => Promise<T>): Promise<{ out: T; stats: Stats }> {
  patchPg();
  const stats: Stats = { queries: 0, dbMs: 0 };
  return store.run(stats, async () => ({ out: await fn(), stats }));
}

export function serverTimingHeader(totalMs: number, stats: Stats) {
  return `app;dur=${totalMs.toFixed(1)}, db;dur=${stats.dbMs.toFixed(1)};desc="${stats.queries} queries"`;
}
