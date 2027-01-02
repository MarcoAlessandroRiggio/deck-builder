# Istruzioni per chi lavora sul repository

Deck builder per **Sorcery: Contested Realm**: app macOS (`Sources/DeckBuilder`) e app iPhone (`iPhone/`) in
Swift 6 / SwiftUI, con la logica condivisa in `DeckCore`. L'interfaccia e i testi sono in
italiano, così come commenti e messaggi di commit: scrivi in italiano. Per l'uso dell'app vedi `README.md`.

## Comandi

Serve Xcode con la toolchain completa: senza `DEVELOPER_DIR` `swift` può usare i Command Line Tools e fallire.

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift build                 # compila (basta per controllare gli errori)
swift test                  # tutti i test (Swift Testing, non XCTest); il README usa `xcrun swift test`, è equivalente
xcodebuild -scheme DeckCoreTests -destination 'id=<UDID del simulatore>' test
                            # gli stessi test di DeckCore sul simulatore iPhone (scheme in .swiftpm/xcode/xcshareddata);
                            # gli UDID: `xcrun simctl list devices available` (i nomi possono ripetersi: usa l'id)
./build-app.sh              # crea build/DeckBuilder.app (firma: vedi sotto, *Firma*)
./icon/make-icons.sh        # rifà le icone di Mac e iPhone da icon/icona.swift, solo se cambia il disegno (i risultati sono nel repository)
./make-dmg.sh               # dopo build-app.sh: crea build/DeckBuilder.dmg
```

- `BUILD_NUMBER` (variabile d'ambiente di `build-app.sh`) diventa `CFBundleVersion`; la versione breve è
  `0.1.$BUILD_NUMBER`. La CI passa il numero della corsa. **0 = compilazione locale**: non cerca aggiornamenti da sola.
- `make-dmg.sh` riprova fino a 4 volte alternando `diskutil` e `hdiutil`: la creazione del DMG su macOS è instabile.
- Per provare l'app senza toccare i mazzi veri: `open -n --env DECKBUILDER_DATA=/cartella/prova build/DeckBuilder.app`.
  Questa istanza ha la sincronizzazione cloud disattivata, ma **condivide le preferenze** (`UserDefaults`,
  dominio `local.deckbuilder`): azzera le chiavi che provi (es. `defaults delete local.deckbuilder collectionSplit`).
  `open` può fallire con -600 subito dopo un `pkill`: riprova.

## Ambiente da zero (nuovo Mac)

Per chi deve far funzionare tutto su un altro computer (per esempio un secondo sviluppatore). Distingui ciò che
puoi fare tu da ciò che solo la persona può fare: **non inserire mai password, chiavi o token al suo posto** e
non metterli in file, log o commit.

**Solo la persona può**: installare Xcode dall'App Store e accettare la licenza; eseguire
`sudo xcode-select -s /Applications/Xcode.app/Contents/Developer` (serve la password); accedere con il suo Apple ID
in Xcode (Settings ▸ Accounts); collegare l'iPhone, autorizzare il computer e attivare la *Modalità sviluppatore*
(Impostazioni ▸ Privacy e sicurezza: compare solo dopo che Xcode ha visto il telefono) e poi fidarsi del profilo
(Impostazioni ▸ Generali ▸ VPN e gestione dispositivo); consentire le notifiche; avere il suo account Discord abilitato
(il proprietario aggiunge il suo ID a `discordUsers` in `deck-builder-infra` e fa il deploy).

**Passi, con come verificarli**

1. *Strumenti*: macOS 15+, Apple Silicon, Xcode 27.x (il progetto è provato con 27.2).
   `xcode-select -p` deve stampare `/Applications/Xcode.app/Contents/Developer`; se stampa Command Line Tools,
   chiedi alla persona di eseguire il comando `sudo xcode-select -s` qui sopra. Negli esempi usa comunque
   `export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`.
2. *Codice*: il repository è **pubblico** (per scelta: niente segreti né dati personali nei commit);
   `deck-builder-infra` è privato. `gh repo clone MarcoAlessandroRiggio/deck-builder`. Poi `swift build && swift test`: **tutti i test devono passare** (nessuna
   chiave o rete necessarie).
3. *App Mac*: `./build-app.sh` poi `open build/DeckBuilder.app`, oppure installa il DMG dalle Releases (README ▸ Installare
   dalla CI). In Impostazioni (⌘,) la persona preme *Accedi con Discord* (sincronizzazione). Le immagini si scaricano da sole: nessuna cartella da preparare.
4. *App iPhone* (serve un iPhone con iOS 18, collegato con il cavo la prima volta):
   - team: dopo l'accesso in Xcode, `defaults read com.apple.dt.Xcode IDEProvisioningTeamByIdentifier | grep -E
     "teamID|teamName"` (se non esce niente, la persona controlla in Xcode ▸ Settings ▸ Accounts);
   - `iPhone/Config/Local.xcconfig` (ignorato da git; parti da `Local.xcconfig.example`) con `DEVELOPMENT_TEAM` e un
     `BUNDLE_ID_PREFIX` **diverso da quello degli altri** (con l'account gratuito il bundle id deve essere unico, es.
     `it.<nome>`: l'app diventa `<prefisso>.deckbuilder`);
   - telefono visibile: `xcrun devicectl list devices | grep -v simulated` deve mostrare una riga `physical`;
   - installazione: `FORCE=1 ./iPhone/scripts/reinstall.sh` (compila, firma, installa; poi controlla
     `~/Library/Logs/DeckBuilderPhone/reinstall.log`). Alla prima apertura la persona si fida del profilo sul telefono;
   - nelle Impostazioni dell'app iPhone la persona preme *Accedi con Discord*.
5. *Rinnovo automatico* (l'app scade dopo 7 giorni con l'account gratuito): in Xcode ▸ Window ▸ Devices and Simulators
   spunta *Connect via network* per il telefono; poi `./iPhone/scripts/install-agent.sh`; `TEST_NOTIFY=1
   ./iPhone/scripts/reinstall.sh` manda una notifica di prova (la persona la autorizza, meglio con stile *Avvisi*, e
   prova il pulsante *Riprova*). Verifica: `launchctl print gui/$(id -u)/<prefisso>.deckbuilder.reinstall`.
6. *Controllo finale*: l'app Mac si apre e mostra i mazzi dopo il collegamento; l'app iPhone elenca gli stessi mazzi
   dopo la sincronizzazione; una modifica su un dispositivo arriva sull'altro.

**Problemi tipici**
- `devicectl` mostra il telefono `unavailable` o lo script dice «non raggiungibile»: il Mac non lo trova in Wi-Fi.
  Un iPhone a riposo risulta `disconnected` e va bene (si riapre da solo); invece non c'è risposta se è bloccato con lo
  schermo spento, se Mac e telefono sono su reti o fasce diverse, o se il router isola i dispositivi Wi-Fi (rete
  ospite, ripetitore). Dal Mac non risponde al ping e non compaiono i servizi mDNS `_remotepairing`. Rimedi: sbloccare e
  tenere acceso lo schermo, stessa rete senza isolamento, oppure il cavo (con il cavo funziona sempre).
- La voce *Modalità sviluppatore* non c'è sul telefono: compare dopo che Xcode lo ha visto collegato; riavvio e conferma.
- «invalid code signature … profile has not been explicitly trusted»: la persona deve fidarsi del profilo sul telefono.
- Con l'account gratuito: massimo 3 app installate sul dispositivo e pochi nuovi identificativi a settimana; un
  `BUNDLE_ID_PREFIX` già usato da un altro account dà errore di firma.
- L'app Mac installata dal DMG non è notarizzata: al primo avvio *Apri comunque* (Privacy e sicurezza).
- Unire una pull request su `main` pubblica una release per tutti gli utenti installati: concordalo con il proprietario.

## Struttura

Due target più i test (`Package.swift`, macOS 15+ e iOS 18 per `DeckCore`), e il progetto Xcode dell'iPhone:

- `Sources/DeckCore`: libreria senza interfaccia. **Qui va ogni decisione** che si può esprimere senza SwiftUI.
- `Sources/DeckBuilder`: SwiftUI e tutto ciò che tocca AppKit, Portachiavi, rete e file di sistema.
- `Tests/DeckCoreTests`: testano solo `DeckCore`; `Tests/Shared` ha i casi provati anche dal sito (vedi *Web app*).
- `iPhone/`: app iPhone (vedi sotto), un progetto Xcode a parte che usa `DeckCore`.

**`DeckCore` deve restare compilabile anche per iPhone** (iOS 18): niente AppKit, `Process` o altre API solo-macOS;
se servono, dietro `#if os(macOS)` (come `UpdateInstaller`). Lo scheme `DeckCoreTests` compila solo `DeckCore` e i
suoi test, perché l'app `DeckBuilder` usa AppKit e non compila per iOS.

