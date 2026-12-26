# Iniziative

Le cose che vogliamo fare, con i passi, i follow-up e le domande aperte. Lo tiene aggiornato **ogni agente**
(e ogni persona) che lavora sul repository; le regole sono in `AGENTS.md` ▸ *Iniziative e changelog*.

- Un'iniziativa ha uno **stato**: `Da fare`, `In corso`, `In attesa` (serve una risposta o una verifica a mano),
  `Fatta`.
- I passi sono una lista di caselle (`- [ ]` / `- [x]`): spunta un passo quando il codice è scritto, `swift build`
  e `swift test` passano e la documentazione è allineata.
- Ciò che emerge durante il lavoro e non si fa subito va in *Follow-up* (dell'iniziativa, o in fondo se è a sé).
- Quando un'iniziativa (o una sua parte rilasciabile) è finita, si scrive in `CHANGELOG.md` sotto *Non rilasciato*
  e qui si toglie, lasciando una riga in *Concluse* con il rimando al changelog.

---

## Ricerca carte con i prezzi (iPhone)

**Stato:** In corso (fatte Trolls of the Realm, Cardmarket e CardTrader, provata sul telefono). **Perché:** cercare una carta e vedere a video quanto costa su Cardmarket,
CardTrader, CardNexus e Trolls of the Realm.

### Analisi (verificata il 22/12/2026)

| Fonte | Accesso | Chiave | Cosa si ottiene | Limiti e dubbi |
| --- | --- | --- | --- | --- |
| Trolls of the Realm | API pubblica del negozio WooCommerce: `/wp-json/wc/store/v1/products?search=` | no | prezzo in EUR, disponibilità, set, finitura (attributi del prodotto), link; singole Near Mint | non documentata dal negozio; nessun divieto in `robots.txt`; meglio avvisare il titolare |
| Cardmarket | file giornaliero pubblico `downloads.s3.cardmarket.com/productCatalog/priceGuide/price_guide_<gioco>.json` e catalogo dei prodotti | no | valori aggregati in EUR (minimo, tendenza, medie), non le singole offerte | Sorcery è il gioco 25; le espansioni sono numeri (tabella in `Cardmarket.swift`); il sito non va letto in automatico |
| CardNexus | API ufficiale `public-api.cardnexus.com/v1` (`/products/search`, `/products/{id}/prices`, `/feeds/{gameId}/prices`) | sì, personale, gratis per ora | prezzo minimo e offerte per condizione e lingua, regioni EU/NA | 60 richieste/min; i valori Cardmarket/TCGplayer dati da loro richiedono un permesso a parte (non serve chiederlo); Sorcery da confermare in `GET /games` (il sito ha le pagine) |
| CardTrader | API ufficiale `api.cardtrader.com/api/v2` (`/expansions`, `/blueprints`, `/marketplace/products`) | sì, token del proprietario, sul server | le 25 offerte più economiche per carta (condizione, lingua, foil) | 10 richieste/s; la documentazione ufficiale ha rifiutato la lettura automatica (403): formato ripreso da note pubbliche di terzi (`Eomm/cardtrader-api-skills`), confermato dalla prova sul telefono; termini non trovati; il token vale per tutto l'account |

### Progetto

- Tutta la logica in `DeckCore`: modello `PriceQuote` (fonte, set, finitura, condizione, lingua, importo, valuta, tipo
  di valore, disponibilità, link, data), un protocollo per fonte con `transport` finto nei test, abbinamento
  carta → prodotto per nome normalizzato + set + finitura, cache su disco con scadenza (Cardmarket un giorno, le altre
  qualche ora).
- Richieste solo su azione dell'utente, per la carta aperta: niente scaricamenti in blocco (tranne il file giornaliero
  che Cardmarket pubblica apposta).
