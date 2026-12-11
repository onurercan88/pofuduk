import test from "node:test";
import assert from "node:assert/strict";
import worker, { dispatch } from "../src/index.js";

const env = { GITHUB_TOKEN: "test-token" };

test("asks GitHub to run the rain map workflow on main", async () => {
  const calls = [];
  await dispatch(env, async (url, init) => {
    calls.push({ url, init });
    return new Response(null, { status: 204 });
  });
  assert.equal(calls.length, 1);
  assert.equal(calls[0].url,
    "https://api.github.com/repos/onurercan88/pofuduk/actions/workflows/rain-map.yml/dispatches");
  assert.equal(calls[0].init.method, "POST");
  assert.equal(calls[0].init.headers.Authorization, "Bearer test-token");
  assert.ok(calls[0].init.headers["User-Agent"]);
  assert.deepEqual(JSON.parse(calls[0].init.body), { ref: "main" });
});

test("a refusal fails the run and does not repeat the token", async () => {
  const send = async () => new Response("no", { status: 401 });
  await assert.rejects(dispatch(env, send), (error) => {
    assert.match(error.message, /401/);
    assert.doesNotMatch(error.message, /test-token/);
    return true;
  });
});

test("sends nothing without a token", async () => {
  let sent = false;
  await assert.rejects(dispatch({}, async () => { sent = true; }), /GITHUB_TOKEN/);
  assert.equal(sent, false);
});

test("the cron dispatches, and there is no web address", async (t) => {
  const send = t.mock.method(globalThis, "fetch", async () => new Response(null, { status: 204 }));
  await worker.scheduled({}, env);
  assert.equal(send.mock.callCount(), 1);
  assert.equal(worker.fetch, undefined);
});
