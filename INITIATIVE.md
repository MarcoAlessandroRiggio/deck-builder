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

**Stato**: `In attesa` (verifica a mano dei tocchi sul telefono)

**Perché**: durante una partita serve un contatore sul telefono, senza un'altra app. Oltre alla vita, l'utente vuole
lo **storico dei cambiamenti** (per ricostruire cosa è successo nel turno) e un contatore del mana `x/y` per sapere,
dopo ogni magia, quanto mana resta. Riferimento visivo: lo screenshot di un'altra app (vita grande al centro, teschio
per Death's Door); da quello **non** prendiamo i contatori di soglia né i dadi.

**Cosa fa**
- **Due giocatori**: il telefono sta sul tavolo fra i due; la metà dell'avversario è **capovolta** (come nello
  screenshot), ognuno con la sua vita, il suo storico e il suo mana.
- Vita da **20** a **0**: a 0 l'Avatar è a **Death's Door** (stato ben visibile, es. sfondo rosso e teschio). La vita
  non scende sotto 0 e **a 0 non cambia più**: i pulsanti `+`/`−` di quel giocatore si disattivano.
- **Storico** per giocatore: ogni cambiamento resta in una lista (es. `20 → 17  −3`, `17 → 19  +2`,
  `→ 0 Death's Door`). Tocchi rapidi in sequenza (stesso segno, entro ~2 s) si **uniscono** in una sola voce, come
  fanno i contatori più usati, così `−1 −1 −1` diventa `−3`.
- **Annulla l'ultima voce**: riporta la vita al valore di prima (anche fuori da Death's Door, per correggere un errore
  di tocco). È l'unico modo di uscire da 0.
- **Mana `disponibile/totale`**: il totale si imposta **a mano** (di solito = siti in gioco); il pulsante
  *Inizia turno* porta il disponibile al totale; ogni magia lo abbassa con `−1` (o di più). Nessun conteggio di soglie.
- **Nuova partita**: rimette vita 20 a entrambi, svuota storico e mana (con conferma).
- **Schermo sempre acceso** (opzione nelle Impostazioni dell'iPhone): **solo mentre il contatore è aperto** lo schermo
  non si oscura (`UIApplication.shared.isIdleTimerDisabled`); uscendo dal contatore torna normale.
- Il contatore è **slegato dai mazzi**: non legge l'Atlas né il mazzo aperto, e non salva nulla nei mazzi.

**Decisioni** (risposte dell'utente, 2026-12-12)
- Due giocatori, l'avversario capovolto.
- A 0 la vita non si può più né guadagnare né perdere.
- Lo storico ha *Annulla l'ultima voce*.
- Il mana totale si imposta a mano: il contatore è completamente slegato dal deck building, per ora.
- Schermo acceso solo nel contatore.
- Solo iPhone, per ora.
- Il pulsante che ripristina il mana si chiama *Inizia turno* e aggiunge un separatore «Inizio turno N» allo storico.
- Scelte nell'implementazione: tocchi uniti entro 2 s; *Annulla* di un *Inizia turno* rimette il mana di prima;
  alzare il totale alza anche il disponibile (un sito giocato dà mana subito); mana totale al massimo 99; schermo
  sempre acceso spento di default; storico dal più recente.

**Passi**
- [x] `DeckCore/LifeCounter.swift`: tipi puri `Codable`. `PlayerCounter` (vita, `isAtDeathsDoor`, mana
  `available/total`, `history: [LifeChange]` con prima, dopo, data) con `adjustLife(by:at:)` (limite a 0, nessun
  cambiamento a 0, unione delle voci vicine nel tempo: il tempo si passa come argomento, così i test non dipendono
  dall'orologio), `undoLast()`, `setManaTotal`, `spendMana`, `startTurn`; `LifeCounter` con i due giocatori e
  `newGame`. Valori iniziali e finestra di unione come costanti.
- [x] `Tests/DeckCoreTests/LifeCounterTests.swift`: limite a 0 e Death's Door, a 0 né `+` né `−`, annulla (anche da 0,
  e dopo una voce unita torna al valore prima dell'unione), unione delle voci (stesso segno, entro la finestra; segno
  opposto o tempo scaduto = voce nuova), mana mai sotto 0 né sopra il totale, *Inizia turno*, nuova partita,
  giocatori indipendenti, decodifica di uno stato salvato.
- [x] iPhone `CounterView.swift`: due metà, quella in alto ruotata di 180°; in ognuna vita grande con `+`/`−`
  (zone ampie o pulsanti da 44 pt), storico scorrevole con *Annulla*, riga del mana `x/y` con `−1`, *Inizia turno* e
  modifica del totale. *Nuova partita* e *Chiudi* in una barra al centro.
  Si apre da un pulsante nella barra della lista dei mazzi (`fullScreenCover`).
- [x] Stato salvato in `UserDefaults` (JSON di `LifeCounter`), così chiudere l'app a metà partita non perde nulla.
  **Non** si sincronizza con DynamoDB.
- [x] Impostazioni iPhone: `Toggle("Schermo sempre acceso nel contatore")` (`@AppStorage("keepScreenOn")`),
  applicato in `onAppear`/`onDisappear` del contatore e quando l'app torna attiva.
- [x] Debug: `PHONE_COUNTER=1` apre il contatore all'avvio (per gli screenshot dal simulatore).
- [ ] `swift build`, `swift test`, build iPhone senza firma; screenshot dal simulatore (fatti, con uno stato
  salvato finto); **manca** la verifica a mano dei tocchi, dell'aptica e dello schermo acceso sul telefono.
- [x] README (sezione iPhone), AGENTS (tabella DeckCore, variabile `PHONE_COUNTER`), CHANGELOG.

**Domande aperte**
- (nessuna)

**Follow-up**
- Contatore anche sul Mac (la logica in `DeckCore` lo rende facile).
- Legare il contatore al mazzo (es. totale del mana proposto dall'Atlas): escluso per ora.
- Con l'avversario a Death's Door lo sfondo rosso non arriva sotto la barra di stato (striscia nera in alto).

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
