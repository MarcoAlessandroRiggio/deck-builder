// Le carte dell'API ufficiale e gli indirizzi delle immagini (vedi `Card.swift` e `RemoteImages.swift`).

export const elements = ["air", "earth", "fire", "water"] as const;
export type Element = (typeof elements)[number];
export const elementLabels: Record<Element, string> = { air: "aria", earth: "terra", fire: "fuoco", water: "acqua" };

export interface Printing {
  slug: string;
  set: { code: string; name: string };
  meta: { finish: string; product: string; typeline?: string | null };
}

export interface Card {
  name: string;
  slug: string;
  engine: {
    type: string;
    category: string;
    rarity: string | null;
    rules: string | null;
    cost: number | null;
    attack?: number | null;
    defense?: number | null;
    elements: string[];
    subtypes: string[];
    keywords: string[];
  } & Record<Element, number>;
  printings: Printing[];
}

export type Catalog = Map<string, Card>;

const areTexts = (value: unknown) => Array.isArray(value) && value.every((text) => typeof text === "string");

const isCard = (value: any): value is Card =>
  typeof value?.name === "string" &&
  typeof value.slug === "string" &&
  typeof value.engine?.type === "string" &&
  elements.every((element) => typeof value.engine[element] === "number") &&
  areTexts(value.engine.elements) && areTexts(value.engine.subtypes) && areTexts(value.engine.keywords) &&
  Array.isArray(value.printings) &&
  value.printings.every((p: any) => typeof p?.slug === "string" && typeof p.set?.code === "string" && typeof p.set.name === "string" && p.meta);

/** Una carta che non si legge si salta; se non se ne legge nessuna, il formato è cambiato ed è un errore. */
export function parseCatalog(json: string): Catalog {
  const list: unknown = JSON.parse(json);
  const cards = Array.isArray(list) ? list.filter(isCard) : [];
  if (cards.length === 0) throw new Error("Il catalogo delle carte non si legge.");
  return new Map(cards.map((card) => [card.slug, card]));
}

const imageBase = "https://raw.githubusercontent.com/doppiam/sorcery-tcg-cards-db/main/data/imgs/thumbs";
/** Codice del set → cartella e prefisso: la stessa tabella di `RemoteImages.swift`. */
const imageSets: Record<string, [folder: string, prefix: string]> = {
  "001": ["Alpha", "alp"],
  "002": ["Beta", "bet"],
  "004": ["Arthurian_Legends", "art"],
  "005": ["Dragonlord", "dra"],
  "006": ["Gothic", "got"],
  "008": ["Frost_Mage_Vs._Lavamancer", "fro"],
  "999": ["Promotional", "pro"],
};

export function imageURL(printing: Printing): string | undefined {
  const set = Object.hasOwn(imageSets, printing.set.code) ? imageSets[printing.set.code] : undefined;
  const parts = printing.slug.split("-");
  if (!set || parts.length < 4 || parts[0] !== printing.set.code || parts.includes("")) return undefined;
  const [product, finish] = parts.slice(-2);
  const file = `${set[1]}-${parts.slice(1, -2).join("-")}-${product}-${finish}.jpg`;
  return [imageBase, set[0], encodeURIComponent(`${product}_${finish}`), encodeURIComponent(file)].join("/");
}

/** Dalla stampa preferita alle altre: Standard prima di Foil, Booster prima del resto. */
export function imageURLs(card: Card): string[] {
  const rank = (p: Printing) =>
    `${p.meta.finish === "Standard" ? 0 : 1}${p.meta.product === "Booster" ? 0 : 1}${p.set.code}`;
  return card.printings
    .toSorted((a, b) => (rank(a) < rank(b) ? -1 : rank(a) > rank(b) ? 1 : 0))
    .flatMap((printing) => imageURL(printing) ?? []);
}

export function typeline(card: Card): string {
  return card.printings.find((p) => p.meta.typeline)?.meta.typeline ?? card.engine.type;
}

/** Gli elementi della carta, anche di quelle senza soglia. */
export const cardElements = (card: Card): Element[] =>
  elements.filter((element) => card.engine.elements.some((name) => name.toLowerCase() === element));

/** «Soglia 2 fuoco, 1 aria», oppure ciò che un sito fornisce. */
export function thresholdText(card: Card): string {
  const parts = elements.filter((e) => card.engine[e] > 0).map((e) => `${card.engine[e]} ${elementLabels[e]}`);
  if (parts.length === 0) return "";
  return `${card.engine.type === "Site" ? "Fornisce" : "Soglia"} ${parts.join(", ")}`;
}
