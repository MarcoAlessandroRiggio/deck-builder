# Istruzioni per chi lavora sul repository

Deck builder per **Sorcery: Contested Realm**, app macOS in Swift 6 / SwiftUI. L'interfaccia e i testi sono in
italiano, così come commenti e messaggi di commit: scrivi in italiano. Per l'uso dell'app vedi `README.md`.

## Comandi

Serve Xcode con la toolchain completa: senza `DEVELOPER_DIR` `swift` può usare i Command Line Tools e fallire.

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift build                 # compila (basta per controllare gli errori)
swift test                  # tutti i test (Swift Testing, non XCTest)
./build-app.sh              # crea build/DeckBuilder.app, firma ad hoc
./make-dmg.sh               # dopo build-app.sh: crea build/DeckBuilder.dmg
```

- `BUILD_NUMBER` (variabile d'ambiente di `build-app.sh`) diventa `CFBundleVersion`; la versione breve è
  `0.1.$BUILD_NUMBER`. La CI passa il numero della corsa. **0 = compilazione locale**: non cerca aggiornamenti da sola.
- `make-dmg.sh` riprova fino a 4 volte alternando `diskutil` e `hdiutil`: la creazione del DMG su macOS è instabile.
- Per provare l'app senza toccare i mazzi veri: `open -n --env DECKBUILDER_DATA=/cartella/prova build/DeckBuilder.app`.
  Questa istanza ha la sincronizzazione cloud disattivata, ma **condivide le preferenze** (`UserDefaults`,
  dominio `local.deckbuilder`): azzera le chiavi che provi (es. `defaults delete local.deckbuilder collectionSplit`).
  `open` può fallire con -600 subito dopo un `pkill`: riprova.

## Struttura

Due target più i test (`Package.swift`, macOS 15+):

- `Sources/DeckCore`: libreria senza interfaccia. **Qui va ogni decisione** che si può esprimere senza SwiftUI.
- `Sources/DeckBuilder`: SwiftUI e tutto ciò che tocca AppKit, Portachiavi, rete e file di sistema.
- `Tests/DeckCoreTests`: testano solo `DeckCore`.

**Regola**: nelle view niente logica da provare (filtri, ordinamenti, calcoli di altezze, regole sui limiti, scelte
su cosa applicare). Mettila in `DeckCore` come funzione pura e scrivi il test. `ViewLogic.swift` raccoglie le
decisioni delle schermate; se ne aggiungi, aggiungi anche il test in `ViewLogicTests.swift`.

### DeckCore

| File | Cosa contiene |
| --- | --- |
| `Deck.swift` | `Zone`, `DeckEntry`, `Deck`: copie, limiti di rarità, spostamenti, tag |
| `Card.swift`, `CardCatalog.swift` | carta dell'API ufficiale, ricerca e filtri |
| `Grouping.swift` | raggruppamenti (zona, tag, tipo, costo, elemento, rarità) e sezioni |
| `AvatarGroup.swift` | gruppi di mazzi per Avatar nella barra laterale |
| `Decklist.swift`, `Curiosa.swift` | esportazione/importazione testuale e import da link Curiosa |
| `Stats.swift` | statistiche e segnalazione di eccessi di copie |
| `DeckStorage.swift` | un file JSON per mazzo |
| `DeckSync.swift`, `AWS.swift` | piano di sincronizzazione con DynamoDB; firma SigV4, STS e DynamoDB senza SDK |
| `Update.swift` | lettura della release GitHub, download, installazione dell'aggiornamento |
| `ImageIndex.swift` | indice delle immagini scaricate dal Drive |
| `ZoneHeights.swift`, `ViewLogic.swift` | altezze, colonne e decisioni delle schermate |

### DeckBuilder

`AppModel.swift` è lo stato dell'app (`@MainActor @Observable`): mazzi, selezione, cartelle, sync. Ogni modifica a
un mazzo passa da `AppModel.update(_:undo:_:)`, che salva, registra l'annullamento e avvia la sincronizzazione.
`ContentView` (barra laterale), `DeckEditorView`, `DeckListPane` (elenco a tre colonne), `DeckGalleryView`
(immagini), `CardSearchSheet`, `Sheets` (import, pubblicazione, mano di prova, impostazioni), `CloudSync`
(sincronizzazione e Portachiavi), `Updates` (aggiornamento automatico), `ZoneDrop` (rilascio sulle zone).

## Regole di dominio

- **Zone**: Avatar, Spellbook, Atlas, Collection, Maybeboard. L'Avatar è uno solo (il nuovo sostituisce il vecchio).
  Spellbook e Atlas accettano solo carte del loro tipo (siti → Atlas); Collection e Maybeboard qualunque carta.
- **Limite di copie per rarità** (Ordinary 4, Exceptional 3, Elite 2, Unique 1): Spellbook, Atlas e Collection si
  contano **insieme**; il Maybeboard ha un conto **a parte**. Vale per aggiunte, ricerca, stepper e spostamenti
  (`Deck.room`, `movable`). Le liste importate non si correggono; Analytics segnala gli eccessi.
- Raggruppando per altro che la zona, le carte di Collection e Maybeboard restano raggruppate per zona; il
  raggruppamento per tag si applica solo ad Avatar e Spellbook.
- Vista per tag: un tag senza carte resta una sezione vuota. Trascinare una carta fra tag la sposta (con ⌥ la copia).

## Vincoli da non aggirare

- **Curiosa (sorcerytcg.com)**: i termini vietano l'accesso automatico. L'utente ha accettato solo l'import da link:
  la pagina pubblica `/decks/{id}` incollata, **una richiesta per import**. Niente `/api/` (robots.txt lo vieta),
  niente richieste in blocco, niente aggiramenti dei rifiuti.
- **Play Sorcery Online**: l'API è di sola lettura e i termini vietano l'accesso automatico senza permesso di un
  admin. Nessun salvataggio automatico dei mazzi.
- **Segreti**: la chiave AWS e il token di aggiornamento stanno nel Portachiavi (servizi `local.deckbuilder.*`).
  Mai nel codice, nei log, nei test o nei commit.
- **Il push su `main` pubblica una release** e quindi un aggiornamento per gli utenti installati. Non fare push
  né commit senza che l'utente lo chieda.

## CI e rilasci

`.github/workflows/ci.yml`, runner `xcode-27`:

1. Job `build`: `swift test`, `./build-app.sh` con `BUILD_NUMBER=run_number`, DMG, zip (`ditto -c -k --keepParent`).
2. Job `release` (solo push su `main`, unico con `contents: write`): crea la release `build-N` con
   `DeckBuilder.zip` e `DeckBuilder.dmg`; non fa nulla se il tag esiste.

I test che richiedono rete o dati veri si attivano con variabili d'ambiente e **in CI non girano**:
`CURIOSA_PAGE`, `SORCERY_CARDS`, `DECKBUILDER_AWS_TEST`.

### Aggiornamento automatico

`UpdateSource` legge `/releases/latest` del repo privato con un token fine-grained (solo *Contents: Read-only*, solo
questo repo), scarica l'asset e `UpdateInstaller` controlla bundle id, versione più nuova e `codesign --verify`
prima di sostituire l'app. Il token non deve mai uscire da `api.github.com` (si toglie al redirect). L'app è firmata
ad hoc e non notarizzata: dopo un aggiornamento macOS può richiedere di nuovo il permesso al Portachiavi.

### Sincronizzazione

Tabella DynamoDB definita nel repository `deck-builder-infra` (CDK). Partizioni `USER#<utente>` (mazzi personali) e
`SHARED`. Vince la modifica più recente; le eliminazioni restano come segnaposto. `AppModel.apply` e
`SyncPlan.downloadsToApply/removalsToApply` evitano di sovrascrivere mazzi cambiati durante la sincronizzazione.

