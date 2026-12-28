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

**Stato:** In corso (infrastruttura in linea e sola lettura scritta il 28/12/2026, da provare con un accesso vero). **Perché:** c'è un possibile
utente Windows. Un sito vale anche per Linux e Android, senza installer, firma né aggiornamenti da distribuire.

### Verifiche (28/12/2026, richieste con un'origine di prova, senza accedere)

| Servizio | Dal browser | Cosa serve |
| --- | --- | --- |
| Discord, scambio e rinnovo del token | sì: accetta qualunque origine | registrare il redirect `https` del sito nell'applicazione Discord |
| Lambda `Broker` (credenziali temporanee) | **no**: risponde 405 alla richiesta preliminare, senza intestazioni CORS | passare dal sito: CloudFront inoltra `/broker` alla Lambda, stesso indirizzo e quindi niente CORS |
| DynamoDB | sì: accetta le intestazioni della firma SigV4 | niente |
| API delle carte | sì | niente; 222 kB compressi (1,7 MB), ma `no-store`: la copia locale va tenuta dal sito |
| Immagini (`raw.githubusercontent.com`) | sì | niente |

Non provato: un accesso completo da una pagina web (serve prima il redirect) e una lettura firmata dal browser.

### Progetto

- Sito statico in TypeScript, che parla direttamente con Discord, `Broker` e DynamoDB come le app: nessun server nuovo.
  Ospitato con S3 e CloudFront da `deck-builder-infra`; la Lambda si chiama con `/broker`, così la sua configurazione
  (usata da Mac e iPhone) non cambia.
- Stile e struttura: quelli della bozza approvata dall'utente il 28/12/2026 (grigi neutri, un accento indaco, carattere
  di sistema, tre colonne; una sola nelle finestre strette; tema secondo il sistema).
- Prima versione: accesso, elenco dei mazzi, ricerca, modifica con i limiti di copie e annulla, import/export testuale.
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
- [ ] 2. Redirect del sito (`SiteUrl`, con la `/` finale) nell'applicazione Discord (utente).
- [x] 3. Accesso e lettura dei mazzi, in sola lettura (`web/`), con test e prova della schermata su mazzi inventati.
- [x] 3a. CI del sito (`web.yml`): test, poi caricamento da `main` con un ruolo OIDC, senza chiavi AWS su GitHub.
- [x] 3b. Deploy del ruolo e secret `SITE_ROLE_ARN`, `SITE_BUCKET`, `SITE_URL`; primo push.
- [ ] 3c. Provare un accesso vero dal browser.
- [ ] 4. File JSON di prova condivisi; formato, limiti e sincronizzazione in TypeScript.
- [ ] 5. Modifica, ricerca, annulla, import/export; prova su una partizione di prova prima dei mazzi veri.
- [ ] 6. Prova su Windows (Edge, Chrome, Firefox), README, AGENTS, CHANGELOG.

### Domande aperte

- L'utente Windows deve modificare i mazzi o gli basta consultarli? Ipotesi: modificarli.
- Gli serve offline? Ipotesi: no.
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
- CI: le azioni di `ci.yml` non sono fissate a uno SHA (quelle di `web.yml` sì).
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
