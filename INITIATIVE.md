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

## Pronto per l'uso quotidiano del gruppo

**Stato:** In corso (dal 29/12/2026). **Perché:** dall'assessment del 29/12/2026: il progetto regge per il gruppo privato,
restano alcuni punti che possono fermare aggiornamenti o sincronizzazione senza che nessuno se ne accorga.

- [x] 1. Aggiornamenti Mac senza token GitHub (il repository è pubblico), con un avviso se la ricerca fallisce da giorni.
- [x] 2. Un mazzo rifiutato dalla tabella non ferma più la sincronizzazione degli altri (app e sito).
- [x] 3. Azioni di `ci.yml` fissate a un commit, come in `web.yml`.
- [x] 4. Impostazioni di GitHub: `main` solo da pull request con i test obbligatori, ricerca dei segreti.
- [x] 5. Campi sconosciuti conservati anche dentro `DeckEntry` (app e sito).
- [x] 6. Log locali esportabili dalle app e un allarme sugli errori delle Lambda (scritto: vale dopo il deploy qui sotto).
- [ ] Deploy dell'allarme in `deck-builder-infra`, con `AlertEmail`, e conferma della mail di AWS (li fa il proprietario).
- [x] 7. Accesso e cambio utente di Mac e iPhone in `DeckCore`, con i test.
- [x] 8a. Esportazione e ripristino di tutti i mazzi; procedura di ripristino della tabella (README di `deck-builder-infra`);
  `aws-cdk-lib` aggiornato.
- [x] 8b. Icona di Mac e iPhone: tre carte con i quattro elementi, scelta dal proprietario il 29/12/2026.
- [x] Prova a mano: accedere, scollegarsi e rientrare con Discord dopo il passo 7, sul Mac.
- [ ] La stessa prova su iPhone.
- [ ] Prova a mano: *Esporta tutti i mazzi…* e *Ripristina da un archivio…* sul Mac (su iPhone provati nel simulatore).
- [ ] Prova a mano: il ripristino della tabella su AWS, una volta, prima che serva.
- [ ] Prova a mano: un aggiornamento vero del Mac senza token, da una release alla successiva.

Decisioni (29/12/2026): si isolano solo i rifiuti che riguardano un elemento (`ValidationException`, 413); rete, accesso e
troppe richieste fermano ancora tutto. Se il mazzo è rifiutato si saltano anche i suoi segnaposto e le sue versioni.
I campi sconosciuti di una carta la seguono solo quando si spostano tutte le copie: di una parte non si sa se valgano.
Il registro non parte mai da solo: lo esporta la persona. L'allarme conta le risposte 5xx (3 in un'ora), non `Errors`, perché le
Lambda rispondono 502 anche ai guasti che gestiscono; PSO e i prezzi non scrivono nel registro, l'errore si vede a schermo.

Il ripristino aggiunge soltanto: ogni mazzo entra come personale con un'identità nuova, perché con la sua la sincronizzazione
potrebbe eliminarlo di nuovo. Per lo stesso motivo non si ricopiano elementi vecchi nella tabella: se ne ricava un archivio.

Il proprietario ha scelto le pull request (29/12/2026), non un'approvazione prima della release. Nessuna approvazione
richiesta: chi apre una pull request non può approvare la propria.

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

## Versioni del mazzo (Mac e iPhone)

**Stato:** In attesa (pubblicate; manca la prova a mano). **Perché:** tenere traccia delle modifiche, confrontare due versioni, tornare indietro.

Scelte del proprietario (27/12/2026), dopo aver tolto la prima versione (commit `e23a1ec`, `c4411b5`, `126d4f2`):

- Salvate **a mano**, senza numeri, nomi e note. Sincronizzate come i mazzi. Con ripristino.
- Stesso formato di prima: le versioni già salvate ricompaiono.
- Niente legame con PSO.

- [x] Modello, salvataggio e sincronizzazione, con test.
- [x] Schermate *Versioni* (Mac e iPhone) e confronto fra due versioni.
- [ ] Prova a mano.

---

## Partite dai registri di PSO (Mac)