## Trappole note

- **Non usare `Section(isExpanded:)`** nelle `List`: SwiftUI passa all'outline e va in crash
  (`OutlineListCoordinator.diffRows`, indice fuori range) quando un gruppo cambia contenuto. La barra laterale
  collassa a mano (`CollapsedGroups`).
- Una `List` che cambia mazzo mentre una selezione è attiva: pota la selezione sugli id spariti.
- Il drag and drop **non si può provare con strumenti automatici**: i trascinamenti sintetici non avviano una vera
  sessione di drag (solo i divisori si trascinano). Dillo all'utente e chiedi la verifica a mano.
- Una modifica al layout delle colonne va controllata a occhio: i test coprono i calcoli, non il disegno.
- Nei test `#expect` non accetta chiamate mutanti: assegna prima il risultato a una `let`.
- Se un file Swift è riscritto con script (Python, sed) controlla che non sia stato troncato: un `main` perso dà
  `_main undefined` al link, non un errore chiaro.

## Come lavorare

1. Cambia il codice; se è logica, in `DeckCore` con un test.
2. `swift build` e `swift test` devono passare prima di dire che è finito.
3. Commit piccoli e in italiano, con il motivo nel messaggio. Non pushare senza richiesta.
4. Aggiorna `README.md` se cambia ciò che l'utente vede, e questo file se cambiano struttura o regole.
