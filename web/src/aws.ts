// Firma SigV4 e tabella dei mazzi, senza SDK (vedi `AWS.swift`).

import type { Table } from "./library.js";
import { attributes, ItemRejected, type Item, type RemoteItem } from "./sync.js";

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

const region = "eu-central-1";
const endpoint = `https://dynamodb.${region}.amazonaws.com/`;
const table = "deckbuilder-decks";

/** Un rifiuto di DynamoDB, con il suo codice. */
class Refused extends Error {
  constructor(readonly code: string) {
    super(`La tabella dei mazzi ha rifiutato la richiesta (${code}).`);
  }
}

async function dynamo(action: string, content: object, credentials: Credentials, transport: typeof fetch): Promise<any> {
  const body = JSON.stringify({ TableName: table, ...content });
  const headers = { "Content-Type": "application/x-amz-json-1.0", "X-Amz-Target": `DynamoDB_20120810.${action}` };
  const response = await transport(endpoint, {
    method: "POST",
    headers: await sign({ method: "POST", url: endpoint, headers, body }, credentials, region, "dynamodb"),
    body,
    signal: AbortSignal.timeout(20_000),
  });
  const answer: any = await response.json().catch(() => ({}));
  if (!response.ok) throw new Refused(String(answer.__type ?? `HTTP ${response.status}`).split("#").at(-1)!);
  return answer;
}

/** Tutti gli elementi di una partizione, pagina dopo pagina. */
export async function queryPartition(
  partition: string, credentials: Credentials, transport: typeof fetch = (...args) => fetch(...args),
): Promise<Item[]> {
  const items: Item[] = [];
  let next: Item | undefined;
  do {
    const page = await dynamo("Query", {
      KeyConditionExpression: "pk = :pk",
      ExpressionAttributeValues: { ":pk": { S: partition } },
      ConsistentRead: true,
      ...(next ? { ExclusiveStartKey: next } : {}),
    }, credentials, transport);
    items.push(...(page.Items ?? []));
    next = page.LastEvaluatedKey;
  } while (next);
  return items;
}

/**
 * Scrive un elemento, solo se in tabella non ce n'è uno più recente: in quel caso restituisce `false`. Fallisce con
 * `ItemRejected` se è l'elemento a non andare bene.
 */
export async function putItem(
  item: RemoteItem, credentials: Credentials, transport: typeof fetch = (...args) => fetch(...args),
): Promise<boolean> {
  try {
    await dynamo("PutItem", {
      Item: attributes(item),
      ConditionExpression: "attribute_not_exists(pk) OR #v <= :v",
      ExpressionAttributeNames: { "#v": "ver" },
      ExpressionAttributeValues: { ":v": { N: String(item.version) } },
    }, credentials, transport);
    return true;
  } catch (error) {
    if (error instanceof Refused && error.code === "ConditionalCheckFailedException") return false;
    if (error instanceof Refused && ["ValidationException", "HTTP 413"].includes(error.code)) throw new ItemRejected(error.message);
    throw error;
  }
}

/** La tabella con le credenziali di chi è entrato. */
export const tableWith = (credentials: Credentials, transport?: typeof fetch): Table => ({
  query: (partition) => queryPartition(partition, credentials, transport),
  put: (item) => putItem(item, credentials, transport),
});
