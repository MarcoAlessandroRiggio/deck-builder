import { showMessage, start } from "./app.js";
import { currentDecks, queryPartition, sharedPartition } from "./aws.js";
import { loadCatalog } from "./cards-cache.js";
import { Account, LoginAgain } from "./discord.js";

const root = document.getElementById("app")!;
const account = new Account({
  origin: location.origin,
  local: localStorage,
  tab: sessionStorage,
  fetch: (...args) => fetch(...args),
  now: Date.now,
  exclusive: (work) => navigator.locks.request("discord-session", work) as ReturnType<typeof work>,
});

function askToSignIn(text = "Accedi con l’account Discord abilitato per vedere i tuoi mazzi.") {
  showMessage(root, "Deck Builder", text, ["Accedi con Discord", async () => {
    location.assign(await account.authorizationURL());
  }]);
}

function fail(error: unknown) {
  const text = error instanceof Error ? error.message : "Qualcosa non ha funzionato.";
  if (error instanceof LoginAgain) {
    account.signOut();
    askToSignIn(text);
  } else if (account.session) {
    showMessage(root, "Non riesco a caricare i mazzi", text, ["Riprova", run]);
  } else {
    askToSignIn(text);
  }
}

async function run() {
  try {
    showMessage(root, "Deck Builder", "Carico i mazzi…");
    const { user } = await account.credentials();
    await start(root, {
      user,
      load: async () => {
        const lease = await account.credentials();
        const [mine, shared, catalog] = await Promise.all([
          queryPartition(`USER#${lease.user}`, lease), queryPartition(sharedPartition, lease), loadCatalog(),
        ]);
        return { ...currentDecks([...mine, ...shared]), catalog };
      },
      signOut: () => { account.signOut(); askToSignIn(); },
    }, fail);
  } catch (error) {
    fail(error);
  }
}

const query = new URLSearchParams(location.search);
if (query.has("state")) {
  // Il codice di accesso non deve restare nell'indirizzo né nella cronologia.
  history.replaceState(null, "", "/");
  account.finish(query).then(run, fail);
} else if (account.session) {
  run();
} else {
  askToSignIn();
}
