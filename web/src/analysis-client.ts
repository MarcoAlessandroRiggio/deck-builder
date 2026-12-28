// Chiede i calcoli ai worker: uno per tipo, così la tabella, che può essere lenta, non fa aspettare gli altri. Partono
// la prima volta che servono.

import type { Answers, Job, Material } from "./analysis.js";

interface Desk {
  worker: Worker;
  waiting: Map<number, { resolve: (value: any) => void; reject: (error: Error) => void }>;
}
const desks = new Map<Job["kind"], Desk>();
let last = 0;

function open(kind: Job["kind"]): Desk {
  const waiting: Desk["waiting"] = new Map();
  const worker = new Worker(new URL("./analysis-worker.js", import.meta.url), { type: "module" });
  worker.onmessage = ({ data: { id, result } }) => { waiting.get(id)?.resolve(result); waiting.delete(id); };
  worker.onerror = () => {
    // Non si carica o si è rotto: chi aspetta lo sa, e la prossima richiesta ne fa partire un altro.
    worker.terminate();
    desks.delete(kind);
    for (const { reject } of waiting.values()) reject(new Error("Il calcolo non è riuscito."));
  };
  const desk = { worker, waiting };
  desks.set(kind, desk);
  return desk;
}

export function analyse<Kind extends Job["kind"]>(deck: Material, job: Extract<Job, { kind: Kind }>): Promise<Answers[Kind]> {
  return new Promise((resolve, reject) => {
    const id = last += 1;
    const { worker, waiting } = desks.get(job.kind) ?? open(job.kind);
    waiting.set(id, { resolve, reject });
    worker.postMessage({ id, deck, job });
  });
}