**Stato:** In attesa (tolta dall'app il 27/12/2026, si reintrodurrà quando servirà). **Perché:** raccogliere le
partite raggruppate per mazzo.

- Il codice (lettura del registro, salvataggio, sincronizzazione, schermata *Partite*, test) è nel commit `f0622a3`.
- Le partite già salvate restano dove sono (`deck-games/`, in tabella `sk = <mazzo>#r#<partita>`): l'app non le
  legge e non le cancella.
- PSO non dà via API le partite del giocatore e la pagina del replay richiede l'accesso: si importa il registro che
  la persona scarica o copia. L'app non legge il sito.

### Domande aperte

- Le partite di un mazzo condiviso le vedono tutti: va bene? (Era fatto così.)
- Conservare anche il registro intero? Proposta: sul Mac accanto alla partita, oppure S3.

---

## Web app per chi non ha un Mac

**Stato:** In corso (dal 28/12/2026 il sito è online e gestisce i mazzi; tappe da A a G fatte e pubblicate; H pubblicata; utente Windows abilitato, manca la sua prova). **Perché:** c'è un possibile
utente Windows. Un sito vale anche per Linux e Android, senza installer, firma né aggiornamenti da distribuire.

### Verifiche (28/12/2026, richieste con un'origine di prova, senza accedere)

| Servizio | Dal browser | Cosa serve |
| --- | --- | --- |
| Discord, scambio e rinnovo del token | sì: accetta qualunque origine | registrare il redirect `https` del sito nell'applicazione Discord |
| Lambda `Broker` (credenziali temporanee) | **no**: risponde 405 alla richiesta preliminare, senza intestazioni CORS | passare dal sito: CloudFront inoltra `/broker` alla Lambda, stesso indirizzo e quindi niente CORS |
| DynamoDB | sì: accetta le intestazioni della firma SigV4 | niente |
| API delle carte | sì | niente; 222 kB compressi (1,7 MB), ma `no-store`: la copia locale va tenuta dal sito |
| Immagini (`raw.githubusercontent.com`) | sì | niente |

Accesso completo e lettura firmata dal browser: provati sul sito vero il 28/12/2026.

### Progetto

- Sito statico in TypeScript, che parla direttamente con Discord, `Broker` e DynamoDB come le app: nessun server nuovo.
  Ospitato con S3 e CloudFront da `deck-builder-infra`; la Lambda si chiama con `/broker`, così la sua configurazione
  (usata da Mac e iPhone) non cambia.
- Stile e struttura: quelli della bozza approvata dall'utente il 28/12/2026 (grigi neutri, un accento indaco, carattere
  di sistema, tre colonne; una sola nelle finestre strette; tema secondo il sistema).