**Regola**: nelle view niente logica da provare (filtri, ordinamenti, calcoli di altezze, regole sui limiti, scelte
su cosa applicare). Mettila in `DeckCore` come funzione pura e scrivi il test. `ViewLogic.swift` raccoglie le
decisioni delle schermate; se ne aggiungi, aggiungi anche il test in `ViewLogicTests.swift`.

### DeckCore

| File | Cosa contiene |
| --- | --- |
| `Deck.swift`, `JSONValue.swift` | `Zone`, `DeckEntry`, `Deck`: copie, limiti di rarità, spostamenti, tag; `Deck` e `DeckEntry` conservano i campi che non conoscono (`unknownFields`, valori `JSONValue`) |
| `Card.swift`, `CardCatalog.swift` | carta dell'API ufficiale, ricerca e filtri |
| `Grouping.swift` | raggruppamenti (zona, tag, tipo, costo, elemento, rarità), `Deck.sections` e `groups(in:by:)`, `mainZones` (il tag vale solo per Avatar e Spellbook) |
| `AvatarGroup.swift` | gruppi di mazzi per Avatar e, dentro, le cartelle dell'utente (`Deck.folder`, righe in `DeckListRow`) |
| `Decklist.swift`, `Curiosa.swift` | esportazione/importazione testuale e import da link Curiosa |
| `PSO.swift`, `PSOClient.swift` | Play Sorcery Online: dati e decisioni (corpo da inviare, collegamento `Deck.pso`, stato e azione) e richieste alla Lambda `PsoBroker`, che custodisce secret e token |
| `DeckDiff.swift`, `Comparison.swift` | confronto fra due liste, zona per zona (senza Maybeboard); `Comparison` tiene le scelte della schermata (mazzo, altra lista, testo o link) e decide qual è «l'altra lista»; la pagina Analytics (Mac) affianca due `DeckStatsView`. Usati da Mac e iPhone |
| `Stats.swift` | `DeckStats`, `DeckRules` (limiti di copie per rarità, minimi del mazzo, massimo Collection; l'eccezione "any number of" nel testo della carta) |
| `AtlasComposition.swift` | composizione dell'Atlas (Analytics, Mac e sito): siti per elemento, con più elementi, senza soglia o con soglia dal testo (a parte); quota della soglia chiesta dallo Spellbook e di quella data dai siti; `isShort` se mancano almeno 10 punti o nessun sito dà l'elemento |
| `SampleHand.swift` | mano di prova: `SampleHand` (3 siti e 3 incantesimi, mulligan di al massimo 3 carte una volta sola, prima di pescare o di spostare carte; `Place`: mano, cimitero, esilio; carte appena arrivate) e `HandLayout` (misura delle carte perché le due sezioni stiano nella finestra). Usata da Mac e sito |
| `DeckStorage.swift`, `DeckLibrary.swift` | un file JSON per mazzo, con copie di riserva (`DeckBackup`, in `decks-backups`) prima di sostituzioni ed eliminazioni; `DeckLibrary` (`@MainActor @Observable`) raccoglie i mazzi, le modifiche con annulla, le eliminazioni e la sincronizzazione (usata da Mac e iPhone; nei test la tabella si finge con `DeckTable.transport`) |
| `DeckArchive.swift` | archivio di tutti i mazzi e delle versioni in un file (`format` 1; un elemento illeggibile non ferma gli altri) e ripristino: aggiunge soltanto, con identità nuove. Lo produce anche `scripts/archive.mjs` di `deck-builder-infra` dalla tabella: se cambia il formato, cambia anche lì |
| `DeckSync.swift`, `AWS.swift` | piano di sincronizzazione con DynamoDB; firma SigV4, STS e DynamoDB senza SDK |
| `DiscordLogin.swift` | accesso con Discord (PKCE), scambio con la Lambda per credenziali temporanee e `CloudAccount`, che le rinnova |
| `CloudSession.swift` | accesso, cambio di utente, scollegamento e quando sincronizzare, per Mac e iPhone (`model.cloud`). Le app danno solo il Portachiavi (`DiscordSessionStore`) e le schermate |
| `Teams.swift` | ruoli (`AppRole`: Grandmaster e Apprendice, decisi dal server), richieste alla Lambda `TeamsAdmin` e `TeamsEditor`, lo stato della schermata dei team; `DeckAudience` (`Deck.audience`): con chi è condiviso un mazzo, e le scelte di *Condividi con* |
| `LiveUpdates.swift` | avvisi in tempo reale (AppSync Events): messaggi, firma, attese e `LiveConnection`, un solo collegamento; quando collegarsi e riprovare lo decide `CloudSession` (`startListening`/`stopListening`, `isLive`) |
| `Update.swift` | `UpdateSource` (release GitHub e download, senza accesso), `SecureRedirect`, `UpdateWatch` (quando avvisare che le ricerche falliscono da giorni), `UpdateInstaller` |
| `EventLog.swift` | registro locale (`registro.txt` nella cartella dati, `DeckLibrary.log`): avvii, errori e quando si risolvono; lo stesso errore non si ripete a ogni tentativo, il file resta sotto 200 KB e `clean` nasconde ciò che somiglia a un token |
| `ImageIndex.swift` | indice delle immagini della cartella locale (Drive) |
| `RemoteImages.swift` | indirizzi delle immagini nel repo `sorcery-tcg-cards-db` (tabella set → cartella/prefisso) e `RemoteImageStore`, scaricamento su richiesta con cache su disco |
| `ThresholdOdds.swift` | `ThresholdRequirement`, `SiteKind` (siti contati dal testo: Valley of Delight, Mirror Realm; tabella `textSites` per slug), `AtlasProfile` e `ThresholdOdds`: probabilità esatta (senza simulazione) di avere soglia e mana con `k` siti in gioco, mano iniziale di 3 siti e mulligan di 0–3 siti; `probabilities` calcola più numeri di siti in una volta |
| `MerlinIndex.swift` | indice di Merlino (Analytics, Mac): accesso (soglia e costo di Merlin con i siti scelti nel riquadro: 3–10, di serie 5, preferenza `merlinSites`) e quota dello Spellbook che è una magic lanciabile con lui in gioco (Merlin escluso); voto 0–100 sulla condizione più debole, giocabile con 60% e con la quota scelta nel riquadro (di serie 35%, passi di 5, preferenza `merlinSharePercent`), al limite con 40% e 20% |
| `CourtIndex.swift` | indice delle corti (Analytics, Mac): tassa media per magia dello Spellbook, (Elite + 2 × Unique) / carte; voto 100 − 100 × tassa; sostenibile fino a 0,25, al limite fino a 0,50 |
| `ThresholdTable.swift` | tabella delle probabilità per 1–10 siti (con il mulligan scelto): tutte le soglie insieme, carte al loro costo (media pesata per copie), una riga per soglia dello Spellbook; `weakness` dice quanto far risaltare un valore sotto il 75% (Mac). Usata da Mac e iPhone, che la calcolano fuori dal thread principale |
| `LifeCounter.swift` | contatore di vita e mana dell'iPhone, slegato dai mazzi: `PlayerCounter` (vita fra 0 e 20, massimo 20, con Death's Door bloccato, storico con unione dei tocchi vicini, annulla, mana corrente e totale contati a mano: il corrente può superare il totale e `resetMana` lo riporta al totale) e `LifeCounter` (due giocatori, annulla di partita, storico unico in ordine di tempo, nuova partita, stato salvato). Lo storico della vita è a tempo: `adjustLife` lascia la variazione «in corso» (`pending`) e `settle` la scrive quando la vita sta ferma per `settleDelay` (o subito con `force`, per aprire lo storico); i turni (`startRound`) restano nel modello per le partite salvate ma l'app non ha più il pulsante |
| `ChessClock.swift` | orologio da scacchi facoltativo del contatore (`LifeCounter.clock`, assente nelle partite di prima): tempo residuo calcolato dalle date con l'istante passato da fuori, passaggio del turno con incremento, pausa, scadenza (`settle` a `expiryDate`). `applyClock` applica le scelte (a partita cominciata dalla prossima; spento = in pausa); non entra in annulla né nello storico |
| `Prices.swift`, `TrollsOfTheRealm.swift`, `Cardmarket.swift`, `CardTrader.swift` | prezzi delle carte (usati dall'iPhone): `PriceQuote`, ordine per stampa (`PriceGroup`), edizione e finitura da mostrare (`EditionChoice`), cache su disco di 6 ore (`PriceCache`, `PriceResult.load`); la fonte Trolls of the Realm abbina le inserzioni al nome esatto della carta (`marks`: sigle di set e rarità da ignorare); Cardmarket legge il catalogo e il listino pubblici del gioco 25, li tiene un giorno e abbina le espansioni ai set con la tabella `expansions` (una nuova va aggiunta); CardTrader chiede alla Lambda `CardTraderBroker` di `deck-builder-infra` (indirizzo in `CardTraderConfig.standard`), che inoltra all'API ufficiale; espansioni e schede restano una settimana |
| `DeckVersion.swift`, `VersionSync.swift` | versioni salvate a mano: fotografia di Avatar, Spellbook, Atlas e Collection, senza numeri, nomi né note; fuori da `Deck` (`deck-versions/<mazzo>/`, in tabella `sk = <mazzo>#v#<versione>`); ripristino e piano di sincronizzazione. I campi delle versioni di prima restano in `unknownFields` |
| `ZoneHeights.swift`, `ViewLogic.swift` | altezze e colonne (`ColumnFlow.split`/`[DeckGroup].flowed`: le sezioni dell'elenco riempiono la prima colonna e quella che non ci sta si spezza nella seconda; `ZoneHeights.stack` divide lo spazio fra due riquadri); decisioni delle schermate: `CollapsedGroups`, `TagDestination`, `Selection`, `Names`, `PublishStatus`, `SyncPlan.downloadsToApply/removalsToApply`, `Deck.searchAdjust`, `gallerySections` |

### DeckBuilder

`AppModel.swift` è lo stato dell'app (`@MainActor @Observable`): selezione, finestre, carte e immagini; i mazzi stanno in
`DeckLibrary`. Ogni modifica a un mazzo passa da `AppModel.update(_:undo:_:)`, che la gira alla libreria (salvataggio,
annullamento, sincronizzazione).
`DeckBuilderApp` (ingresso e menu), `ContentView` (barra laterale), `DeckEditorView`, `AnalyticsView`, `InspectorPane` (anteprima), `CardViews`, `ElementIcon`, `MerlinIcon` (segno dell'indice di Merlino), `CourtIcon` (segno dell'indice delle corti), `FlowLayout` (componenti), `DeckListPane` (elenco a tre colonne), `DeckGalleryView`
(immagini), `AddCardsPane` (ricerca e, a destra, `DeckSidePane`: l'aggiunta di carte avviene dentro la finestra del mazzo, non in un foglio), `Sheets` (import, pubblicazione, impostazioni), `SampleHandView` (mano di prova), `CloudSync`
(Portachiavi e schermate della sincronizzazione), `VersionsView` (versioni del mazzo), `Updates` (aggiornamento automatico), `ZoneDrop` (rilascio sulle zone), `FolderDrop` (rilascio sulle cartelle),
`Archive` (esportazione e ripristino di tutti i mazzi),
`ThresholdOddsView` (probabilità di soglia, dentro Analytics), `CompareView` (sezione Confronto), `PSOViews` (account, caricamento e import PSO),
`TeamsView` (gestione dei team, solo per il Grandmaster; in Debug `DECKBUILDER_TEAMS=1`, o `=new`, la apre con dati inventati, `=menu` dà solo i team inventati a *Condividi con*).

## App per iPhone (`iPhone/`)

Progetto Xcode (`DeckBuilderPhone.xcodeproj`, scritto a mano, con cartella sincronizzata `App/`: i file Swift nuovi
vengono inclusi da soli) che dipende dal pacchetto locale `..` (prodotto `DeckCore`). Solo iPhone, iOS 18.
- `PricesView`: ricerca di una carta e suoi prezzi (dalla lista dei mazzi, *Strumenti*).
- `VersionsView`: versioni del mazzo (menu *Altro*; con `PHONE_VERSIONS=1`, `=save` ne salva prima una).
- `CompareView`: confronto fra liste (dalla lista dei mazzi, *Strumenti*, e dal menu *Altro* del mazzo).
- `CounterView`: contatore di vita per due giocatori e di mana per «Io» soltanto, «Io» in basso e «Te» in alto (schermo intero dalla lista
  dei mazzi), usabile da una persona sola, senza pulsante dei turni, con lo storico unico in un foglio (una `.task` chiude le variazioni ferme); l'opzione `keepScreenOn` (pulsante nella
  barra e Impostazioni) tiene lo schermo acceso solo lì, `counterFlipOpponent` (attiva di serie) capovolge la metà in alto.
  `ClockViews`: opzioni (`counterClock`, spenta di serie, `counterClockMinutes`, `counterClockIncrement`) e fascia dell'orologio.
- Stato in `PhoneModel` (catalogo, immagini, Portachiavi); l'accesso e la sincronizzazione sono in `CloudSession`; i mazzi sono in `DeckLibrary`
  (`DeckCore`, testata). Come sul Mac: la logica va in `DeckCore`, le view restano sottili.
- Firma e bundle id **non** sono nel repository: `Config/Shared.xcconfig` include `Local.xcconfig` (ignorato da git).
- Build senza firma, per controllare che compili:
  `xcodebuild -project iPhone/DeckBuilderPhone.xcodeproj -scheme DeckBuilderPhone -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build`
- Solo in Debug, per provare senza toccare lo schermo: variabili d'ambiente `PHONE_DATA` (cartella dati; disattiva
  anche la sincronizzazione), `PHONE_OPEN` (nome mazzo), `PHONE_ZONE`, `PHONE_VIEW=gallery|list`, `PHONE_SEARCH`,
  `PHONE_CARD` (slug della carta), `PHONE_SETTINGS`, `PHONE_ODDS` (probabilità di soglia del mazzo aperto), `PHONE_PRICES` (ricerca prezzi; con lo slug di una carta apre i suoi), `PHONE_COMPARE` (confronto del mazzo aperto; con
  `PHONE_COMPARE_TEXT` la lista incollata, con `PHONE_COMPARE_OTHER` il nome di un altro mazzo),
  `PHONE_TEAMS` (team inventati per *Condividi con*), `PHONE_COUNTER` (contatore di vita; `=history` apre anche lo storico; lo stato sta in `UserDefaults`, chiave
  `lifeCounter`). Con `simctl`: prefisso `SIMCTL_CHILD_`.
- Rinnovo della firma gratuita (7 giorni): `iPhone/scripts/reinstall.sh` (compila e installa con `devicectl`, solo se
  la firma installata ha più di `MAX_AGE_DAYS` giorni, contati dalla creazione del profilo: `last-install` tiene quella data,
  perché Xcode può riusare un profilo vecchio). Prima di compilare mette da parte i profili di quest'app, altrimenti Xcode
  riusa quello ancora valido e la scadenza non si sposta; se la compilazione fallisce li rimette. Con più iPhone abbinati
  serve `DEVICE_ID` in `Local.xcconfig`. Se il telefono risponde al ping ma Xcode lo dà `unavailable`, lo script
  chiude `CoreDeviceService` e `remotepairingd` (non con un `xcodebuild` in corso) e riprova e `install-agent.sh` (agente `launchd` ogni 6 ore). Stato in
  `~/Library/Application Support/DeckBuilderPhone`, log in `~/Library/Logs/DeckBuilderPhone`. Le notifiche con il pulsante
  «Riprova» le manda `iPhone/scripts/notifier` (app AppKit con `UserNotifications`, compilata da `reinstall.sh` in
  `Notifier.app` nella cartella di stato; `osascript` non può avere pulsanti). Non toccare l'agente
  dell'utente senza che lo chieda.
- Simulatore: in Xcode 27 l'app si chiama **Device Hub** (`/Applications/Xcode.app/Contents/Applications/DeviceHub.app`;
  `open -a Simulator` non la trova). Per lo strumento di simulazione dell'app Claude serve
  `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer` (lo fa l'utente) e il suo permesso di accesso al
  dispositivo. I tocchi dati in background a Device Hub spesso non arrivano: per vedere le schermate usa le variabili
  `PHONE_*` e gli screenshot con `xcrun simctl io <UDID> screenshot`.
- Non verificato a mano: tocchi, swipe e tastiera (gli strumenti non li simulano); i test coprono la logica.

## Web app (`web/`)

Sito statico in TypeScript per chi non ha un Mac: si gestiscono i mazzi e si modificano le carte
(ricerca, copie, spostamenti, tag, raggruppamenti, trascinamento, liste, versioni, confronto, Analytics, mano di prova, Play Sorcery Online), anche senza connessione. Nessuna dipendenza nel sito: solo
`typescript` e i tipi di Node per compilare e provare. L'infrastruttura (S3, CloudFront, `/broker`, `/pso`) è in
`deck-builder-infra`.

```bash
cd web && npm ci
npm test                    # compila ed esegue i test (Node)
npm run dev                 # http://localhost:5180/demo: carte vere, mazzi inventati, tabella finta, senza accesso (vedi dev/demo.ts)
npm run publish-site        # carica il sito a mano: di norma lo fa la CI. Solo se l'utente lo chiede
```

- `src/`: `deck.ts` (formato di mazzi e versioni), `deck-edit.ts` (modifiche, tag, annulla), `rules.ts` (limiti e avvisi),
  `versions.ts`, `sync.ts` (piano di sincronizzazione: decide soltanto), `aws.ts` (firma, lettura e scrittura della tabella),
  `teams.ts` (con chi è condiviso un mazzo), `library.ts` (mazzi nel browser: modifiche, annulla, copie di riserva, sincronizzazione), `idb.ts` (IndexedDB), `cloud.ts`
  (quando sincronizzare), `live.ts` (avvisi in tempo reale), `catalog.ts`, `search.ts` (filtri e ricerca), `decklist.ts` (liste testuali), `grouping.ts` (raggruppamenti e sezioni),
  `comparison.ts` (differenze fra due liste), `compare-pane.ts` e `versions-dialog.ts` (schermate Confronto e Versioni),
  `stats.ts` (statistiche, indice delle corti, mano di prova), `atlas.ts` (composizione dell'Atlas), `odds.ts` (probabilità di soglia e tabella), `merlin.ts`,
  `analysis.ts` (i calcoli lenti, eseguiti da `analysis-worker.ts`; la pagina li chiede con `analysis-client.ts`),
  `stats-view.ts` (statistiche di una lista, usate da `analytics-pane.ts` e dal Confronto), `chart.ts` (grafico a colonne),
  `index-icons.ts` (i disegni di `MerlinIcon` e `CourtIcon`: se cambiano là, cambiano qui), `sample-hand.ts`,
  `selection.ts` (carte scelte), `view-logic.ts` (altre decisioni senza DOM), `drag.ts` (trascinamento), `discord.ts` (accesso, rinnovo),
  `pso.ts` (regole di PSO: corpo da inviare, stato, azione, *Porta qui*, etichette), `pso-client.ts` (richieste a `/pso` e
  collegamento dell'account), `pso-dialogs.ts` (finestre di caricamento e importazione),
  `cards-cache.ts`, `ui.ts` (finestre e menu), `card-parts.ts` (immagine e testo di una carta), `add-pane.ts` (aggiunta di
  carte), `app.ts` (schermata), `session.ts` (dopo l'accesso), `main.ts` (avvio). `dev/`
  non si pubblica.
- **Ogni modifica passa da `Library`** (`edit`, `insert`, `trash`…): rilegge l'archivio sotto un blocco comune a tutte le
  schede e scrive in una sola transazione. `note` è come `edit` ma fuori da *Annulla* (collegamenti e caricamenti PSO). Mai scrivere in IndexedDB o in tabella da altre parti. Le scritture in tabella sono vere e
  arrivano a Mac e iPhone: si prova con `/demo`, non con l'account di qualcuno.
- **Casi condivisi con Swift** (`Tests/Shared/cases.json`): formato, modifiche, limiti, ricerca, raggruppamenti, confronti, versioni, liste, statistiche, soglie, indici, mano di prova, PSO, annulla e sincronizzazione si provano
  sugli stessi casi in `SharedCasesTests.swift` e `web/test/shared.test.ts`. Il riferimento è `DeckCore`: se cambia una regola,
  o si aggiunge un caso, `SHARED_CASES_WRITE=1 swift test --filter SharedCases` riscrive i risultati (`expected`): rileggi le
  differenze, poi adegua il TypeScript. Mai scriverli a mano. Elenco dei mazzi e immagini non sono ancora lì.
- **Trascinamento**: ciò che si trascina è un `pressable` (`ui.ts`), non un `<button>`, che Firefox non trascina; un ridisegno
  durante il trascinamento lo interrompe, quindi `draw` lo rimanda (`afterDrag`). Ogni gesto deve avere un comando nei menu.
- La pagina custodisce il token Discord: niente script di terzi, niente `innerHTML` (il testo entra come testo) e niente
  stili o script in linea, che la CSP blocca. Un servizio nuovo va aggiunto alla CSP nell'infrastruttura e in
  `dev/csp.mjs`.

- **PSO dal sito**: valgono i vincoli di *Play Sorcery Online* qui sotto. Il redirect registrato resta quello della Lambda, che
  rimanda al sito (`?pso=1`, indirizzo fisso `siteUrl` in `cdk.json`) solo i collegamenti cominciati da `/pso/link`; il sito
  accetta il ritorno solo se lo `state` è quello di questa scheda. Si prova con `/demo`, che ha una PSO finta
  (`demo.pso`, `demo.psoAnswer = 401`).

- **Senza connessione**: `sw.js` (service worker, montato da `dev/assemble.mjs` con versione e impronte dei file) tiene la pagina di
  una sola versione e le immagini viste; `offline.ts` lo registra, annuncia la versione nuova e chiede la memoria permanente;
  `network.ts` distingue la rete che manca (`Unreachable`) dai rifiuti. Il service worker non deve toccare `/broker`, `/pso` né
  i dati. Una pagina salvata conserva la CSP con cui è nata: se la CSP cambia nell'infrastruttura, cambiala anche in `dev/csp.mjs`
  (fa parte della versione), **prima** il deploy e poi il sito. In locale il service worker c'è solo con
  `OFFLINE=1 PORT=5181 npm run dev` (`web-offline` in `.claude/launch.json`), per non lavorare su file vecchi.

- **CI** (`.github/workflows/web.yml`): test a ogni pull request; un push su `main` che tocca `web/` o `Tests/Shared/`
  **carica il sito** (`Tests/Shared/` pubblica anche una release delle app). Entra in AWS con OIDC (ruolo `SitePublisher`, solo dal ramo `main`), senza chiavi; il job che
  carica non installa pacchetti e le azioni sono fissate a un commit. Secret: `SITE_ROLE_ARN`, `SITE_BUCKET`,
  `SITE_URL`.

## Regole di dominio

- **Zone**: Avatar, Spellbook, Atlas, Collection, Maybeboard. L'Avatar è uno solo (il nuovo sostituisce il vecchio).
  Spellbook e Atlas accettano solo carte del loro tipo (siti → Atlas); Collection e Maybeboard qualunque carta.
- **Limite di copie per rarità** (Ordinary 4, Exceptional 3, Elite 2, Unique 1): Spellbook, Atlas e Collection si
  contano **insieme**; il Maybeboard ha un conto **a parte**. Vale per aggiunte, ricerca, stepper e spostamenti
  (`Deck.room`; `movable` è privata e la usano `move`, `drag` e `canDrag`). Le liste importate non si correggono; Analytics segnala gli eccessi.
- Raggruppando per altro che la zona, le carte di Collection e Maybeboard restano raggruppate per zona; il
  raggruppamento per tag si applica solo ad Avatar e Spellbook.
- Vista per tag: un tag senza carte resta una sezione vuota. Trascinare una carta fra tag la sposta (con ⌥ la copia).

## Dati e compatibilità

- I dati veri dell'utente stanno in `~/Library/Application Support/DeckBuilder` (`decks`, `cards.json`,
  `deletions.json`, `images`). **Non avviare l'app senza `DECKBUILDER_DATA`** e non toccare quella cartella da script
  o test.
- `Deck` è `Codable` ed è salvato su disco e su DynamoDB: i campi nuovi devono essere opzionali o avere un valore di
  default, così i mazzi vecchi si caricano ancora (vedi `shared: Bool?` e il test `decksSavedBeforeSharingStillLoad`).
- `last-deck.txt` (nella cartella dati) tiene l'ultimo mazzo aperto, che il Mac riapre all'avvio (`DeckLibrary.startingDeck`); il sito
  lo tiene nelle preferenze del browser (`prefs.deck`). Non si sincronizza.
- I mazzi eliminati vanno nel Cestino (`DeckStorage.trash`); `deletions.json` tiene i segnaposto per la sincronizzazione.
- **Nessuna dipendenza esterna** nel `Package.swift`: AWS (SigV4, STS, DynamoDB) è scritto a mano. Non aggiungerne.

## Vincoli da non aggirare

- **Immagini scaricate**: vengono dal repo `doppiam/sorcery-tcg-cards-db` (di un amico del proprietario, che ne è contributor), che a sua volta copia il Drive ufficiale. Non ha licenza: va bene per 2–3 persone, non per una distribuzione pubblica. L'indirizzo base è `RemoteImages.defaultBase`; un nuovo set va aggiunto alla tabella in `RemoteImages.swift`. Non scaricare in blocco.

- **Prezzi**: solo API o file che la fonte pubblica, mai lettura delle pagine dei siti né aggiramento di rifiuti.
  Si chiede solo la carta che la persona apre; da Trolls of the Realm (API WooCommerce del negozio) niente
  scaricamento del catalogo. Si aprono solo link https del negozio. Il token di
  CardTrader vale per tutto l'account (anche gli acquisti): sta solo sul server (Lambda `CardTraderBroker`), **mai**
  nell'app, nel repository o nei log; il server inoltra solo le letture dei prezzi.
- **Curiosa (sorcerytcg.com)**: i termini vietano l'accesso automatico. L'utente ha accettato solo l'import da link:
  la pagina pubblica `/decks/{id}` incollata, **una richiesta per import**. Niente `/api/` (robots.txt lo vieta),
  niente richieste in blocco, niente aggiramenti dei rifiuti.
- **Play Sorcery Online**: i termini vietano l'accesso automatico senza permesso di un admin; ciò che PSO ha
  approvato (l'API dei mazzi, OAuth2 + PKCE con client secret) è consentito, nei limiti dell'approvazione. Solo gli
  endpoint documentati, mai scraping né aggirare i blocchi (es. Cloudflare): se bloccano, si chiede a PSO. Il client
  secret e i token di rinnovo stanno sul server (Lambda `PsoBroker`), **mai** nell'app, nel repository o nei log. Un'app
  non approvata collega solo l'account di chi l'ha registrata. Nessun salvataggio automatico: si carica solo con il
  pulsante; sui mazzi di PSO non si elimina mai nulla. Gli identificativi presi da risposte o da mazzi scaricati
  entrano nell'indirizzo solo dopo `PSOClient.segment` (codificati, mai `..`), e la pagina di autorizzazione si apre
  solo se è https e di `playsorcery.online`.
- **Segreti**: la sessione Discord sta nel Portachiavi (servizio `local.deckbuilder.discord`).
  Mai nel codice, nei log, nei test o nei commit.
- **Su `main` si arriva solo da una pull request** (regola di GitHub, senza eccezioni nemmeno per il proprietario): servono
  *Test e build* (`ci.yml`) e *Test del sito* (`web.yml`), non l'approvazione di un'altra persona. Se rinomini un job,
  cambia anche la regola, altrimenti nessuna pull request si può più unire.
- **Unire su `main` pubblica una release** e quindi un aggiornamento per gli utenti installati (tranne se cambia
  solo `web/` o la documentazione: vedi `paths-ignore` in `ci.yml`), e carica il sito se cambia `web/`. Non fare push
  né commit senza che l'utente lo chieda.

## CI e rilasci

`.github/workflows/ci.yml`, runner `xcode-27`:

1. Job `build`: `swift test`, `./build-app.sh` con `BUILD_NUMBER=run_number`, DMG, zip (`ditto -c -k --keepParent`).
2. Job `release` (solo push su `main`, unico con `contents: write`): crea la release `build-N` come bozza, carica
   `DeckBuilder.zip` e `DeckBuilder.dmg` e poi la pubblica; non fa nulla se è già pubblicata, rifà da capo una bozza
   rimasta da una corsa interrotta. Su `main` le corse non si annullano a vicenda (solo quelle delle pull request).

Le pull request eseguono build e test ma non pubblicano nulla.

Se *Test e build* fallisce dopo 15 minuti senza aver eseguito nessun passo («The job was not acquired by Runner»), GitHub non
aveva un Mac libero: il codice non c'entra, si rilancia con `gh run rerun <id> --failed`. Su `main` finché non passa la release
non esce.

I test che richiedono rete o dati veri si attivano con variabili d'ambiente e **in CI non girano**. Basta che la
variabile esista (anche `=0` la attiva):

- `SORCERY_CARDS`: carte reali. `CURIOSA_PAGE=/percorso/pagina.html` richiede anche `SORCERY_CARDS`.
- `DECKBUILDER_AWS_TEST`: **scrive sulla tabella DynamoDB vera** (partizione `USER#integration-test`) e richiede
  `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` e, se serve, `AWS_SESSION_TOKEN`. Non attivarla senza che l'utente lo chieda.

### Aggiornamento automatico

`UpdateSource` legge `/releases/latest` del repo senza accesso (è pubblico: **se torna privato gli aggiornamenti si
fermano**; GitHub concede 60 richieste l'ora per indirizzo), scarica l'asset e `UpdateInstaller` controlla bundle id, versione più nuova, `codesign --verify` e che il team
della firma sia quello dell'app installata (non per le copie ad hoc), prima di sostituire l'app. **Cambiare team di firma
blocca gli aggiornamenti**: gli utenti dovrebbero reinstallare dal DMG. Se le ricerche
automatiche falliscono da 7 giorni l'app lo dice (`UpdateWatch`). L'app non è notarizzata.

### Firma

`build-app.sh` firma con il primo certificato *Apple Development* del Mac (o `SIGN_IDENTITY`); senza, ad hoc.
In CI, solo su `main`, `ci/import-certificate.sh` prende il certificato dai secret `MAC_CERT_P12` (il .p12 in base64)
e `MAC_CERT_PASSWORD`; senza secret (o se l'app esce senza team di firma) la corsa su `main` **fallisce**: una release ad hoc non si installa sopra le app già installate. Fuori da `main` si firma ad hoc. **Serve una firma stabile**: il
Portachiavi lascia leggere le voci senza chiedere solo alle versioni firmate dalla stessa identità (con quella ad hoc
ogni versione è un'app diversa). Il certificato è del proprietario, scade dopo un anno (si rinnova e si ricaricano i
secret) e **non va revocato**. Il suo nome contiene l'email del proprietario ed è leggibile nell'app pubblicata
(scelta sua): non stamparlo nei log né scriverlo nel repository.

### Accesso

L'app è un client OAuth2 **pubblico** di Discord (PKCE, nessun client secret: non aggiungerne). Redirect:
`discord-<applicationID>:/authorize/callback`. La Lambda in `deck-builder-infra` controlla con `/oauth2/@me` che il
token sia di questa applicazione e di un account in elenco, poi presta un ruolo per un'ora, limitato alla partizione
`USER#deckbuilder-<nome>`, a `SHARED` e ai `TEAM#<id>` di cui fa parte. Il suo indirizzo è `DiscordConfig.standard.broker`.
- Discord cambia il token di rinnovo a ogni uso: la sessione nuova va sempre salvata, e il rinnovo passa da
  `CloudAccount`, che ne fa uno solo alla volta.
- **Non revocare** il token quando si scollega un dispositivo: la revoca scollega tutti.
- **Ruoli**: *Grandmaster* (gestisce i team) e *Apprendice* (tutti gli altri). Li decide `grandmasters` in `cdk.json` di
  `deck-builder-infra` e li controlla il server a ogni richiesta; nascondere la schermata non è una protezione. Solo un
  Grandmaster riceve l'indirizzo per gestire i team (`CloudLease.teamsAdmin`).
- Si accede solo con Discord: le vecchie chiavi AWS e gli utenti IAM sono stati tolti.

### Sincronizzazione

Tabella DynamoDB definita nel repository `deck-builder-infra` (CDK). Partizioni `USER#<utente>` (mazzi personali),
`TEAM#<id>` e `SHARED` (tutti: solo i mazzi condivisi prima dei team, le app non ne aggiungono). Vince la modifica più recente; le eliminazioni restano come segnaposto. `DeckLibrary.apply` e
`SyncPlan.downloadsToApply/removalsToApply` evitano di sovrascrivere mazzi cambiati durante la sincronizzazione.
- **Orologio**: la versione è la data di modifica del dispositivo, sempre successiva a quella precedente del mazzo
  (`DeckLibrary.next`). `DeckLibrary.healClock` (all'inizio di ogni
  sincronizzazione) riporta a «adesso» le date oltre 5 minuti nel futuro, altrimenti batterebbero per sempre le
  modifiche vere fatte dopo. AWS rifiuta comunque le richieste firmate con un orologio molto sballato.
- **Team**: con chi è condiviso un mazzo lo dice la partizione, non il contenuto. I team arrivano con le credenziali
  (`CloudLease.teams`), che danno accesso proprio a quelli: un cambio vale dal rinnovo, entro un'ora. Un mazzo di un team che non
  è più in elenco si toglie da qui con una copia di riserva e **non si ricarica mai** altrove (`outside`/`left`); se l'elenco manca
  (server vecchio) quei mazzi non si toccano. Un'app di prima dei team, aperta sugli stessi dati, li ricarica come personali.
- **Tempo reale**: DynamoDB Streams → Lambda `Notifier` → AppSync Events → client. L'avviso porta solo identificativo e versione
  e fa partire la solita sincronizzazione: nessun dato si prende dal messaggio. Gli avvisi persi non tornano, quindi a ogni
  (ri)collegamento ci si sincronizza; quelli già noti (`DeckLibrary.knows`) si ignorano, così chi scrive non rilegge la tabella.
  L'indirizzo arriva con le credenziali (`CloudLease.events`): se manca, il server ha spento gli avvisi e tutto funziona come prima.
- **Proprietario dei mazzi**: `sync-owner.txt` (nella cartella dati) tiene l'utente con cui si è sincronizzato per
  ultimo. Accedendo come un altro utente su un'installazione con mazzi (`SyncOwner.decision`) l'app chiede conferma:
  senza, i mazzi di una persona finirebbero nello spazio di un'altra. Confermando, `adoptOwner` azzera anche le
  eliminazioni in sospeso.
- **Cambio di utente** (`CloudSession`): la sessione nuova va nel Portachiavi solo quando l'accesso è completo (e
  confermato); di chi sono i mazzi si decide dopo la fine di una sincronizzazione già in corso; un rinnovo in ritardo del
  vecchio accesso non si salva; se la sessione è di un altro utente non si sincronizza e si chiede di accedere.
- **Rifiuti**: un elemento che la tabella non accetta (`ValidationException`, 413: di solito oltre 400 KB) non ferma gli
  altri; alla fine la sincronizzazione fallisce con `SyncRejected` e i nomi dei mazzi. Di un mazzo rifiutato si saltano
  anche i segnaposto e le versioni: un cambio di condivisione a metà lo eliminerebbe altrove. Uguale nel sito.
- **Versioni**: elementi a parte; vince la modifica più recente, la partizione segue il mazzo, `version-deletions.json` tiene le eliminazioni in sospeso. Eliminare un mazzo non elimina le versioni.
- **Campi sconosciuti**: `unknownFields` conserva i campi scritti da una versione più recente (`JSONValue`) nel mazzo, nelle
  versioni e in ogni `DeckEntry`, e li riscrive, così un'app non aggiornata non li perde. Quelli di una carta la seguono in
  un'altra zona solo se si spostano tutte le copie; se là c'è già, vincono i suoi. Nel sito stanno accanto agli altri campi
  della voce: chi la cambia la copia (`{ ...entry }`). Non vale per i campi dentro `PSOLink`, né per una zona nuova.
- **Portachiavi**: la sessione si aggiorna con `SecItemUpdate` (aggiunge solo se manca), mai «cancella e aggiungi».

### Registro ed errori

Ogni guasto che si ripete da solo (sincronizzazione, catalogo, aggiornamenti) passa da `library.log.failed(area, error)` e, quando
torna a posto, da `succeeded(area)`; gli errori di `DeckLibrary.errorMessage` ci finiscono da soli. Il registro resta sul
dispositivo e lo esporta la persona dalle Impostazioni: non inviarlo mai da soli e non scriverci token, note o liste. Gli
errori delle Lambda avvisano via email (allarmi `Url5xxCount` in `deck-builder-infra`).

## Trappole note

- **Non usare `Section(isExpanded:)`** nelle `List`: SwiftUI passa all'outline e va in crash
  (`OutlineListCoordinator.diffRows`, indice fuori range) quando un gruppo cambia contenuto. La barra laterale
  collassa a mano (`CollapsedGroups`).
- **Niente `ShareLink` dentro un foglio** su iPhone: prova ad aprirsi dalla schermata sotto e iOS lo rifiuta in silenzio. Usa
  `ShareSheet` (`SettingsView.swift`) in uno `.sheet`.
- Una `List` che cambia mazzo mentre una selezione è attiva: pota la selezione sugli id spariti.
- Il drag and drop **non si può provare con strumenti automatici**: i trascinamenti sintetici non avviano una vera
  sessione di drag (solo i divisori si trascinano). Dillo all'utente e chiedi la verifica a mano.
- Una modifica al layout delle colonne va controllata a occhio: i test coprono i calcoli, non il disegno.
- Nei test `#expect` non accetta chiamate mutanti: assegna prima il risultato a una `let`.
- Se un file Swift è riscritto con script (Python, sed) controlla che non sia stato troncato: un `main` perso dà
  `_main undefined` al link, non un errore chiaro.

- **PR in pila**: una PR aperta su un altro branch, se unita dopo la sua base, finisce in quel branch e non su
  `main` (e quindi in nessuna release). Unita la base, cambia la base della PR figlia in `main`
  (`gh pr edit <n> --base main`) prima di unirla, e scrivilo nella descrizione della PR.

## Convenzioni

Indentazione a 4 spazi, righe di circa 120 colonne, tipi `public` in `DeckCore` e `internal` in `DeckBuilder`.
Commenti `///` in italiano; nomi dei test in inglese camelCase, con dati costruiti da piccoli helper (`deck(...)`,
`card(...)`). `AppModel` è `@MainActor`: non ha test, quindi tieni fuori da lì ciò che si può provare.

## Iniziative e changelog

Vale per **ogni agente** (e persona) che lavora sul repository.

- `INITIATIVE.md` raccoglie ciò che vogliamo fare: un'iniziativa per sezione, con stato (`Da fare`, `In corso`,
  `In attesa`, `Fatta`), perché, passi a caselle, domande aperte e follow-up.
  - Prima di cominciare, leggilo: se il lavoro chiesto è (o tocca) un'iniziativa, seguine i passi e mettila
    `In corso`. Un lavoro nuovo e non banale va aggiunto lì prima di farlo.
  - Durante il lavoro spunta i passi fatti, scrivi le decisioni prese e le risposte dell'utente alle domande aperte,
    e metti in *Follow-up* ciò che emerge e non fai subito. Non risolvere da solo una domanda aperta che spetta
    all'utente: chiedi.
- `CHANGELOG.md`: quando un'iniziativa (o una sua parte) è finita, cioè codice fatto, `swift build` e `swift test`
  passano e README/AGENTS aggiornati, aggiungi le voci sotto *Non rilasciato* (Aggiunto / Cambiato / Corretto /
  Tolto, dicendo se Mac, iPhone o entrambi) e togli l'iniziativa da `INITIATIVE.md`, lasciando una riga in
  *Concluse*. Anche una correzione fuori dalle iniziative va nel changelog, se l'utente la vede.
- La versione è `0.1.N` (`N` = numero della corsa CI, release `build-N`): quando l'utente chiede di pubblicare,
  rinomina *Non rilasciato* in `## 0.1.N — AAAA-MM-GG` se conosci `N` (di solito l'ultima `build-N` + 1, da
  verificare con `gh release list` o `git tag`), altrimenti lascialo e dillo all'utente.
- Aggiorna i due file nello stesso commit del codice a cui si riferiscono.

## Come lavorare

1. Leggi `INITIATIVE.md` e aggiornalo (vedi sopra).
2. Cambia il codice; se è logica, in `DeckCore` con un test.
3. `swift build` e `swift test` devono passare prima di dire che è finito.
4. Aggiorna `CHANGELOG.md` e `INITIATIVE.md`, `README.md` se cambia ciò che l'utente vede, e questo file se cambiano
   struttura o regole.
5. Commit piccoli e in italiano, con il motivo nel messaggio. Si lavora su un ramo e si pubblica con una pull request: push,
   pull request e unione solo su richiesta.
