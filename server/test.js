// Integration test for the HAUNTED TAG room server. Starts the real server on a
// free port and drives it with real WebSocket clients.   Run: npm test
const { spawn } = require("child_process");
const assert = require("assert");
const WebSocket = require("ws");

const PORT = 20000 + Math.floor(Math.random() * 10000);
const URL = "ws://127.0.0.1:" + PORT;

class Client {
  constructor(label) {
    this.label = label;
    this.queue = [];
    this.waiters = [];
    this.ws = new WebSocket(URL);
    this.ws.on("message", raw => {
      const msg = JSON.parse(raw.toString());
      const i = this.waiters.findIndex(w => w.test(msg));
      if (i >= 0) this.waiters.splice(i, 1)[0].resolve(msg);
      else this.queue.push(msg);
    });
  }
  open() { return new Promise((res, rej) => { this.ws.on("open", res); this.ws.on("error", rej); }); }
  send(obj) { this.ws.send(JSON.stringify(obj)); }
  next(test, ms = 2000) {
    const t = typeof test === "string" ? (m => m.type === test) : test;
    const i = this.queue.findIndex(t);
    if (i >= 0) return Promise.resolve(this.queue.splice(i, 1)[0]);
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => reject(new Error(this.label + ": timed out waiting for message")), ms);
      this.waiters.push({ test: t, resolve: m => { clearTimeout(timer); resolve(m); } });
    });
  }
  close() { this.ws.close(); }
}

const FULL_POSE = {
  type: "pose",
  position: { x: 1, y: 0, z: 2 },
  head: { p: [1, 1.6, 2], q: [0, 0.707, 0, 0.707] },
  lh: [0.7, 1.1, 1.8],
  rh: [1.3, 1.2, 1.7],
};

async function main() {
  const server = spawn("node", ["index.js"], { cwd: __dirname, env: { ...process.env, PORT: String(PORT) } });
  let log = "";
  server.stdout.on("data", d => { log += d; });
  server.stderr.on("data", d => { log += d; });
  try {
    for (let i = 0; i < 50 && !log.includes("listening"); i++) await new Promise(r => setTimeout(r, 100));
    assert(log.includes("listening"), "server did not start: " + log);

    const health = await (await fetch("http://127.0.0.1:" + PORT + "/health")).json();
    assert.strictEqual(health.ok, true);
    console.log("ok  health endpoint");

    const a = new Client("A"), b = new Client("B");
    await Promise.all([a.open(), b.open()]);
    const aw = await a.next("welcome"), bw = await b.next("welcome");
    assert(aw.id && bw.id && aw.id !== bw.id);

    a.send({ type: "join_public", name: "Alice" });
    const aj = await a.next("joined");
    assert.strictEqual(aj.name, "Alice");
    assert.strictEqual(aj.players.length, 1);
    b.send({ type: "join_public", name: "Bob" });
    const bj = await b.next("joined");
    assert.strictEqual(bj.room.code, aj.room.code, "both players land in the same public room");
    assert.strictEqual(bj.players.length, 2, "joiner receives the existing roster");
    const pj = await a.next("player_joined");
    assert.strictEqual(pj.id, bw.id);
    assert.strictEqual(pj.name, "Bob");
    console.log("ok  two players join the same public room, roster + join notice delivered");

    a.send(FULL_POSE);
    const pose = await b.next("pose");
    assert.strictEqual(pose.id, aw.id);
    assert.strictEqual(pose.name, "Alice");
    assert.deepStrictEqual(pose.head, FULL_POSE.head);
    assert.deepStrictEqual(pose.lh, FULL_POSE.lh);
    assert.deepStrictEqual(pose.rh, FULL_POSE.rh);
    console.log("ok  head + both hands are relayed to the other player");

    // A pose must never be echoed back to its sender.
    await new Promise(r => setTimeout(r, 150));
    assert(!a.queue.some(m => m.type === "pose"), "sender must not receive its own pose");
    console.log("ok  sender does not receive its own pose");

    // Regression: a big jump (respawn / app pause) used to lock the player out.
    a.send({ ...FULL_POSE, position: { x: 90, y: 0, z: 90 }, head: { p: [90, 1.6, 90], q: [0, 0, 0, 1] }, lh: [90, 1, 90], rh: [90, 1, 90] });
    const jumped = await b.next("pose");
    assert.strictEqual(jumped.position.x, 90);
    a.send(FULL_POSE);
    const after = await b.next("pose");
    assert.strictEqual(after.position.x, 1);
    console.log("ok  a large position jump does not lock the player out");

    a.send({ type: "pose", position: { x: 3, y: 0, z: 4 } });
    const legacy = await b.next("pose");
    assert.strictEqual(legacy.head, undefined);
    assert.strictEqual(legacy.position.z, 4);
    console.log("ok  position-only (older client) poses still relay");

    a.send({ ...FULL_POSE, lh: [0, "x", 0] });
    const err = await a.next("error");
    assert.strictEqual(err.reason, "Invalid pose");
    a.send({ ...FULL_POSE, head: { p: [1e9, 0, 0], q: [0, 0, 0, 1] } });
    assert.strictEqual((await a.next("error")).reason, "Invalid pose");
    a.send({ type: "pose", position: { x: "nope" } });
    assert.strictEqual((await a.next("error")).reason, "Invalid position");
    console.log("ok  malformed / out-of-range poses are rejected");

    // Re-joining public while alone in a room must not strand the player.
    const c = new Client("C");
    await c.open();
    await c.next("welcome");
    c.send({ type: "create", name: "Carol<script>" });
    const cj = await c.next("joined");
    assert.strictEqual(cj.name, "Carolscript", "names are sanitised");
    c.send({ type: "join_public", name: "Carol" });
    const cj2 = await c.next("joined");
    assert.strictEqual(cj2.room.private, false);
    c.send({ type: "list" });
    const list = await c.next("room_list");
    assert(list.rooms.some(r => r.code === cj2.room.code), "public room is listed");
    console.log("ok  name sanitising and public re-join");

    a.close();
    const left = await b.next("player_left");
    assert.strictEqual(left.id, aw.id);
    console.log("ok  player_left is delivered when a player disconnects");

    b.close();
    c.close();
    console.log("\nAll server tests passed.");
  } finally {
    server.kill();
  }
}

main().catch(e => { console.error("FAIL", e.message); process.exit(1); });
