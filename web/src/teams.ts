// Con chi è condiviso un mazzo: con nessuno, con un team o, per quelli condivisi prima dei team, con tutti
// (vedi `DeckAudience` in `Teams.swift`).

import type { Deck } from "./deck.js";

/** Un team di cui si fa parte. */
export interface Team {
  readonly id: string;
  readonly name: string;
}

type Shared = Pick<Deck, "shared" | "team">;
export const isShared = ({ shared, team }: Shared) => shared || team !== undefined;

export const sharedWith = ({ shared, team }: Shared, teams: readonly Team[]) =>
  team !== undefined ? (teams.find(({ id }) => id === team)?.name ?? "Altro team") : shared ? "Tutti" : "Nessuno";

/** Cambia con chi è condiviso: una cosa sola per volta. */
export const shareWith = ({ team: _, ...deck }: Deck, { shared, team }: Shared): Deck =>
  ({ ...deck, shared, ...(team === undefined ? {} : { team }) });

export interface Choice extends Shared {
  label: string;
  current: boolean;
}

/** Le scelte di *Condividi con*; vuote se non c'è niente da scegliere. */
export function shareChoices(deck: Shared, teams: readonly Team[]): Choice[] {
  const choices: Shared[] = [
    { shared: false },
    ...[...teams].sort((a, b) => a.name.localeCompare(b.name, "it", { numeric: true })).map(({ id }) => ({ shared: false, team: id })),
  ];
  const same = (other: Shared) => other.team === deck.team && other.shared === deck.shared;
  // «Tutti», o un team da cui si è appena usciti: si vede com'è adesso, ma lasciato non si sceglie di nuovo.
  if (!choices.some(same)) choices.push({ shared: deck.shared, ...(deck.team === undefined ? {} : { team: deck.team }) });
  if (choices.length === 1) return [];
  return choices.map((choice) => ({
    ...choice, current: same(choice),
    label: !isShared(choice) && isShared(deck) ? "Nessuno (sparisce agli altri)" : sharedWith(choice, teams),
  }));
}
