import { answer, type Job, type Material } from "./analysis.js";

// Nella pagina `self` è la finestra: qui è il worker, che i tipi del DOM non conoscono.
const worker = self as unknown as {
  onmessage: (event: MessageEvent<{ id: number; deck: Material; job: Job }>) => void; postMessage: (value: unknown) => void;
};
worker.onmessage = ({ data: { id, deck, job } }) => worker.postMessage({ id, result: answer(deck, job) });