- Una fonte che fallisce o non è configurata non blocca le altre: la sua riga dice il motivo e offre il link.
- Valori di natura diversa (tendenza di mercato, offerta minima, prezzo di negozio) sempre etichettati, senza un
  «migliore prezzo» che li mescoli; le spese di spedizione non sono comprese.
- Schermata: solo iPhone, voce **Prezzi** in *Strumenti* nella lista dei mazzi (presente anche senza mazzi), con
  ricerca (riusa `CardFilter`) e, per la carta scelta, i prezzi raggruppati per stampa, una riga per fonte.
- Chiavi delle fonti sul server (`deck-builder-infra`), mai nell'app; nessuna nuova dipendenza.

### Passi

- [x] 1. `DeckCore`: modello, abbinamento, cache, fonte Trolls of the Realm, con test su risposte di esempio.
- [x] 2. Schermata Prezzi su iPhone (ricerca, dettaglio, link, stati di errore; `PHONE_PRICES` per provarla).
- [x] 3. Cardmarket: verificare id del gioco e formato dei file, poi scaricamento giornaliero e abbinamento.
- [ ] 4. CardNexus: chiave nelle Impostazioni, prezzi per prodotto.
- [x] 5. CardTrader: offerte per carta (`CardTrader.swift`) attraverso la Lambda `CardTraderBroker` di `deck-builder-infra`.
- [x] 5a. Token salvato in SSM, deploy fatto, indirizzo in `CardTraderConfig.standard`.
- [x] 5b. CardTrader: provato sul telefono con il token vero (22/12/2026).
- [ ] 6. README, AGENTS, CHANGELOG.

### Decisioni

- Solo app iPhone (22/12/2026); il Mac non cambia.
- CardTrader passa dal backend (22/12/2026): chi usa l'app non deve creare un proprio token.

### Follow-up

- Una sigla di set nuova (dopo α, β, AL, FvL) va aggiunta a `TrollsOfTheRealm.marks`, altrimenti le sue carte
  risultano senza inserzioni.
- Un'espansione nuova di Cardmarket va aggiunta a `Cardmarket.expansions` (intanto risulta «Altro set»).
- Aprire i prezzi anche dal dettaglio di una carta nel mazzo.
- Avvisare il negozio che l'app legge la sua API (lo fa l'utente, se vuole).

### Domande aperte

- Solo consultazione della singola carta, o anche il valore di un mazzo? (Il piano copre la singola carta.)
- CardNexus: chiave sul server come CardTrader?

---

## Versioni numerate, numero su PSO e replay per mazzo (Mac e iPhone)

**Stato:** In corso (numeri e titolo su PSO fatti e provati; replay da fare). **Perché:** riconoscere le versioni con un numero, anche
su PSO, e raccogliere i replay delle partite raggruppati per mazzo e versione. Il ripristino resta com'è.

### Cosa dà PSO (documentazione riletta il 26/12/2026)

- Non c'è un endpoint per le partite o i replay del giocatore collegato. «Full replays aren't available».
- `GET /replays/top` e il file di esempio settimanale sono replay anonimi di altri.
- Le regole vietano di leggere il sito in automatico per ciò che l'API lascia fuori.
- Il mazzo ha `title` ma nessun campo descrizione: il numero può stare solo nel titolo.
- `PUT /me/decks/{id}` è descritto come sostituzione delle carte; il nome si cambia con `PATCH`. Oggi l'app manda il
  titolo nel `PUT` e la Lambda non inoltra `PATCH`: il titolo si aggiorna (provato).

### 1. Numeri di versione

- `DeckVersion.number` (opzionale, le versioni di oggi si numerano in ordine di creazione). Si mostra «v3», con il
  nome accanto se c'è («v3 · Anti-aggro»).
- Un numero non si riusa dopo un'eliminazione: il più alto usato per mazzo si conserva in locale e nei segnaposto
  in tabella.
- Due dispositivi scollegati possono dare lo stesso numero. Alla sincronizzazione lo tiene la versione già caricata
  su PSO, altrimenti la più vecchia; l'altra prende il primo libero (funzione pura in `VersionSyncPlan`, con test).
