// Firma SigV4 e lettura della tabella dei mazzi, senza SDK (vedi `AWS.swift` e `DeckSync.swift`).

import { parseDeck, type Deck } from "./deck.js";

export interface Credentials {
  accessKeyID: string;
  secretAccessKey: string;
  sessionToken?: string;
}

const utf8 = new TextEncoder();
const hex = (bytes: ArrayBuffer) => [...new Uint8Array(bytes)].map((b) => b.toString(16).padStart(2, "0")).join("");
const sha256 = async (text: string) => hex(await crypto.subtle.digest("SHA-256", utf8.encode(text)));

async function hmac(key: ArrayBuffer | Uint8Array<ArrayBuffer>, text: string): Promise<ArrayBuffer> {
  const imported = await crypto.subtle.importKey("raw", key, { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return crypto.subtle.sign("HMAC", imported, utf8.encode(text));
}

export interface SignedRequest {
  method: string;
  url: string;
  headers: Record<string, string>;
  body: string;
}

/** Le intestazioni con la firma. Basta per richieste senza query string, le sole usate. */
export async function sign(
  request: SignedRequest, credentials: Credentials, region: string, service: string, date = new Date(),
): Promise<Record<string, string>> {
  const stamp = date.toISOString().replace(/[-:]|\.\d{3}/g, "");
  const day = stamp.slice(0, 8);
  const headers: Record<string, string> = { ...request.headers, "X-Amz-Date": stamp };
  if (credentials.sessionToken) headers["X-Amz-Security-Token"] = credentials.sessionToken;

  const url = new URL(request.url);
  // `Host` lo mette il browser: si firma soltanto.
  const all = [["host", url.host], ...Object.entries(headers).map(([k, v]) => [k.toLowerCase(), v.trim()])]
    .sort(([a], [b]) => (a! < b! ? -1 : 1));
  const signed = all.map(([name]) => name).join(";");
  const canonical = [
    request.method, url.pathname, "", all.map(([name, value]) => `${name}:${value}\n`).join(""), signed,
    await sha256(request.body),
  ].join("\n");

  const scope = `${day}/${region}/${service}/aws4_request`;
  const toSign = ["AWS4-HMAC-SHA256", stamp, scope, await sha256(canonical)].join("\n");
  let key: ArrayBuffer | Uint8Array<ArrayBuffer> = utf8.encode(`AWS4${credentials.secretAccessKey}`);
  for (const part of [day, region, service, "aws4_request"]) key = await hmac(key, part);
  const signature = hex(await hmac(key, toSign));
  headers["Authorization"] =
    `AWS4-HMAC-SHA256 Credential=${credentials.accessKeyID}/${scope}, SignedHeaders=${signed}, Signature=${signature}`;
  return headers;
}

type Attribute = { S?: string; N?: string };
type Item = Record<string, Attribute>;

const region = "eu-central-1";
const endpoint = `https://dynamodb.${region}.amazonaws.com/`;
export const sharedPartition = "SHARED";

/** Tutti gli elementi di una partizione, pagina dopo pagina. */
export async function queryPartition(
  partition: string, credentials: Credentials, transport: typeof fetch = (...args) => fetch(...args),
): Promise<Item[]> {
  const items: Item[] = [];
  let next: Item | undefined;
  do {
    const body = JSON.stringify({
      TableName: "deckbuilder-decks",
      KeyConditionExpression: "pk = :pk",
      ExpressionAttributeValues: { ":pk": { S: partition } },
      ConsistentRead: true,
      ...(next ? { ExclusiveStartKey: next } : {}),
    });
    const request = {
      method: "POST",
      url: endpoint,
      headers: { "Content-Type": "application/x-amz-json-1.0", "X-Amz-Target": "DynamoDB_20120810.Query" },
      body,
    };
    const response = await transport(endpoint, {
      method: "POST",
      headers: await sign(request, credentials, region, "dynamodb"),
      body,
      signal: AbortSignal.timeout(20_000),
    });
    const page: any = await response.json().catch(() => ({}));
    if (!response.ok) {
      const code = String(page.__type ?? `HTTP ${response.status}`).split("#").at(-1);
      throw new Error(`I mazzi non si leggono (${code}).`);
    }
    items.push(...(page.Items ?? []));
    next = page.LastEvaluatedKey;
  } while (next);
  return items;
}

const uuid = /^[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}$/i;

/**
 * I mazzi da mostrare: per ognuno vale l'elemento più recente fra le due partizioni, come in `SyncPlan`; a parità,
 * quello non eliminato. `unreadable` conta quelli che questa versione non sa leggere.
 */
export function currentDecks(items: Item[]): { decks: Deck[]; unreadable: number } {
  const latest = new Map<string, { version: number; body?: string; shared: boolean }>();
  for (const { pk, sk, ver, body } of items) {
    // Le versioni salvate a mano hanno una chiave più lunga e qui non servono.
    if (!pk?.S || !sk?.S || !uuid.test(sk.S) || !ver?.N) continue;
    const id = sk.S.toUpperCase();
    const item = {
      version: Number(ver.N), shared: pk.S === sharedPartition, ...(body?.S === undefined ? {} : { body: body.S }),
    };
    const other = latest.get(id);
    const wins = !other || item.version > other.version
      || (item.version === other.version && other.body === undefined && item.body !== undefined);
    if (wins) latest.set(id, item);
  }
  const decks: Deck[] = [];
  let unreadable = 0;
  for (const [id, { body, shared }] of latest) {
    if (body === undefined) continue;
    const deck = parseDeck(body, id, shared);
    if (deck) decks.push(deck);
    else unreadable += 1;
  }
  return { decks, unreadable };
}