- Obiettivo (chiesto dall'utente il 28/12/2026): le stesse funzioni dell'app Mac. Vedi *Piano di adeguamento*.
- Le regole duplicate (formato dei mazzi, campi sconosciuti, limiti, sincronizzazione) si provano sugli stessi file
  JSON in Swift e in TypeScript: è il rischio principale, un errore può rovinare mazzi veri.
- Sessione: il token Discord sta nella memoria del browser, meno protetta del Portachiavi. Quindi nessuno script di
  terzi e una CSP stretta; le credenziali AWS restano solo in memoria. Il token di rinnovo si usa una volta sola: con
  più schede aperte il rinnovo va fatto da una alla volta (Web Locks).
- Accesso solo per gli account Discord in elenco; niente promozione del sito (vedi il vincolo sulle immagini).

### Passi

- [x] 0. Verifiche tecniche e bozza grafica.
- [x] 1. `deck-builder-infra`: S3, CloudFront con CSP e `/broker`, con i test.
- [x] 1a. Deploy fatto; `/broker` inoltra `Authorization` (con un token finto risponde Discord, non «manca il token»).
- [x] 2. Redirect del sito (`SiteUrl`, con la `/` finale) nell'applicazione Discord (utente).
- [x] 3. Accesso e lettura dei mazzi, in sola lettura (`web/`), con test e prova della schermata su mazzi inventati.
- [x] 3a. CI del sito (`web.yml`): test, poi caricamento da `main` con un ruolo OIDC, senza chiavi AWS su GitHub.
- [x] 3b. Deploy del ruolo e secret `SITE_ROLE_ARN`, `SITE_BUCKET`, `SITE_URL`; primo push.
- [x] 3c. Accesso vero provato dall'utente il 28/12/2026: i mazzi si vedono.
- [ ] 4. Piano di adeguamento all'app Mac, qui sotto (tappe A–H).

### Piano di adeguamento all'app Mac

Scritto il 28/12/2026 leggendo menu, schermate e `DeckCore`. **L'utente Windows si abilita solo dopo**: il suo ID Discord non
va aggiunto a `discordUsers` finché il proprietario non lo dice.

| Funzione del Mac | Sul sito oggi | Tappa |
| --- | --- | --- |
| Mazzi per Avatar e cartelle, elenco, immagini, anteprima, controlli, note in lettura | c'è | – |
| Salvataggio locale, sincronizzazione, copie di riserva, *Recupera mazzo* | manca | A, B |
| Nuovo, rinomina, duplica, condividi, elimina, cartelle, note, annulla e ripeti | manca | B |
| Ricerca con filtri, aggiunta, copie con i limiti, sposta, rimuovi, copia e importa lista | manca | C |
| Raggruppamenti (sei), tag, selezione multipla, trascinamento, anteprima bloccata, link alle FAQ, tre colonne | c'è | D |
| Versioni e Confronto (mazzo, lista incollata, versioni, Analytics affiancate) | c'è, Analytics con F | E |
| Analytics (curva, elementi, soglie, Merlino, corti) e mano di prova | manca | F |
| Play Sorcery Online: account, carica, aggiorna, porta qui, importa; caricamento manuale con etichette | c'è | G |
| Uso senza connessione | c'è | H |

**Non si portano**, perché sul web non hanno senso: aggiornamento automatico e token GitHub (il sito è sempre l'ultimo;
serve solo un avviso alle schede rimaste aperte su una versione vecchia) e cartella locale delle immagini. Prezzi e
contatore di vita sono solo su iPhone: fuori dal piano.

**Decisioni tecniche**

- *Prima in locale*: libreria in IndexedDB con lo stesso piano di sincronizzazione delle app (`DeckLibrary`, `SyncPlan`),
  non scritture dirette in tabella. Chiudere la scheda non perde modifiche, e la tappa H non impone di rifare tutto.
- *Swift è il riferimento*: i casi di prova in JSON, con i risultati attesi prodotti da `DeckCore`, stanno in
  `Tests/Shared` e li leggono entrambi i test; `web.yml` parte anche quando cambiano. Scartato `DeckCore` in
  WebAssembly: eviterebbe i doppioni, ma usa `CryptoKit`, `Observation` e molta Foundation.
- *Niente si perde*: tag, `published`, `pso` e campi sconosciuti di primo livello si conservano (tappa A). Dentro le voci no,
  come nelle app (vedi *Follow-up a sé*).
- *Trappole del formato*: date in secondi dal 2001 e `ver` in millisecondi dal 1970; id in **maiuscolo**
  (`crypto.randomUUID` li dà minuscoli e sarebbero un altro elemento); impronte FNV-1a a 64 bit (`BigInt`); ordinamenti di
  Swift e JavaScript diversi sui caratteri non ASCII.
- *Più schede*: una sola sincronizza alla volta (Web Locks), le altre si aggiornano con `BroadcastChannel`.
- *Scorciatoie*: il browser riserva Ctrl+N, Ctrl+Maiusc+I e altre. Restano Ctrl+Z e Ctrl+F; il resto sta nei pulsanti e nei menu.
- *Accessibilità*: tutto ciò che si trascina si fa anche da menu e tastiera.

**Tappe** (ognuna si pubblica da sola; in ordine, salvo E, F e G che non dipendono fra loro)

- [x] **A. Fondamenta dei dati.** (28/12/2026) Casi condivisi; formato completo di mazzi e versioni; limiti, spostamenti e `restoring`;
      piano di sincronizzazione, scrittura condizionata, `healClock`, segnaposto delle eliminazioni, cambio di utente.
      *Fatta quando*: gli stessi casi passano in Swift e TypeScript e un mazzo letto e riscritto non perde campi. Il sito resta in sola lettura.
- [x] **B. Gestione dei mazzi.** (28/12/2026) IndexedDB, stato della sincronizzazione, copie di riserva e recupero; nuovo, rinomina, duplica,
      note, cartelle, condividi, elimina, annulla e ripeti. *Fatta quando*: su un mazzo di prova le modifiche vanno e tornano fra
      sito, Mac e iPhone, compresi un conflitto e un'eliminazione. Prima scrittura vera: solo con l'ok del proprietario.
      Codice scritto il 28/12/2026 e provato su una tabella finta (due dispositivi, due schede, rete che cade, cambio di utente).
      - [x] Pubblicazione, con l'ok del proprietario (28/12/2026, release 0.1.73).
      - [x] Prima scrittura vera: il proprietario ha provato un mazzo di prova fra sito, Mac e iPhone, e funziona (28/12/2026).
- [x] **C. Carte e liste.** (28/12/2026) Ricerca con tutti i filtri e mazzo a lato, copie, sposta, rimuovi, copia lista, importa testo.
      *Fatta quando*: si costruisce un mazzo da zero e la lista esportata è identica a quella del Mac.
      Ricerca e liste confrontate con `DeckCore` anche sul catalogo vero (1169 carte): nessuna differenza.
      - [x] Pubblicazione, con l'ok del proprietario (28/12/2026); provata da lui sul sito vero: funziona.
      - [x] Correzione dell'orologio nelle app: la corsa 74 è fallita (nessun runner da GitHub), è uscita con la 0.1.75 (28/12/2026).
- [x] **D. Organizzazione.** (28/12/2026) Gruppi e cartelle che si chiudono, sei raggruppamenti, tag, selezione multipla, menu contestuali, trascinamento fra zone, tag e
      cartelle, tre colonne ridimensionabili, anteprima bloccabile. *Fatta quando*: la prova a mano del trascinamento riesce.
      Codice scritto il 28/12/2026. Raggruppamenti confrontati con `DeckCore` anche sul catalogo vero (1169 carte): nessuna
      differenza. Provata nel browser su mazzi inventati; il trascinamento solo con eventi simulati.
      Differenza voluta dal Mac: lo Spellbook non prosegue nella seconda colonna, la pagina scorre.
      - [x] Pubblicazione, con l'ok del proprietario (28/12/2026, release 0.1.75).
      - [x] Provata dal proprietario sul sito vero, trascinamento compreso: funziona (28/12/2026).
- [x] **E. Versioni e Confronto.** (28/12/2026) Salva, ripristina, elimina, sincronizza; differenze zona per zona. L'Analytics affiancata arriva con F.
      Codice scritto il 28/12/2026 e provato nel browser su mazzi inventati; confronti e versioni rispondono come `DeckCore`
      sui casi condivisi. Il ripristino salva la lista di prima nella stessa scrittura, così non può restare a metà.
      - [x] Pubblicazione, con l'ok del proprietario (28/12/2026, release 0.1.76).
      - [x] Provata dal proprietario sul sito vero, versioni fra dispositivi comprese: funziona (28/12/2026).
- [x] **F. Analytics e mano di prova.** (28/12/2026) Statistiche, probabilità di soglia (in un Web Worker, con grafici propri), Merlino, corti,
      mano di prova. *Fatta quando*: i numeri coincidono con quelli di `DeckCore` sui casi condivisi.
      Codice scritto il 28/12/2026: i numeri coincidono sui casi condivisi e su 30 mazzi a caso di carte vere (10430 valori).
      Provata nel browser su mazzi inventati. I grafici sono fatti di HTML e CSS, non SVG: i testi restano leggibili a ogni larghezza.
      Differenze volute dal Mac: colori dei tipi scelti per chi non distingue bene i colori, curva anche come tabella, stessa
      scala per le due curve del Confronto, «<0,1%» nella tabella al posto dei valori minuscoli.
      - [x] Pubblicazione, con l'ok del proprietario (28/12/2026, release 0.1.77).
      - [x] Provata dal proprietario sul sito vero: funziona, ma l'aspetto si può migliorare (28/12/2026).
      - [x] Aspetto di Analytics, barra laterale e scelte rivisto, approvato e pubblicato (28/12/2026).
- [x] **G. Play Sorcery Online.** (28/12/2026) Prima il caricamento manuale con etichette. Poi l'infrastruttura: percorso `/pso/*` su
      CloudFront verso `PsoBroker` e ritorno al sito dopo l'autorizzazione (oggi rimanda sempre a `deckbuilder-pso:`), senza cambiare
      il comportamento per il Mac né il redirect registrato su PSO; l'indirizzo del sito è un valore fisso in configurazione,
      mai preso dalla richiesta. Serve un deploy.
      Codice scritto il 28/12/2026. Corpo inviato, stati e *Porta qui* rispondono come `DeckCore` sui casi condivisi; nel browser
      provato con una PSO finta (`/demo`): conflitti, mazzo sparito, collegamento scaduto, due account. Con PSO vera non ancora.
      La Lambda ricorda nello `STATE` se il collegamento è cominciato dal sito, e solo allora rimanda al sito.
      - [x] Caricamento manuale con etichette, che sul sito stanno nella stessa finestra (sul Mac in Impostazioni).
      - [x] Account, caricamento, aggiornamento, *Porta qui*, *Collega a…*, importazione.
      - [x] `deck-builder-infra`: `/pso/*`, `siteUrl` in `cdk.json`, ritorno al sito; test.
      - [x] Deploy dell'infrastruttura (28/12/2026): `/pso` inoltra `Authorization` anche nelle GET (con un token finto risponde
            Discord, non «manca il token»); il ritorno al Mac è quello di prima.
      - [x] Collegamento di un account PSO dal Mac dopo il deploy: provato dal proprietario (28/12/2026).
      - [x] Pubblicazione del sito, con l'ok del proprietario (28/12/2026, release 0.1.78).
      - [x] Provata dal proprietario sul sito vero, con il suo account PSO: funziona (28/12/2026).
