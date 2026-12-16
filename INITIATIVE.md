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

- *Contatore usabile da una persona sola: mana, turno unico, colori, schermo acceso (iPhone)*: vedi `CHANGELOG.md`,
  *Non rilasciato*; provato sul telefono.
- *Confronto fra due liste (Mac)*: vedi `CHANGELOG.md`, 0.1.43; poi spostato in una sezione propria (0.1.44) e portato su iPhone (0.1.45).
- *Cartelle dentro gli Avatar*: vedi `CHANGELOG.md`, 0.1.38.
- *Analytics: siti con soglia dal testo e mulligan*: vedi `CHANGELOG.md`, 0.1.27.
- *Contatore di vita e mana (iPhone)*: verificato sul telefono; vedi `CHANGELOG.md`, 0.1.33.
- *Contatore: storico unico in un foglio, nomi «Io» e «Te» (iPhone)*: verificato sul telefono; vedi
  `CHANGELOG.md`, *Non rilasciato*.
