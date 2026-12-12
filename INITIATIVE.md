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

## Analytics: siti con soglia dal testo e mulligan

**Stato**: Da fare

**Perché**: la probabilità di soglia (`ThresholdOdds`, `ThresholdTable`, Analytics su Mac e iPhone) oggi conta solo
la soglia stampata sui siti e ignora il mulligan. Così sottostima i mazzi con siti che danno soglia per effetto del
testo e non dice quanto aiuta cambiare i siti della mano iniziale.

### 1. Siti che danno soglia per effetto del testo

Alcuni siti non hanno soglia stampata (o ne hanno meno di quella che possono dare) ma il loro testo ne fornisce,
a volte a scelta fra elementi o a una condizione. Vogliamo contarli.

- [ ] Censire i siti interessati dal catalogo (`cards.json`): cercare nel testo dei siti le frasi che danno soglia
      e fare l'elenco con slug, soglia data e condizione. **Far confermare l'elenco all'utente** prima di usarlo.
- [ ] Decidere come rappresentarli in `DeckCore`: una tabella curata `slug → soglia` (preferita: il testo non si
      interpreta in modo affidabile) con tre tipi di soglia:
      - fissa (es. 1 Fuoco);
      - a scelta (es. 1 di un elemento qualsiasi, o di uno fra alcuni);
      - condizionata (dipende da altro in gioco): da contare o no secondo un'opzione.
- [ ] Estendere `AtlasProfile`: un gruppo può dare una soglia a scelta. Nel calcolo (`allPlayed`, `bestOfHand`,
      `canChoose`) i siti a scelta si contano a parte (es. jolly per elemento) e alla fine si controlla che coprano
      la soglia mancante: resta un calcolo esatto, senza simulazione.
- [ ] Opzione nell'interfaccia (Mac e iPhone): «Conta i siti con soglia dal testo», attiva di base; con l'opzione
      spenta i numeri restano quelli di oggi. Mostrare quali siti del mazzo sono contati così.
- [ ] Test in `ThresholdOddsTests` / `ThresholdTableTests`: sito fisso, a scelta, condizionato con l'opzione accesa
      e spenta; un mazzo senza questi siti dà gli stessi numeri di prima.
- [ ] README (*Probabilità di soglia*): togliere «non conta il testo delle carte» o precisare cosa conta.

### 2. Mulligan dei siti

Regola di Sorcery: dopo la mano iniziale si possono rimettere in fondo ai rispettivi mazzi **fino a 3 carte** e
pescarne altrettante. Qui contano solo i siti della mano (3 dall'Atlas).

- [ ] Parametro «Siti cambiati al mulligan»: 0, 1, 2 o 3 (0 = come oggi). Nel calcolatore e nella tabella, così si
      confrontano le probabilità mulligando 1 sito, 2 siti, ecc.
- [ ] Modello esatto in `ThresholdOdds`: si pescano i 3 siti; se ne rimettono in fondo `k` (quelli che servono
      meno per la soglia richiesta); se ne pescano `k` dai siti rimasti (i siti rimessi in fondo non tornano,
      salvo Atlas quasi esaurito); poi come oggi. Si enumerano le mani iniziali (sono poche combinazioni di gruppi)
      e per ciascuna si calcola la probabilità condizionata del resto.
- [ ] Decidere la strategia (vedi *Domande aperte*) e scriverla nel commento di `ThresholdOdds`.
- [ ] Test: con `k = 0` gli stessi numeri di oggi; con un Atlas di un solo tipo di sito il mulligan non cambia
      nulla; un caso piccolo calcolato a mano in cui il mulligan alza la probabilità; la probabilità con `k` siti
      cambiati al meglio non è mai minore di quella senza mulligan.
- [ ] Interfaccia Mac (`ThresholdOddsView`) e iPhone: selettore 0–3; nella tabella, eventualmente una colonna o un
      confronto per ciascun valore.
- [ ] README: togliere «né mulligan» e spiegare il parametro.

### Domande aperte

- Siti con soglia dal testo: l'elenco lo prepariamo noi dal catalogo e lo conferma l'utente, o l'utente ha già
  in mente quali siti?
- Siti condizionati: contarli sempre, mai, o con un'opzione a parte?
- Mulligan: «cambio esattamente `k` siti» (sempre, anche con una mano buona) o «cambio fino a `k` siti, solo se
  serve, scegliendo al meglio per la soglia richiesta»? La seconda è più realistica ma dipende dalla soglia
  scelta: nella tabella ogni riga avrebbe la sua strategia.
- Il limite di 3 carte vale per Spellbook e Atlas insieme: chi cambia anche carte dello Spellbook può cambiare
  meno siti. Basta il parametro 0–3 sui siti, lasciando lo Spellbook fuori dal calcolo?

### Follow-up

- Altre fonti di soglia oltre ai siti (Avatar, artefatti, Spellbook): fuori da questa iniziativa.
- Ricerche nell'Atlas (carte che cercano siti): fuori da questa iniziativa.

---

## Follow-up a sé

_Nessuno per ora._

## Concluse

_Nessuna per ora: le iniziative finite sono in `CHANGELOG.md`._