- [ ] **H. Senza connessione e rifinitura.** Service worker per pagina e catalogo (le immagini solo se già viste), avviso di nuova versione,
      richiesta di memoria permanente al browser. Prova su Windows con Edge, Chrome e Firefox; README, AGENTS, CHANGELOG.
      Codice scritto il 28/12/2026 e provato in locale a server spento: riapertura, modifica, statistiche, versione nuova.
      Decisioni: una sola versione alla volta, controllata con le impronte dei file; quella nuova si applica solo con *Aggiorna*
      (o chiudendo tutte le schede); il catalogo resta in `cards-cache.ts`; con *Esci* restano catalogo e immagini, che non sono personali.
      - [x] Deploy dell'infrastruttura (28/12/2026), **prima** del sito: la CSP lascia scaricare le immagini al service worker. Senza, con
            il sito nuovo le immagini non si vedrebbero più.
      - [x] Pubblicazione del sito, con l'ok del proprietario (28/12/2026).
      - [x] Provata dal proprietario sul sito vero, senza rete e al ritorno della rete: funziona (28/12/2026).
      - [ ] Prova su Windows con Edge, Chrome e Firefox (serve chi ha Windows).
- [x] **Abilitazione dell'utente Windows**: decisa dal proprietario e fatta il 28/12/2026 (deploy compreso). Primo accesso da confermare.

