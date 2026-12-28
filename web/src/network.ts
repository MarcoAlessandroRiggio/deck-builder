// La rete che manca non è un errore come gli altri: il lavoro continua, e si sincronizza dopo.

export class Unreachable extends Error {
  constructor(cause?: unknown) {
    super("Senza connessione, o il server non risponde.", { cause });
  }
}

/** Come `fetch`, ma se la richiesta non arriva a destinazione, o la risposta tarda troppo, fallisce con `Unreachable`. */
export const reaching = (send: typeof fetch): typeof fetch => async (...args) => {
  try {
    return await send(...args);
  } catch (error) {
    throw new Unreachable(error);
  }
};
