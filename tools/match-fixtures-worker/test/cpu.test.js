// CPU budget check. Cloudflare Workers Free allows 10 ms of CPU per invocation (requests and cron runs alike). Node cannot
// read Cloudflare's CPU clock, so each scenario of scripts/measure-cpu.mjs runs in a fresh Node process (a cold isolate is
// what a twice-a-day cron gets) and the wall time of its synchronous work is taken as the CPU time. The best of several
// runs is used, which removes noise from other processes. Numbers are printed so that they end up in the test log.
//
// The budgets are the Free limit times CPU_BUDGET_SCALE (default 1.5: a busy test machine, and Node is not a Cloudflare
// isolate); CPU_BUDGET_SCALE=1 is the strict check. The fixtur.es scenario is expected NOT to fit and only has a sanity cap.

import test from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const FREE_PLAN_CPU_MS = 10;
const SCALE = Number(process.env.CPU_BUDGET_SCALE) > 0 ? Number(process.env.CPU_BUDGET_SCALE) : 1.5;
const SCRIPT = fileURLToPath(new URL("../scripts/measure-cpu.mjs", import.meta.url));

/** Runs a scenario `runs` times in fresh processes; returns the run with the smallest cold time. */
function measure(scenario, runs) {
  const results = [];
  for (let i = 0; i < runs; i += 1) {
    const child = spawnSync(process.execPath, [SCRIPT, scenario], { encoding: "utf8", timeout: 120000 });
    assert.equal(child.status, 0, `${scenario}: ${child.stderr}`);
    results.push(JSON.parse(child.stdout.trim().split("\n").pop()));
  }
  results.sort((a, b) => a.wallMs - b.wallMs);
  return { best: results[0], worst: results[results.length - 1], runs };
}

function line(label, { best, worst, runs }) {
  const warm = best.warmWallMs === undefined ? "" : `, warm repeat ${best.warmWallMs} ms`;
  return `${label.padEnd(44)} cold ${String(best.wallMs).padStart(6)} ms (best of ${runs}, worst ${worst.wallMs}; process.cpuUsage ${best.cpuMs} ms)${warm}`;
}

test("CPU: the club index, /next and the Odds API cron stay within the budget (10 ms of Workers Free x CPU_BUDGET_SCALE, 1.5 by default; set 1 for the strict check; measured in Node, cold)", () => {
  const budget = FREE_PLAN_CPU_MS * SCALE;
  const index = measure("index", 5);
  const small = measure("next-small", 5);
  const large = measure("next-large", 5);
  const odds = measure("odds-cron", 5);
  const again = measure("odds-cron-again", 5);
  console.log([
    `Workers Free CPU limit: ${FREE_PLAN_CPU_MS} ms per invocation (test budget ${budget} ms = limit x ${SCALE})`,
    line("club index + 3 lookups", index),
    line(`GET /next, state ${small.best.stateKiB} KiB (70 matches)`, small),
    line(`GET /next, state ${large.best.stateKiB} KiB (320 matches)`, large),
    line(`cron, Odds API only, first run (${odds.best.events} events)`, odds),
    line("cron, Odds API only, later run (state in KV)", again),
  ].join("\n"));
  assert.ok(index.best.wallMs <= 5, `index ${index.best.wallMs} ms`);
  assert.ok(small.best.wallMs <= FREE_PLAN_CPU_MS, `/next small ${small.best.wallMs} ms`);
  assert.ok(large.best.wallMs <= FREE_PLAN_CPU_MS, `/next large ${large.best.wallMs} ms`);
  assert.ok(odds.best.wallMs <= budget, `Odds API cron ${odds.best.wallMs} ms (budget ${budget} ms)`);
  assert.ok(again.best.wallMs <= budget, `Odds API cron with a stored state ${again.best.wallMs} ms (budget ${budget} ms)`);
  // 72 random events; the odd one names the same club twice (two spellings) and is dropped as bad data.
  assert.ok(odds.best.matches >= 65 && odds.best.matches <= 72, `the scenario really processed its events (${odds.best.matches})`);
  assert.equal(again.best.matches, odds.best.matches);
});

test("CPU: with fixtur.es on (five season files, about 2,500 events) one cron run does NOT fit Workers Free", () => {
  const all = measure("ics-cron", 3);
  const times = Math.round((all.best.wallMs / FREE_PLAN_CPU_MS) * 10) / 10;
  console.log([
    line(`cron, Odds API + 5 fixtur.es files (${all.best.events} events)`, all),
    `  -> ${times} x the Free limit: fixtur.es needs Workers Paid (30 s CPU), or fewer files; see README "Cost and limits"`,
  ].join("\n"));
  assert.ok(all.best.wallMs < 1000, `sanity cap: ${all.best.wallMs} ms`); // a regression to something quadratic would show here
  assert.ok(all.best.matches > 100 && all.best.matches < 1000, `matches ${all.best.matches}`);
  assert.ok(all.best.wallMs > FREE_PLAN_CPU_MS, "if this ever fits, the README's warning can go");
});