**Rischi**

- Una scrittura sbagliata si propaga a Mac e iPhone. Difese: tappa A senza scritture, copie di riserva prima di ogni
  sostituzione, recupero a un istante preciso già attivo sulla tabella.
- Il ruolo del sito non può scrivere su `USER#integration-test`: le prove automatiche usano una tabella finta, quella vera si
  fa su un mazzo di prova nello spazio del proprietario.
- Chi viene abilitato vede, modifica ed elimina i mazzi **condivisi** di tutti, come sulle app.
- Il browser può cancellare i dati locali: ciò che non è ancora sincronizzato andrebbe perso, quindi lo stato va mostrato sempre.
- I casi condivisi stanno fuori da `web/`: il push che li contiene pubblica anche una release delle app.

### Domande aperte

- **Link di Curiosa.** Sul Mac legge la pagina il computer della persona; da un sito il browser di norma non può e servirebbe
  una nostra Lambda, cioè un accesso automatico dal server, oltre il limite concordato. Proposta: sul sito solo lista incollata.
- **PSO.** Finché PSO non approva l'app per tutti, si collega solo l'account di chi l'ha registrata: l'utente Windows avrebbe
  solo il caricamento manuale. L'approvazione è arrivata? Da questo dipende se la seconda parte di G serve subito.
- **Uscita.** Sul Mac i mazzi restano dopo *Scollega*. Sul sito, per ora secondo la proposta, *Esci* cancella la copia locale e le
  copie di riserva, avvisando se qualcosa non è ancora sincronizzato (il computer può essere condiviso): da confermare.
- Indirizzo: quello di CloudFront (gratis) o un dominio proprio? Proposta: CloudFront.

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

- *Indice di Merlino in Analytics (Mac)*: vedi `CHANGELOG.md`, 0.1.68.
- *Contatore usabile da una persona sola: mana, turno unico, colori, schermo acceso (iPhone)*: vedi `CHANGELOG.md`, 0.1.51;
  provato sul telefono.
- *Confronto fra due liste (Mac)*: vedi `CHANGELOG.md`, 0.1.43; poi spostato in una sezione propria (0.1.44) e portato su iPhone (0.1.45).
- *Cartelle dentro gli Avatar*: vedi `CHANGELOG.md`, 0.1.38.
- *Analytics: siti con soglia dal testo e mulligan*: vedi `CHANGELOG.md`, 0.1.27.
- *Contatore di vita e mana (iPhone)*: verificato sul telefono; vedi `CHANGELOG.md`, 0.1.33.
- *Contatore: storico unico in un foglio, nomi «Io» e «Te» (iPhone)*: verificato sul telefono; vedi
  `CHANGELOG.md`, *Non rilasciato*.
