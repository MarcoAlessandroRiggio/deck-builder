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

## Contatore di vita e mana (iPhone)

**Stato**: `Da fare`

**Perché**: durante una partita serve un contatore sul telefono, senza un'altra app. Oltre alla vita, l'utente vuole
lo **storico dei cambiamenti** (per ricostruire cosa è successo nel turno) e un contatore del mana `x/y` per sapere,
dopo ogni magia, quanto mana resta. Riferimento visivo: lo screenshot di un'altra app (vita grande al centro, teschio
per Death's Door); da quello **non** prendiamo i contatori di soglia né i dadi.

**Cosa fa**
- Vita da **20** a **0**: a 0 l'Avatar è a **Death's Door** (stato ben visibile, es. sfondo rosso e teschio). La vita
  non scende sotto 0.
- **Storico**: ogni cambiamento resta in una lista (es. `20 → 17  −3`, `17 → 19  +2`, `→ 0 Death's Door`).
  Tocchi rapidi in sequenza (stesso segno, entro ~2 s) si **uniscono** in una sola voce, come fanno i contatori più
  usati, così `−1 −1 −1` diventa `−3`.
- **Mana `disponibile/totale`**: il totale si imposta (di solito = siti in gioco); il pulsante *Inizia turno* porta il
  disponibile al totale; ogni magia lo abbassa con `−1` (o di più). Nessun conteggio di soglie.
- **Nuova partita**: rimette vita 20, svuota lo storico e il mana (con conferma).
- **Schermo sempre acceso** (opzione nelle Impostazioni dell'iPhone): mentre il contatore è aperto lo schermo non si
  oscura (`UIApplication.shared.isIdleTimerDisabled`), e torna normale quando si esce dal contatore.

**Passi**
- [ ] `DeckCore/LifeCounter.swift`: tipo puro `Codable` `LifeCounter` (vita, `isAtDeathsDoor`, mana `available/total`,
  `history: [LifeChange]` con prima, dopo, data) e funzioni `adjustLife(by:at:)` (con limite a 0 e unione delle voci
  vicine nel tempo: il tempo si passa come argomento, così i test non dipendono dall'orologio), `setManaTotal`,
  `spendMana`, `startTurn`, `newGame`. Valori iniziali e finestra di unione come costanti.
- [ ] `Tests/DeckCoreTests/LifeCounterTests.swift`: limite a 0 e Death's Door, unione delle voci (stesso segno,
  entro la finestra; segno opposto o tempo scaduto = voce nuova), mana mai sotto 0 né sopra il totale, nuova partita,
  decodifica di uno stato salvato.
- [ ] iPhone `CounterView.swift`: vita grande al centro con zone tocca `+`/`−` (metà alta/bassa o pulsanti da 44 pt),
  storico scorrevole, riga del mana `x/y` con `−1`, *Inizia turno* e modifica del totale, *Nuova partita*.
  Si apre da un pulsante nella barra della lista dei mazzi (`fullScreenCover`).
- [ ] Stato salvato in `UserDefaults` (JSON di `LifeCounter`), così chiudere l'app a metà partita non perde nulla.
  **Non** si sincronizza con DynamoDB.
- [ ] Impostazioni iPhone: `Toggle("Schermo sempre acceso durante la partita")` (`@AppStorage("keepScreenOn")`),
  applicato in `onAppear`/`onDisappear` del contatore e quando l'app torna attiva.
- [ ] Debug: `PHONE_COUNTER=1` apre il contatore all'avvio (per gli screenshot dal simulatore).
- [ ] `swift build`, `swift test`, build iPhone senza firma; screenshot dal simulatore; verifica a mano dei tocchi
  (gli strumenti non li simulano).
- [ ] README (sezione iPhone), AGENTS (tabella DeckCore, variabile `PHONE_COUNTER`), CHANGELOG.

**Domande aperte** (da decidere con l'utente)
- Un solo giocatore (il mio contatore) o **due**, con quello dell'avversario capovolto come nello screenshot?
- Regole di Death's Door da rispettare nel contatore: a 0 si può ancora **guadagnare vita** e uscire da Death's Door,
  o il contatore deve bloccarlo? Serve un pulsante «colpo mortale» / sconfitta?
- Storico: basta la lista dei cambiamenti o si vuole anche **annullare** l'ultima voce? Separare per turno
  (per esempio con *Inizia turno*, che oltre a ripristinare il mana aggiungerebbe un separatore allo storico)?
- Mana: il totale si imposta a mano, oppure si può legare al mazzo aperto (siti nell'Atlas non dicono quanti sono in
  gioco, quindi a mano sembra la scelta giusta)?
- Lo schermo acceso vale solo nel contatore (proposta) o in tutta l'app?
- Anche sul Mac? Proposta: no, solo iPhone (la logica in `DeckCore` lo renderebbe facile dopo).

**Follow-up**
- (vuoto)

## Follow-up a sé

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

- *Analytics: siti con soglia dal testo e mulligan*: vedi `CHANGELOG.md`, *Non rilasciato*.
