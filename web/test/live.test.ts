// Il collegamento agli avvisi in tempo reale, contro un server finto. I casi seguono `LiveUpdatesTests.swift`.

import assert from "node:assert/strict";
import { test } from "node:test";
import { Live, retryDelay, type LiveChange, type LiveSocket } from "../src/live.js";

const wait = (time: number) => new Promise((resolve) => setTimeout(resolve, time));
async function until(condition: () => boolean) {
  for (let turn = 0; !condition(); turn += 1) {
    assert.ok(turn < 400, "Non è mai successo");
    await wait(5);
  }
}

class Server implements LiveSocket {
  onopen: any = null;
  onmessage: any = null;
  onclose: any = null;
  sent: any[] = [];
  closed = false;
  constructor(readonly url: string, readonly protocols: string[], private readonly refusing: boolean) {
    setTimeout(() => this.onopen?.(), 1);
  }
  push(value: object) { setTimeout(() => this.onmessage?.({ data: JSON.stringify(value) }), 1); }
  send(text: string) {
    const message = JSON.parse(text);
    this.sent.push(message);
    if (message.type === "connection_init") this.push({ type: "connection_ack", connectionTimeoutMs: 300_000 });
    if (message.type === "subscribe") {
      this.push(this.refusing ? { type: "subscribe_error", id: message.id } : { type: "subscribe_success", id: message.id });
    }
  }
  close() { this.closed = true; this.onclose?.(); }
}

function setup({ events = true, refusing = false, retry = 1 } = {}) {
  const servers: Server[] = [];
  const states: boolean[] = [];
  const changes: LiveChange[][] = [];
  const live = new Live({
    open: async () => ({
      user: "deckbuilder-ada", credentials: { accessKeyID: "k", secretAccessKey: "s", sessionToken: "t" },
      ...(events ? { events: { host: "api.test", realtime: "rt.test" } } : {}),
    }),
    socket: (url, protocols) => {
      const server = new Server(url, protocols, refusing);
      servers.push(server);
      return server;
    },
    onState: (value) => states.push(value), onChanges: (value) => changes.push(value), retry: () => retry,
  });
  return { live, servers, states, changes };
}

test("si collega al proprio canale e a quello condiviso, e passa gli avvisi", async () => {
  const { live, servers, states, changes } = setup();
  live.start();
  await until(() => states.length === 1);
  const [server] = servers;
  assert.equal(server!.url, "wss://rt.test/event/realtime");
  assert.match(server!.protocols[0]!, /^header-[A-Za-z0-9_-]+$/);
  assert.equal(server!.protocols[1], "aws-appsync-event-ws");
  assert.deepEqual(server!.sent.slice(1).map(({ channel }) => channel), ["/decks/deckbuilder-ada", "/decks/shared"]);
  server!.push({ type: "data", event: JSON.stringify({ changes: [{ id: "D1", ver: 2 }] }) });
  await until(() => changes.length === 1);
  assert.deepEqual(changes, [[{ id: "D1", ver: 2 }]]);
  // Già collegati: non se ne apre un altro.
  live.start();
  await wait(20);
  assert.deepEqual([servers.length, states], [1, [true]]);
  live.stop();
  assert.deepEqual([server!.closed, states], [true, [true, false]]);
  await wait(20);
  assert.equal(servers.length, 1);
});

test("se cade si ricollega da solo; tornando sulla pagina riprova subito", async () => {
  const { live, servers, states } = setup();
  live.start();
  await until(() => states.length === 1);
  servers[0]!.close();
  await until(() => states.length === 3);
  assert.deepEqual([servers.length, states], [2, [true, false, true]]);
  live.stop();

  const slow = setup({ retry: 100_000 });
  slow.live.start();
  await until(() => slow.states.length === 1);
  slow.servers[0]!.close();
  slow.live.start();
  await until(() => slow.states.length === 3);
  assert.equal(slow.servers.length, 2);
  slow.live.stop();
});

test("senza indirizzo, o rifiutati, non si risulta collegati", async () => {
  const off = setup({ events: false });
  off.live.start();
  await wait(20);
  assert.deepEqual([off.servers.length, off.states], [0, []]);
  const refused = setup({ refusing: true, retry: 100_000 });
  refused.live.start();
  await until(() => refused.servers[0]?.closed === true);
  assert.deepEqual([refused.servers.length, refused.states], [1, []]);
  refused.live.stop();
});

test("fermarsi mentre ci si collega vale: non resta niente di aperto", async () => {
  const { live, servers, states } = setup();
  live.start();
  live.stop();
  await wait(30);
  assert.deepEqual([servers.length, states], [0, []]);
});

test("le attese crescono fino a cinque minuti", () => {
  assert.deepEqual([retryDelay(0, 0), retryDelay(3, 1), retryDelay(1000, 1)], [500, 8000, 300_000]);
});
