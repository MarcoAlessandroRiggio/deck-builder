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

## Aggiornamenti in tempo reale (Mac, iPhone, web app)

**Stato:** In corso (codice fatto e provato con il server vero su Mac e iPhone; restano alcune prove). **Perché:** chiesto
dall'utente il 01/01/2027: oggi un'app aperta non vede le modifiche fatte altrove finché non ci si torna sopra.

Scelte (piano approvato dall'utente il 01/01/2027): AppSync Events; l'avviso dice solo che cosa è cambiato; niente notifiche push su
iPhone (serve l'account Apple a pagamento). Costo stimato a prezzo pieno: meno di 1 $ al mese (sotto, con il peso vero).

- [x] Infrastruttura (`deck-builder-infra`, ramo `tempo-reale`): Stream, `Notifier`, canali, permessi, CSP, allarme.
- [x] `LiveUpdates.swift` e `CloudSession`, usati da Mac e iPhone, con test.
- [x] Sito (`live.ts`), con test e casi condivisi; provato con `/demo`, che ha un canale finto.
- [x] Deploy dell'infrastruttura (01/01/2027).
- [x] `EventsRealtimeHost` in `web/dev/csp.mjs`, **prima** di pubblicare il sito.
- [x] Sito → Mac con il server vero (01/01/2027): modifica alle 14:44:54, salvata sul Mac alle 14:44:59 con il browser in
  primo piano, subito dopo l'avviso.
- [x] iPhone con il server vero (01/01/2027): si collega e una modifica fatta altrove compare da sola (visto dall'utente).
- [ ] Resto della prova: una modifica fatta dall'iPhone che arriva al Mac, mazzo condiviso, Mac in stop, rete
  assente, collegamento oltre un'ora (le credenziali scadono: se AWS chiude, l'app si ricollega da sola).
- [x] Peso vero della tabella (01/01/2027): 78 KB in tutto, non i 500 KB a sincronizzazione della stima. Costo rivisto a prezzo
  pieno: circa 0,07 $ al mese, circa 0,80 $ nel caso pesante.

### Follow-up

- Unire carta per carta le modifiche fatte insieme allo stesso mazzo: oggi vince la più recente.

---

## Team: condividere con un gruppo, non con tutti (Mac, iPhone, web app)

**Stato:** In corso (codice fatto; manca la prova con due account). **Perché:** chiesto dall'utente il 02/01/2027: oggi *Condividi* mostra il mazzo a tutti gli
utenti abilitati; deve mostrarlo solo ai membri di un team.

Scelta dell'utente (02/01/2027): i team li crea e li cambia **solo il proprietario**. Dallo stesso giorno, sempre
su sua richiesta, stanno in una tabella (`deckbuilder-teams`) e non nella configurazione, e si gestiscono da una **schermata
dell'app Mac** visibile solo a lui. Due ruoli: **Grandmaster** (l'admin) e **Apprendice** (gli altri), scritti in `cdk.json`.

Proposte nel piano presentato all'utente:

- Ogni team ha la sua partizione (`TEAM#<id>`) e una persona può stare in più team. Un mazzo sta in un solo team.
- Tutti i membri possono modificare ed eliminare, come oggi.
- I mazzi già condivisi restano in `SHARED` («Tutti»), dove le app nuove non ne aggiungono altri; si spostano a mano nei team e
  l'area si chiude quando è vuota e tutti hanno aggiornato (le app vecchie la leggono sempre: chiuderla prima le blocca).

Passi:

- [x] Server (`deck-builder-infra`, ramo `team`): tabella dei team, ruoli, `TeamsAdmin`, permessi, elenco dei team con le
  credenziali, avvisi sul canale personale di ogni membro.
- [x] Schermata dei team sul Mac (`TeamsView`), vista con dati inventati; clic e scritture vere da provare dopo il deploy.
- [x] Deploy (02/01/2027) e primo team creato dalla schermata.
- [x] Permessi, con il simulatore di AWS: si leggono e scrivono solo la propria area, `SHARED` e i propri team.
- [x] `DeckCore`: team del mazzo, piano di sincronizzazione di mazzi e versioni, con test e casi condivisi.
- [x] Chi esce da un team: i mazzi spariscono dai suoi dispositivi con una copia di riserva, mai ricaricati. Solo se il server ha
  risposto con l'elenco dei team. L'elenco e i permessi vengono dalla stessa risposta: non serve richiedere le credenziali.
- [x] Mac e iPhone: *Condividi con ▸ team*, nome del team sul mazzo.
- [x] Sito: lo stesso, provato con `/demo` (due utenti, passaggio fra team, uscita).
- [ ] Server: più memoria alle Lambda (`deck-builder-infra`, ramo `memoria-lambda`): pull request e deploy.
- [x] Prova sul Mac con i mazzi veri (02/01/2027): secondo team creato, mazzi passati da «Tutti» a un team e da un team a un altro,
  con le versioni, senza perdite (controllato in tabella).
- [ ] Prova con due account veri, compresi passaggio fra team e uscita da un team. Non riaprire la versione vecchia sugli stessi
  dati: ricaricherebbe i mazzi dei team come personali. Gli altri possono provare solo dopo la release 0.1.110.
- [ ] Spostare i mazzi di `SHARED` nei team; quando è vuota e tutti hanno aggiornato, chiuderla.

---

## Orologio da scacchi nel contatore (iPhone)

**Stato:** In attesa (codice fatto; manca la prova sul telefono). **Perché:** chiesto dall'utente il 30/12/2026, facoltativo.

Scelte dell'utente (30/12/2026), dopo aver provato un prototipo:

- Una fascia per giocatore al posto del nome: toccando quella accesa si passa il turno (niente pulsante dei turni).
- 20 minuti a testa e 10 secondi di incremento, modificabili.
- A tempo scaduto avvisa e si ferma; vita e mana si usano ancora.

Decisioni prese lavorando: si accende dal menu «…» e dalle Impostazioni; da fermo, la fascia toccata decide chi riparte; l'orologio
continua con l'app in background o il contatore chiuso; *Annulla* e storico non lo toccano; spegnerlo lo mette in pausa.

- [x] Logica in `DeckCore` (`ChessClock`), con test; partite salvate da prima ancora leggibili.
- [x] Fascia, pausa e opzioni, viste nel simulatore (iPhone 16, 16 Pro Max e un riquadro grande come un iPhone SE).
- [x] Aspetto e comportamento approvati dall'utente sugli screenshot (30/12/2026).
- [ ] Prova sul telefono: tocchi durante una partita e vibrazione.

### Follow-up

- Un suono, o una notifica, se il tempo finisce con l'app in background: non chiesto.

---

## Follow-up a sé

Dall'assessment di robustezza (dicembre 2026), voci non fatte (le altre sono nel changelog):
- Limite alle versioni «nel futuro» già in tabella (oggi si correggono
  solo quelle locali); il Mac non imposta `kSecAttrAccessible`; Portachiavi unico per Mac e iPhone (oggi duplicato).
- Aggiornamento: l'app installata firmata ad hoc non confronta il team (voluto); non c'è un test con un certificato vero.
- Copie di riserva dei mazzi eliminati: non si potano mai (sono dati di recupero, poco spazio); da decidere se
  scadono dopo molti mesi.
- `DeckLibrary.sync`: se `put` rifiuta una versione (in tabella ce n'è una più recente) non resta traccia; il mazzo
  torna al giro dopo, senza perdite.
- Il menu «Sposta in» della galleria (Mac) non esclude l'Avatar come gli altri due: da uniformare a
  `Zone.moveTargets`. Lo stato dei caricamenti PSO (`outdated` in `PSOViews`) è deciso nella view.

Dall'iniziativa *Pronto per l'uso quotidiano del gruppo*:
- Provare una volta, con calma, il ripristino della tabella su AWS (README di `deck-builder-infra`): finora solo dati finti.

Dall'iniziativa *Confronto fra due liste*:
- Applicare le differenze al mazzo: non chiesto finora.

Dall'iniziativa *Ricerca carte con i prezzi (iPhone)*:
- Una sigla di set nuova va aggiunta a `TrollsOfTheRealm.marks` e un'espansione nuova a `Cardmarket.expansions`, altrimenti le
  sue carte risultano senza inserzioni o in «Altro set».
- Aprire i prezzi anche dal dettaglio di una carta nel mazzo.

Dall'iniziativa *Web app per chi non ha un Mac*, da decidere se servirà:
- Link di Curiosa sul sito: servirebbe una nostra Lambda, cioè un accesso automatico oltre il limite concordato. Per ora solo
  lista incollata.
- *Esci* cancella la copia locale e le copie di riserva, avvisando se qualcosa non è sincronizzato: è la proposta iniziale,
  mai confermata.
- Finché PSO non approva l'app per tutti, si collega solo l'account di chi l'ha registrata; per gli altri c'è il caricamento manuale.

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

---

## Mano di prova: aspetto nuovo, mulligan, cimitero ed esilio (Mac e web app)

**Stato:** In attesa (fatta e controllata a occhio con mazzi di prova; manca la prova dell'utente). **Perché:** la schermata non piaceva:
siti coricati (sito) o sparsi fra gli incantesimi (Mac), carte in ordine sparso, comandi lontani, nessun mulligan.

Scelte dell'utente (30/12/2026): aspetto approvato sulle immagini di prova; solo Mac e sito, non iPhone; con il mulligan.

- [x] Regole (`SampleHand`) e misure (`HandLayout`) in `DeckCore`, con test e casi condivisi (`hands`, `handSides`).
- [x] Schermata Mac (`SampleHandView`) e del sito (`sample-hand.ts`).
- [x] Cimitero ed esilio, con le carte da trascinare (chiesto dall'utente il 30/12/2026). Spostare una carta chiude il mulligan.
- [ ] Prova a mano dell'utente, in particolare il trascinamento sul Mac (sul sito è provato nel browser).

---

## Concluse

- *Web app per chi non ha un Mac*: vedi `CHANGELOG.md`, da 0.1.73 a 0.1.81; provata (conferma del proprietario, 30/12/2026).
- *Versioni del mazzo (Mac e iPhone)*: vedi `CHANGELOG.md`, 0.1.67. Provate il 30/12/2026 nell'app iPhone sul simulatore: salva,
  confronta, ripristina, elimina. Sul Mac la schermata non è stata provata a mano.
- *Ricerca carte con i prezzi (iPhone)*: vedi `CHANGELOG.md`, 0.1.61. CardNexus tolto dal piano dal proprietario (30/12/2026).
- *Partite dai registri di PSO (Mac)*: tolta dal piano dal proprietario (30/12/2026). Il codice è nel commit `f0622a3`; le partite
  già salvate restano dove sono (`deck-games/`, in tabella `sk = <mazzo>#r#<partita>`), l'app non le legge e non le cancella.
- *Pronto per l'uso quotidiano del gruppo*: vedi `CHANGELOG.md`, da 0.1.81 a 0.1.87; provata su Mac e iPhone il 30/12/2026
  (aggiornamento automatico, accesso con Discord, esportazione e ripristino), allarme sulle Lambda attivo.
- *Composizione dell'Atlas in Analytics (Mac e web app)*: vedi `CHANGELOG.md`, 0.1.100. L'utente ha scelto i siti per
  elemento e il confronto con lo Spellbook, senza copie, rarità e Genesis; su iPhone no.
- *Indice di Merlino in Analytics (Mac)*: vedi `CHANGELOG.md`, 0.1.68.
- *Contatore usabile da una persona sola: mana, turno unico, colori, schermo acceso (iPhone)*: vedi `CHANGELOG.md`, 0.1.51;
  provato sul telefono.
- *Confronto fra due liste (Mac)*: vedi `CHANGELOG.md`, 0.1.43; poi spostato in una sezione propria (0.1.44) e portato su iPhone (0.1.45).
- *Cartelle dentro gli Avatar*: vedi `CHANGELOG.md`, 0.1.38.
- *Analytics: siti con soglia dal testo e mulligan*: vedi `CHANGELOG.md`, 0.1.27.
- *Contatore di vita e mana (iPhone)*: verificato sul telefono; vedi `CHANGELOG.md`, 0.1.33.
- *Contatore: storico unico in un foglio, nomi «Io» e «Te» (iPhone)*: verificato sul telefono; vedi
  `CHANGELOG.md`, 0.1.37.
