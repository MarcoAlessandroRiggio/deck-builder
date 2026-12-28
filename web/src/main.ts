import { tableWith } from "./aws.js";
import { Account, LoginAgain } from "./discord.js";
import { PSOClient } from "./pso-client.js";
import { run } from "./session.js";
import { showMessage } from "./ui.js";

const root = document.getElementById("app")!;
const account = new Account({
  origin: location.origin,
  local: localStorage,
  tab: sessionStorage,
  fetch: (...args) => fetch(...args),
  now: Date.now,
  exclusive: (work) => navigator.locks.request("discord-session", work) as ReturnType<typeof work>,
});

const signIn = async () => location.assign(await account.authorizationURL());

function askToSignIn(text = "Accedi con l’account Discord abilitato per vedere i tuoi mazzi.") {
  showMessage(root, "Deck Builder", text, ["Accedi con Discord", signIn]);
}

/** Non si è riusciti nemmeno a cominciare. */
function fail(error: unknown) {
  const text = error instanceof Error ? error.message : "Qualcosa non ha funzionato.";
  if (error instanceof LoginAgain || !account.session) askToSignIn(text);
  else showMessage(root, "Non riesco a caricare i mazzi", text, ["Riprova", () => location.reload()]);
}

const pso = new PSOClient({
  fetch: (...args) => fetch(...args), token: (renew) => account.accessToken(renew), tab: sessionStorage,
  go: (url) => location.assign(url),
});

const enter = (entered: boolean, linking?: URLSearchParams) => run({
  root, name: "deck-builder", pso, ...(linking ? { linking } : {}), signIn, askToSignIn, fail, forget: () => account.signOut(),
  open: async () => {
    const lease = await account.credentials();
    return { user: lease.user, table: tableWith(lease) };
  },
}, entered).catch(fail);

const query = new URLSearchParams(location.search);
if (query.has("pso")) {
  // Di ritorno da Play Sorcery Online (vedi `PsoBroker`): il codice non deve restare nell'indirizzo.
  history.replaceState(null, "", "/");
  if (account.session) void enter(false, query);
  else askToSignIn();
} else if (query.has("state")) {
  // Il codice di accesso non deve restare nell'indirizzo né nella cronologia.
  history.replaceState(null, "", "/");
  account.finish(query).then(() => enter(true), fail);
} else if (account.session) {
  void enter(false);
} else {
  askToSignIn();
}