- Contenuto uguale a una versione esistente = stesso numero: ripristinare la v2 e caricarla dà di nuovo «v2».
- Le app vecchie conservano `number` (`unknownFields`) e non lo mostrano.
- Superata la decisione del 22/12/2026 «niente numeri progressivi».

### 2. Numero nel titolo su PSO

- *Carica*, *Aggiorna* e *Sovrascrivi PSO* assegnano (o ritrovano) la versione **prima** di inviare: titolo
  `Nome · v3`.
- Leggendo da PSO (*Porta qui*, import, confronto dei nomi, *Collega a…*) il suffisso ` · vN` si toglie: il nome del
  mazzo nell'app non cambia mai per questo.

### 3. Replay per mazzo

- Si aggiungono a mano: si incolla il link del replay, si sceglie il mazzo. Nessuna richiesta a PSO; si accettano
  solo link https di `playsorcery.online`.
- La versione è proposta dalla data della partita (quale versione era su PSO allora, dai riferimenti salvati) e si
  può cambiare.
- Campi: link, data, mazzo, versione (id e numero), esito, chi ha iniziato, Avatar avversario, nota; solo link,
  mazzo e data obbligatori.
- Schermata *Partite* del mazzo: raggruppate per versione, con vittorie e sconfitte per versione e per Avatar
  avversario; in *Strumenti* l'elenco di tutti i mazzi.
- Salvati come le versioni, fuori da `Deck`: `deck-replays/<mazzo>/`, in tabella `sk = <mazzo>#r#<replay>` (le app di
  oggi le ignorano). Eliminare una versione non elimina le sue partite, che restano sotto il suo numero.
- In parallelo, chiedere a PSO un endpoint con le partite del giocatore collegato (la richiesta la manda il
  proprietario sul loro Discord): con quello l'inserimento diventa automatico.

### Decisioni (26/12/2026)

- Per una partita propria PSO dà un link da copiare: i replay si aggiungono incollandolo.
- Titolo su PSO `Nome · v3`.

### Follow-up

- I mazzi già «Aggiornati» su PSO prendono il numero solo al prossimo cambiamento.
- Se la sincronizzazione rinumera una versione già caricata, lo stato resta «Aggiornato» con il titolo vecchio.

### Passi

- [x] 0a. Il titolo si aggiorna con il `PUT` (provato su PSO il 26/12/2026): nessun `PATCH`, nessun deploy.
- [ ] 0b. Formato del link di un replay (host e percorso).
- [x] 1. `DeckCore`: numero, assegnazione, numerazione delle vecchie, conflitti, ripristino; test.
- [x] 2. Mac e iPhone: numero in *Versioni*, *Confronto* e sul mazzo.
- [x] 3. PSO: numero calcolato prima dell'invio (la versione si salva a caricamento riuscito), suffisso nel
  titolo e rimozione in lettura; test.
- [ ] 4. `DeckCore`: partite (modello, controllo del link, versione proposta, statistiche, disco, sincronizzazione);
  test.
- [ ] 5. Schermate *Partite* su Mac e iPhone.
- [ ] 6. Prova a mano, README, AGENTS, CHANGELOG.

I passi 1–3 si possono rilasciare prima dei passi 4–5.

### Domande aperte

- I replay di un mazzo condiviso li vedono tutti, come le versioni? (Proposta: sì.)

---

## Versioni del mazzo (Mac e iPhone)

**Stato:** In attesa (manca la prova a mano). **Perché:** tenere le versioni di una lista (tornarci, confrontarle) e avere un punto a cui
legare i dati che in futuro si scaricheranno da PSO.

### Cosa dà PSO (documentazione letta il 22/12/2026, <https://playsorcery.online/developers>)

| Dato | Documentato | Note |
| --- | --- | --- |
| Mazzo collegato, stato attuale | sì, `GET /me/decks/{id}` | `id`, `title`, `kind`, `visibility`, `revision`, `createdAt`, `updatedAt`, `editable`, `cardCount`, `url`, `cards` (`cardId`, `name`, `variantSlug`, `foil`, `quantity`, `zone`). L'elenco non ha le carte |
| Revisione | solo quella attuale | serve per `If-Match` nelle scritture (409 se è cambiata). Il formato non è definito: è una stringa opaca |
| Revisioni passate, cronologia | **no** | non c'è alcun endpoint: ciò che cambia su PSO fra due letture è perso |
| Partite, vittorie o statistiche di un mazzo o di una revisione | **no** | |
| Analytics di carte, meta e aperture; `POST /analytics/query` | sì, ma aggregate | su **tutte** le partite di PSO, escono il 1° e il 15; si filtrano per formato, date, Avatar, colori, carte; sotto 20 partite e 10 match sono `null`. Non riguardano il mazzo né il giocatore |
| `GET /replays/top` | sì | i migliori giocatori di un archetipo, anonimi; nessuna decklist né id |

Vincoli di PSO per le analytics: chiave personale `x-pso-api-key` (30 richieste/min, 1.500/giorno, `query` 10 e 200)
che sta **solo sul server**, mai nell'app; citare PSO con un link dove i dati compaiono; tenere una propria copia
(`ETag`/`If-None-Match`, `/releases` al massimo una volta al giorno).

### Cos'è una versione

- Una **fotografia della lista**: Avatar, Spellbook, Atlas e Collection (carte, zone, copie). Non contiene
  Maybeboard, tag, note e nome del mazzo.
- Il mazzo resta la copia di lavoro. «Versione attuale» o «modificato dall'ultima versione» si calcolano
  confrontando l'impronta del contenuto (`Decklist.hash` sulle righe `zona/slug/copie` ordinate: non dipende dal
  catalogo né dal nome, a differenza di `PSOSync.fingerprint`).
- Il contenuto non cambia mai; si possono cambiare nome e nota, si può eliminare, e si aggiungono i riferimenti PSO.
- Si mostra con il nome, o con la data se non ne ha (niente numeri progressivi: due dispositivi li duplicherebbero).
- Non sostituisce `DeckBackup` (rete di sicurezza automatica, locale, ultime 10), che resta com'è.

### Quando se ne crea una (proposta)

1. A mano: *Salva versione*.
2. Dopo un *Carica* o *Aggiorna* su PSO riuscito, e quando si collega o si importa un mazzo uguale a quello di PSO:
   la versione con quel contenuto riceve il riferimento `(account, deckID, revision, data)`; se non c'è si crea.
3. Prima di *Porta qui* e prima di ripristinare una versione, se la lista attuale non è già salvata.

Mai a ogni modifica. Contenuto uguale all'ultima versione = nessun doppione, si aggiunge solo il riferimento (PSO
cambia revisione anche per un cambio di titolo o visibilità: una versione può averne più d'uno).

### Salvataggio e sincronizzazione

- **Fuori da `Deck`**: `Deck` e gli elementi già in tabella non cambiano, quindi nessuna migrazione.
  `DeckVersion` (Codable, campi nuovi opzionali, con `unknownFields`): `id`, `deckID`, `createdAt`, `updatedAt`,
  `entries`, `name?`, `note?`, `pso?`.
- Disco: `deck-versions/<deckID>/<versionID>.json` accanto a `decks` (non dentro: `DeckStorage.load` legge tutti i
  `.json` di quella cartella).
- DynamoDB: stessa tabella e stessa partizione del mazzo, `sk = <deckID>#v#<versionID>`, `ver` e `body` come per i
  mazzi, segnaposto senza `body` per le eliminazioni. Le app di oggi le ignorano, perché `RemoteDeck.init?` scarta
  le `sk` che non sono un UUID (da bloccare con un test). I permessi attuali bastano: **nessun cambio a
  `deck-builder-infra`**.
- Perché non un campo `versions` dentro il mazzo: la sincronizzazione tiene il mazzo intero più recente, quindi una
  modifica da un altro dispositivo cancellerebbe versioni; inoltre un elemento DynamoDB arriva al massimo a 400 KB e
  ogni modifica ricaricherebbe tutta la cronologia.
- Unione: per `id`, vince la modifica più recente; i riferimenti PSO si sommano. `healClock`, il proprietario dei
  mazzi (`SyncOwner`) e i file illeggibili valgono anche per le versioni.
- Condividere o rendere personale un mazzo sposta le sue versioni nell'altra partizione (copia + segnaposto), anche
  se il cambio è stato fatto da un'app vecchia.
- Eliminare un mazzo non elimina le versioni; *Recupera mazzo…* le copia sul mazzo recuperato (che ha un id nuovo).
- Costo: la sincronizzazione legge tutta la partizione, quindi anche le versioni (pochi KB l'una). Trascurabile per
  2–3 persone; le app vecchie le scaricano e le scartano.

### Legame con PSO e dati futuri

- La revisione si registra sulla versione, non dentro `PSOLink` (che resta com'è, con solo l'ultima revisione: un
  campo nuovo lì verrebbe perso dalle app vecchie). Per le versioni non serve toccare la Lambda `PsoBroker`.
- Le versioni nate prima di questa funzione, e le modifiche fatte solo su PSO e mai lette, non si recuperano.
- I dati scaricati **non** stanno in `Deck` né in `DeckVersion`: cache a parte, per domanda e `releasedThrough`.
- Oggi una versione può solo fornire i parametri di una domanda aggregata (Avatar, carte, periodo in cui è stata in
  uso). Il risultato parla del meta, **non** delle partite fatte con quella versione, e va etichettato così.
- Se PSO aggiungerà dati per mazzo o revisione, i riferimenti salvati permettono di abbinarli.

### Impatto

- **`DeckCore`**: modello, impronta, quando creare, ripristino, unione e piano di sincronizzazione, con test.
- **Mac**: nel mazzo, *Versioni* (elenco, salva, rinomina, elimina, ripristina con annulla, confronta); in
  Confronto si può scegliere una versione come «altra lista»; `PSOViews` registra le revisioni.
- **iPhone**: la stessa schermata dal menu *Altro*; non carica su PSO, mostra solo i riferimenti arrivati dal Mac.
- Il ripristino cambia solo Avatar, Spellbook, Atlas e Collection: Maybeboard, tag, note e nome restano.

### Passi

- [x] 1. `DeckCore`: `DeckVersion`, impronta, regole di creazione (senza doppioni), ripristino; test.
- [x] 2. Salvataggio su disco e `DeckLibrary`: salva, rinomina, elimina, recupero con le versioni; test.
- [x] 3. Sincronizzazione: piano puro e `DeckTable`, spostamento fra partizioni, orologio; test, compreso
  «un'app di oggi ignora le versioni».
- [x] 4. Mac: schermata Versioni e Confronto.
- [x] 5. iPhone: schermata Versioni (`PHONE_*` per provarla).
- [x] 6. PSO (Mac): riferimenti a ogni allineamento e versione prima di *Porta qui*; `createdAt`/`updatedAt`
  opzionali in `PSODeck`; test.
- [ ] 7. Prova a mano su due dispositivi e con un mazzo condiviso; README, AGENTS, CHANGELOG (documenti
  fatti il 23/12/2026; la prova a mano resta all'utente).

### Decisioni (22/12/2026)

- Versioni solo a mano, agli allineamenti con PSO e prima di sostituire la lista; non a ogni modifica.
- Maybeboard fuori dalla versione.
- *Duplica* mazzo non copia la cronologia.
- Nei mazzi condivisi versioni e riferimenti PSO li vedono ed eliminano tutti, come per i mazzi.
- Stampe e foil scelti su PSO non si salvano.
- Analytics aggregate rimandate (sarebbero un'iniziativa a parte).

### Follow-up

- *Da fare* nel README dice «chiave nel Portachiavi» per le analytics PSO: le regole di PSO la vogliono sul server.

---

## Follow-up a sé

Dall'assessment di robustezza (dicembre 2026), voci non fatte (le altre sono nel changelog):
- Campi sconosciuti anche dentro `DeckEntry`; limite alle versioni «nel futuro» già in tabella (oggi si correggono
  solo quelle locali); il Mac non imposta `kSecAttrAccessible`; Portachiavi unico per Mac e iPhone (oggi duplicato).
- Aggiornamento: l'app installata firmata ad hoc non confronta il team (voluto); non c'è un test con un certificato vero.
- Copie di riserva dei mazzi eliminati: non si potano mai (sono dati di recupero, poco spazio); da decidere se
  scadono dopo molti mesi.
- `DeckLibrary.sync`: se `put` rifiuta una versione (in tabella ce n'è una più recente) non resta traccia; il mazzo
  torna al giro dopo, senza perdite.
- CI: le azioni di GitHub non sono fissate a uno SHA; ogni push su `main` pubblica una release, anche per sola
  documentazione.
- Il menu «Sposta in» della galleria (Mac) non esclude l'Avatar come gli altri due: da uniformare a
  `Zone.moveTargets`. Lo stato dei caricamenti PSO (`outdated` in `PSOViews`) è deciso nella view.

Dall'iniziativa *Confronto fra due liste*:
- Applicare le differenze al mazzo: non chiesto finora.

Dall'iniziativa *Contatore di vita e mana (iPhone)*:
- Contatore anche sul Mac (la logica in `DeckCore` lo rende facile).
- Legare il contatore al mazzo (es. totale del mana proposto dall'Atlas): escluso per ora, il contatore è slegato
  dai mazzi per scelta dell'utente.

Dall'iniziativa *Analytics: siti con soglia dal testo e mulligan*:
- Altri siti con soglia dal testo, esclusi per ora: le City di Arthurian Legends (anche i 2 mana invece di 1),
  The Empyrean, Annual Fair, i Bloom (Algae, Autumn, Desert, Twilight), Scoria e Tundra.
- Siti con soglia stampata che a volte non la danno (Caerleon-upon-Usk, Glastonbury Tor, Joyous Garde, Tintagel
  solo in ultima fila; Pristine Paradise; The Colour Out of Space): oggi si contano sempre.
- Altre fonti di soglia oltre ai siti (Avatar, artefatti, Spellbook) e ricerche nell'Atlas.
- Mulligan: la strategia cambia solo i siti che non servono; non prova a cambiare un sito utile per cercarne uno
  migliore (es. due siti singoli per un sito doppio).
- Con il mulligan e una soglia di quattro elementi la tabella impiega fino a ~0,1 s: se cresce, rendere
  incrementale il calcolo per mano iniziale.

## Concluse

- *Contatore usabile da una persona sola: mana, turno unico, colori, schermo acceso (iPhone)*: vedi `CHANGELOG.md`, 0.1.51;
  provato sul telefono.
- *Confronto fra due liste (Mac)*: vedi `CHANGELOG.md`, 0.1.43; poi spostato in una sezione propria (0.1.44) e portato su iPhone (0.1.45).
- *Cartelle dentro gli Avatar*: vedi `CHANGELOG.md`, 0.1.38.
- *Analytics: siti con soglia dal testo e mulligan*: vedi `CHANGELOG.md`, 0.1.27.
- *Contatore di vita e mana (iPhone)*: verificato sul telefono; vedi `CHANGELOG.md`, 0.1.33.
- *Contatore: storico unico in un foglio, nomi «Io» e «Te» (iPhone)*: verificato sul telefono; vedi
  `CHANGELOG.md`, *Non rilasciato*.
