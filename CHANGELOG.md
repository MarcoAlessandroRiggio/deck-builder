# Changelog

Le modifiche che l'utente vede (e quelle importanti per chi sviluppa), dalla più recente. Le regole sono in
`AGENTS.md` ▸ *Iniziative e changelog*.

La versione è `0.1.N`, dove `N` è il numero della corsa della CI che pubblica la release `build-N` (push su `main`).
Finché il numero non è noto, le voci stanno sotto *Non rilasciato*; chi pubblica la release rinomina la sezione in
`## 0.1.N — AAAA-MM-GG`.

Categorie: **Aggiunto**, **Cambiato**, **Corretto**, **Tolto**; indica se riguarda Mac, iPhone o entrambi.

## 0.1.110 — 2027-01-02

### Aggiunto
- Mac: due ruoli, *Grandmaster* e *Apprendice* (si leggono nelle Impostazioni). Il Grandmaster ha *Team* fra gli Strumenti, dove
  crea, rinomina ed elimina i team e ne sceglie i membri.
- Mac, iPhone e sito: *Condividi con* fa vedere un mazzo (con le sue versioni) ai soli membri di un team, e accanto al mazzo c'è
  il nome del team. Chi esce dal team perde i suoi mazzi, con una copia in *Recupera mazzo*. Prende il posto di *Condividi* con
  tutti: i mazzi già condivisi così restano com'erano finché non si spostano.
- iPhone: il proprio ruolo nelle Impostazioni.

## 0.1.108 — 2027-01-01

### Cambiato
- Rinnovo dell'app per iPhone: con più iPhone abbinati al Mac lo script non prende più il primo che trova, ma chiede di
  indicarlo (`DEVICE_ID` in `iPhone/Config/Local.xcconfig`). Se in Xcode manca l'Apple ID, log e notifica lo dicono.

### Corretto
- Rinnovo dell'app per iPhone: ora la scadenza riparte davvero da 7 giorni. Prima Xcode riusava il profilo di firma ancora
  valido, quindi il rinnovo anticipato reinstallava l'app senza spostare la scadenza.

## 0.1.106 — 2027-01-01

### Aggiunto
- Mac, iPhone e web app: le modifiche fatte su un altro dispositivo, o da altri sui mazzi condivisi, arrivano da sole in pochi
  secondi mentre l'app è aperta (su iPhone in primo piano, sul sito con la scheda visibile). Senza collegamento ci si sincronizza
  come prima. Lo stato si legge nelle Impostazioni e, sul sito, accanto all'ora della sincronizzazione.

### Cambiato
- Mac e web app: all'avvio si riapre l'ultimo mazzo visto su quel dispositivo, invece del primo dell'elenco.

## 0.1.102 — 2026-12-31

### Aggiunto
- iPhone: nel contatore di vita c'è un orologio da scacchi facoltativo, spento di serie (menu «…» o Impostazioni). Ogni giocatore ha
  20 minuti e riceve 10 secondi quando passa il turno (si possono cambiare); si passa il turno toccando la propria fascia, c'è la
  pausa e a tempo finito il telefono avvisa, senza bloccare vita e mana.

## 0.1.100 — 2026-12-31

### Aggiunto
- Mac e web app: nella *Mano di prova* c'è il *Mulligan…*: si scelgono fino a 3 carte, che vanno in fondo al loro mazzo, e se ne
  pescano altrettante. Una volta sola, prima di pescare o di spostare carte.
- Mac e web app: nella *Mano di prova* ci sono il *Cimitero* e l'*Esilio*. Le carte si trascinano dalla mano ai due riquadri, da uno
  all'altro e di nuovo in mano; le stesse mosse sono nel menu contestuale della carta e, sul sito, sotto la carta ingrandita.
- Mac e web app: in *Analytics* (e nel *Confronto*) il riquadro *Atlas* dice quanti siti danno ogni elemento, quanti ne danno più
  di uno o nessuno, e confronta la soglia chiesta dallo Spellbook con quella data dai siti, segnalando gli elementi con pochi siti.

### Cambiato
- Mac e web app: la *Mano di prova* ha un aspetto nuovo. Siti sopra (dritti anche sul sito) e incantesimi sotto, ognuno con il suo
  pulsante *Pesca*; le carte si adattano alla finestra, quelle appena arrivate hanno un bordo colorato e un clic le ingrandisce.
- iPhone: `reinstall.sh`, lanciato da un terminale, dice lì se l'app è stata installata ed esce con un errore se non lo è.

### Corretto
- iPhone: nel *Confronto*, con le carte uguali nascoste, il titolo di ogni zona conta tutte le sue carte e non solo quelle cambiate.

## 0.1.87 — 2026-12-29

### Aggiunto
- Mac e iPhone: *Esporta tutti i mazzi…* salva in un solo file tutti i mazzi con le loro versioni, e *Ripristina da un
  archivio…* rimette quelli che mancano senza cambiare quelli che ci sono già (menu File sul Mac, Impostazioni su iPhone).
- Mac e iPhone: l'icona dell'app, tre carte con i simboli dei quattro elementi.

## 0.1.85 — 2026-12-29

### Aggiunto
- Mac e iPhone: un registro degli errori (sincronizzazione, salvataggi, accesso, aggiornamenti) che resta sul dispositivo e si
  esporta dalle Impostazioni con *Esporta registro…*, per farsi aiutare quando qualcosa non va.

### Corretto
- Mac e iPhone: cambiando utente mentre una sincronizzazione è ancora in corso, i mazzi del primo non possono più finire nello
  spazio del secondo.
- Mac e iPhone: chiudendo l'app con l'avviso «Cambiare utente?» aperto resta l'accesso di prima; dopo aver premuto *Scollega* la
  sessione non può più ricomparire.

## 0.1.82 — 2026-12-29

### Corretto
- Mac, iPhone e web app: modificando un mazzo non si perdono più i dati che una versione più recente dell'app ha aggiunto alle
  singole carte.

## 0.1.81 — 2026-12-29

### Aggiunto
- Web app: funziona anche senza connessione, dopo la prima visita. I mazzi si vedono e si modificano, e si sincronizzano quando
  torna la rete; delle immagini ci sono quelle già viste.
- Web app: un avviso quando esce una versione nuova, che si applica con *Aggiorna*.
- Web app: dopo la prima modifica si chiede al browser di non cancellare i mazzi quando gli serve spazio.

### Cambiato
- Web app: con una rete lenta non si aspetta più il catalogo delle carte, se ce n'è già uno nel browser.
- Web app: titolo e comandi restano in vista mentre si scorre (mazzo, aggiunta di carte, Analytics e Confronto); sugli schermi
  piccoli scorrono ancora con la pagina.
- Mac: per gli aggiornamenti non serve più il token GitHub; quello salvato si toglie dal Portachiavi.
- Mac: se la ricerca automatica degli aggiornamenti non riesce da una settimana, l'app lo dice (prima taceva).
- Web app: nell'aggiunta di carte *Mostra altre* sta sempre in fondo allo schermo, e premendolo la pagina non si sposta.

### Corretto
- Mac, iPhone e web app: un mazzo che la tabella non accetta (per esempio con note lunghissime) non ferma più la
  sincronizzazione degli altri, e l'app dice qual è.
- Web app: nella galleria le copie della stessa carta sono una pila, con il numero sulla carta davanti, come sul Mac.
- Web app: i simboli delle soglie hanno il colore del loro elemento, come nelle app.

## 0.1.78 — 2026-12-28

Nessuna novità nelle app per Mac e iPhone: la release esce perché cambiano i test condivisi con il sito.

### Aggiunto
- Web app: *Carica su PSO…* nel menu del mazzo. Con un account Play Sorcery Online collegato il mazzo si carica, si aggiorna o si
  riporta qui se è cambiato là; senza account si copia la lista e si spuntano le etichette dei caricamenti fatti.
- Web app: *Importa da PSO…*, per portare qui un mazzo che è solo su Play Sorcery Online.

### Cambiato
- Web app: *Analytics* più ordinata, con i numeri del mazzo in alto, curva ed elementi affiancati, indici in due riquadri e
  colore nella tabella solo dove la probabilità è bassa. Barra laterale e scelte (*Elenco*/*Galleria* e simili) più leggere.

### Corretto
- Web app: con l'elenco a due colonne non resta più uno spazio vuoto fra Atlas e Collection.

## 0.1.77 — 2026-12-28

Nessuna novità nelle app per Mac e iPhone: la release esce perché cambiano i test condivisi con il sito.

### Aggiunto
- Web app: *Analytics* del mazzo, con gli stessi numeri del Mac: controlli, curva di mana, probabilità di soglia con
  calcolatore, grafico e mulligan, indice di Merlino e indice delle corti.
- Web app: nel *Confronto* le Analytics delle due liste affiancate, con la stessa scala per le due curve di mana.
- Web app: *Mano di prova…* nel menu del mazzo.

## 0.1.76 — 2026-12-28

### Aggiunto
- Web app: *Versioni* del mazzo, da salvare, ripristinare (con annulla) ed eliminare, le stesse di Mac e iPhone.
- Web app: *Confronto* fra due mazzi, con una lista incollata o fra due versioni, zona per zona.

## 0.1.75 — 2026-12-28

La 0.1.74 non è mai uscita (GitHub non ha assegnato una macchina alla corsa): la sua correzione per Mac e iPhone esce qui.

### Aggiunto
- Web app: carte raggruppate per zona, tag, tipo, costo, elemento o rarità; tag da creare, rinominare, eliminare e assegnare;
  scelta di più carte insieme (Ctrl+clic, Maiusc+clic o *Scegli*) per spostarle, etichettarle o toglierle.
- Web app: trascinamento delle carte fra zone e tag e dei mazzi fra cartelle; tutto si fa anche da menu e tastiera.
- Web app: elenco a tre colonne ridimensionabili, Avatar e cartelle che si chiudono, carta bloccata nell'anteprima, con i
  suoi set e il link alle FAQ.
- Web app: *Aggiungi carte* con ricerca, filtri e mazzo a lato (Invio aggiunge il risultato migliore), copie con i limiti di
  rarità, spostamento fra zone, rimozione, *Copia lista* e *Importa lista…* da testo incollato.

### Corretto
- Mac e iPhone: con l'orologio in ritardo rispetto a un altro dispositivo, una modifica o un'eliminazione fatta subito dopo
  aver scaricato il mazzo poteva andare persa alla sincronizzazione.

## 0.1.73 — 2026-12-28

Nessuna novità nelle app per Mac e iPhone: la release esce perché cambiano i test condivisi con il sito.

### Aggiunto
- Web app per chi non ha un Mac: accesso con Discord, elenco dei mazzi, galleria, anteprima e controlli del mazzo. I mazzi
  si creano, rinominano, duplicano, mettono in cartelle, condividono ed eliminano, con note, annulla e *Recupera mazzo*, e
  si sincronizzano con Mac e iPhone; le carte dentro per ora non si modificano. Si pubblica da sola con la sua CI, senza una
  release delle app.

## 0.1.71 — 2026-12-27

### Cambiato
- Indice di Merlino (Mac): anche il numero di siti in gioco si sceglie nel riquadro, da 3 a 10 (di serie 5).

## 0.1.70 — 2026-12-27

### Aggiunto
- *Indice delle corti* in Analytics (Mac): un voto da 0 a 100 su quanto il mazzo regge Court of Equity e Mobbed
  Court, con il numero di Unique ed Elite dello Spellbook e il disegno del tribunale accanto.

### Cambiato
- Indice di Merlino (Mac): la soglia delle magic per *Giocabile* si sceglie nel riquadro, accanto alla percentuale, a
  passi di 5 (di serie 35%).
- Analytics (Mac): la curva di mana è divisa per tipo di magia, e i tipi nello Spellbook stanno sotto il grafico, su una riga che
  fa anche da legenda, con colori diversi da quelli dei giudizi.
- Analytics (Mac): i riquadri hanno i titoli allineati e i due indici lo stesso schema; nella tabella delle soglie risaltano in arancio i valori sotto il 75%.
- Probabilità di soglia (Mac): calcolatore e grafico, con la tabella degli elementi, partono chiusi; restano in vista la scelta del mulligan e la
  tabella.

### Tolto
- *Partite* (Mac), l'importazione dei registri di PSO: tornerà quando servirà. Le partite già salvate non vengono
  cancellate.

## 0.1.68 — 2026-12-27

### Aggiunto
- *Indice di Merlino* in Analytics (Mac): un voto da 0 a 100 che dice se Merlin è *Giocabile*, *Al limite* o
  *Sconsigliato* nel mazzo, anche se non c'è ancora. Guarda quanto è facile lanciarlo e quanto spesso la prossima
  magia è una magic che si riesce a lanciare.

## 0.1.67 — 2026-12-27

### Aggiunto
- Versioni del mazzo, rifatte (Mac e iPhone): *Salva versione* quando vuoi, confronto fra due versioni o con la lista
  attuale, ripristino. Senza numeri, nomi e note; si sincronizzano. Quelle salvate prima ricompaiono.

### Corretto
- Rinnovo dell'app per iPhone: se il telefono risponde in rete ma Xcode lo dà non disponibile, lo script riavvia i
  servizi di Xcode sul Mac e riprova (iPhone).

### Corretto
- Rinnovo dell'app per iPhone: i 7 giorni si contano dalla creazione del profilo di firma e non dall'installazione. Prima,
  se Xcode riusava un profilo di giorni prima, l'app scadeva in anticipo senza nuovi tentativi né avvisi (iPhone).

## 0.1.66 — 2026-12-27

La 0.1.65 non è stata pubblicata (la CI non ha trovato un runner).

### Aggiunto
- *Partite* (Mac): si importa il registro che PSO lascia scaricare da un replay (*Log Events* ▸ *Download .txt* o
  *Copy log*), si sceglie il mazzo e si vedono vinte e perse per mazzo e per Avatar avversario. Il link del replay
  si può aggiungere a mano.

### Tolto
- Le versioni del mazzo (Mac e iPhone): torneranno rifatte. Le versioni già salvate non vengono cancellate.

## 0.1.64 — 2026-12-23

### Aggiunto
- Versioni del mazzo (Mac e iPhone): *Salva versione* fotografa Avatar, Spellbook, Atlas e Collection; le versioni si
  rinominano, si annotano, si eliminano, si ripristinano e si confrontano col mazzo (anche dalla sezione *Confronto*).
  Si sincronizzano come i mazzi, anche quelli condivisi.
- Sul Mac, caricare, aggiornare, collegare o importare un mazzo da Play Sorcery Online segna la versione
  corrispondente; prima di *Porta qui* e di un ripristino la lista di prima viene salvata.

### Corretto
- *Probabilità di soglia* (Mac): la tabella mostra di nuovo le percentuali, in Analytics e nel Confronto.

## 0.1.62 — 2026-12-22

### Corretto
- Play Sorcery Online ha cambiato indirizzo (`playsorcery.online`): collegamento dell'account e link ora usano quello
  nuovo (Mac e iPhone).

## 0.1.61 — 2026-12-22

### Aggiunto
- Prezzi delle carte (iPhone): in *Strumenti* cerchi una carta e vedi i prezzi di un'edizione per volta (scelta da un menu,
  all'inizio la più economica), normale o foil: Trolls of the Realm (prezzo,
  disponibilità), Cardmarket (tendenza, minimo, media a 30 giorni) e, con l'accesso Discord,
  CardTrader (l'offerta meno cara e la meno cara Near Mint), con i link alle pagine.

### Tolto
- Le vecchie chiavi AWS (Mac e iPhone): si sincronizza solo con l'accesso Discord. Chi le usava deve premere
  *Accedi con Discord* nelle Impostazioni.

## 0.1.59 — 2026-12-18

### Cambiato
- Contatore di vita (iPhone): a Death's Door al posto del cuore barrato c'è la sagoma rossa di un corvo sul trespolo,
  ispirata al token del gioco.
- Contatore di vita (iPhone): a Death's Door lo sfondo non diventa più rosso, resta del colore del giocatore.

## 0.1.58 — 2026-12-18

### Aggiunto
- Contatore di vita (iPhone): mentre si tocca, sopra la vita compare il conto dei tocchi di fila (es. −7), finché la
  variazione non entra nello storico.

## 0.1.57 — 2026-12-17

### Cambiato
- Contatore di vita (iPhone): il mana si legge come sulle carte, `corrente / totale` (cerchio pieno e cerchio vuoto,
  con 6 e 9 sottolineati), e *Reset* sta sotto.

## 0.1.56 — 2026-12-17

### Aggiunto
- Contatore di vita (iPhone): di nuovo il mana, contato a mano solo nella propria metà («Io»), con il corrente (che può
  superare il totale), il totale e il pulsante che riporta il corrente al totale.

## 0.1.55 — 2026-12-17

### Cambiato
- Contatore di vita (iPhone): tolti i riquadri del mana (disponibile e totale).
- Contatore di vita (iPhone): tolto il pulsante *Nuovo turno*. Lo storico della vita è a tempo: una variazione si
  scrive quando la vita sta ferma per un secondo e mezzo, con la differenza netta dei tocchi (+2 e −1 diventano +1;
  se tornano al punto di partenza non resta nulla). *Annulla* toglie prima la variazione ancora in corso.

## 0.1.54 — 2026-12-17

### Corretto
- Elenco del mazzo (Mac): con uno Spellbook lungo la prima colonna restava mezza vuota e l'Atlas finiva con tre
  righe. Ora le sezioni riempiono la prima colonna e quella che non ci sta tutta continua nella seconda («segue», con
  il totale su entrambe le parti); fra il resto dello Spellbook e l'Atlas lo spazio segue le dimensioni.

## 0.1.53 — 2026-12-17

### Cambiato
- Elenco del mazzo (Mac): il costo di mana sta a destra della soglia.

## 0.1.52 — 2026-12-17

### Cambiato
- Elenco del mazzo (Mac): più leggibile. Intestazioni di sezione (Magic, Site…) in evidenza, righe più alte, quantità
  come «4×», costo in un cerchio a contrasto più alto accanto al nome (nessun cerchio per le carte senza costo) e
  frecce delle copie visibili solo sulla riga sotto il mouse o selezionata.

## 0.1.51 — 2026-12-16

### Aggiunto
- Contatore di vita (iPhone): pulsante per tenere lo schermo acceso, nella barra al centro.

### Cambiato
- Contatore di vita (iPhone): si usa da soli. *Nuovo turno* si preme una volta per giro e riporta al totale il mana di
  entrambi; *Annulla* è uno solo e toglie l'ultimo cambiamento della partita. La metà dell'avversario resta rivolta verso
  di lui, ma si può raddrizzare dal menu «…», dove ora sta anche *Nuova partita*.
- Contatore di vita (iPhone): mana disponibile e totale in due riquadri separati, con pulsanti più grandi che si
  ripetono tenendoli premuti.
- Contatore di vita (iPhone): ogni giocatore ha il suo colore, arancione «Te» e azzurro «Io», anche nello storico.

### Corretto
- Contatore di vita (iPhone): con il mana totale oltre 9 la riga del mana si impaginava male.
- Contatore di vita (iPhone): a Death's Door lo sfondo rosso arriva fino al bordo in alto.

## 0.1.49 — 2026-12-16

### Aggiunto
- Accedendo con un utente diverso da quello dei mazzi presenti sul dispositivo (Mac e iPhone), l'app chiede conferma
  prima di caricarli nel suo spazio; annullando resta l'accesso di prima.

### Corretto
- Sessione Discord e token degli aggiornamenti nel Portachiavi si aggiornano sul posto (prima: cancella e aggiungi,
  che se falliva a metà faceva perdere la sessione). Mac e iPhone.
- I mazzi conservano i campi scritti da una versione più recente dell'app: un Mac o un iPhone non aggiornato non li
  fa più sparire alla prima modifica.
- Le date di modifica nel futuro (orologio sbagliato) si riportano a «adesso» prima di sincronizzare, così non
  battono le modifiche vere fatte dopo.

- PSO (Mac e iPhone): gli identificativi di account e mazzi entrano nell'indirizzo solo codificati (niente `..` o `/`
  che portino a un'altra richiesta), e la pagina di autorizzazione si apre solo se è di PSO, in https.
- Aggiornamenti (Mac): timeout e tetto di dimensione per la descrizione della release e per lo zip; i redirect
  non-https non si seguono, e anche la richiesta della release non fa uscire il token da GitHub.
- Curiosa e immagini (Mac e iPhone): tetto di dimensione per la pagina del mazzo e per ogni immagine.
- Catalogo carte (Mac e iPhone): una carta che non si legge viene saltata, le altre restano (prima falliva tutto
  l'aggiornamento).
- Eliminazione di un mazzo su iPhone (senza Cestino): se la copia di riserva non riesce, il mazzo non si cancella.
  Due copie di riserva nello stesso millisecondo non si sovrascrivono più.
- Sincronizzazione (Mac e iPhone): scollegando l'account mentre si sincronizza, l'esito non rimette «sessione
  scaduta» o l'ultimo aggiornamento; un accesso con Discord non riuscito non cancella più la sessione precedente.
- Script: `build-app.sh` rifiuta un `BUILD_NUMBER` non numerico; il pulsante «Riprova» delle notifiche regge un
  apostrofo nel percorso; un `last-install` rovinato non blocca più il rinnovo.
- L'importazione di una lista (Mac) la rilegge solo quando il testo cambia, non a ogni ridisegno.

### Cambiato
- CI: su `main` la corsa fallisce se manca il certificato di firma o l’app esce senza team (una release ad hoc blocca gli aggiornamenti); la release si crea come bozza e si pubblica dopo aver caricato i file; le corse su `main` non si annullano più a vicenda; il portachiavi temporaneo della firma si cancella a fine corsa.

## 0.1.48 — 2026-12-15

### Corretto
- *Confronto* (Mac), pagina *Analytics*: le due colonne (una per lista) ora stanno nella finestra, della stessa larghezza, e la tabella delle probabilità di soglia scorre di lato invece di allargare tutto; l’anteprima della carta si nasconde in quella pagina. Il calcolatore di soglia va a capo quando lo spazio è poco (vale anche nella sezione *Analytics*).

## 0.1.47 — 2026-12-15

### Cambiato
- *Confronto* (Mac): la pagina *Analytics* non è più una tabella di differenze ma la schermata Analytics di entrambe le liste, una accanto all’altra. Su iPhone la pagina Analytics del confronto è tolta (non c’è una schermata Analytics da affiancare).

## 0.1.46 — 2026-12-15

### Aggiunto
- *Confronto* (Mac e iPhone): il selettore *Carte / Analytics* mostra anche le analytics delle due liste una accanto all’altra: carte per zona, curva di mana e costo medio, tipi, elementi e soglie, controlli Constructed. Le probabilità di soglia non sono incluse.

### Cambiato
- All’avvio le cartelle dei mazzi sono chiuse (Mac e iPhone); si apre solo quella del mazzo già selezionato.

## 0.1.45 — 2026-12-15

### Aggiunto
- *Confronto* anche su iPhone: dalla lista dei mazzi (*Strumenti*) o dal menu *Altro* di un mazzo.

### Corretto
- Su iPhone il numero accanto a *Spellbook* non conta più l’Avatar.

## 0.1.44 — 2026-12-14

### Cambiato
- Il confronto fra liste (Mac) non è più una finestrella: è la sezione *Confronto*, sotto *Strumenti*, con
  l’anteprima delle carte al passaggio del mouse. Il pulsante con le due frecce e ⇧⌘D portano lì.

### Corretto
- Nel confronto, una carta diversa sia nello Spellbook sia nella Collection ripeteva la stessa riga (Mac).

## 0.1.43 — 2026-12-14

### Aggiunto
- *Confronta* (Mac, ⇧⌘D o il pulsante con le due frecce): le differenze, zona per zona, fra il mazzo aperto e un
  altro mazzo, una lista incollata o un link di Curiosa, che non vengono salvati.

## 0.1.42 — 2026-12-14

### Cambiato
- In *Aggiungi carte* (Mac) i riquadri Collection e Maybeboard si chiudono con un clic sull’intestazione.

## 0.1.41 — 2026-12-13

### Cambiato
- In *Aggiungi carte* (Mac) la colonna del mazzo si allarga trascinando la linea che la separa dalla ricerca.

### Aggiunto
- I mazzi si trascinano nelle cartelle della barra laterale, e sul nome dell’Avatar per toglierli (Mac).

## 0.1.40 — 2026-12-13

### Cambiato
- In *Aggiungi carte* (Mac) lo Spellbook nella colonna a destra è diviso per tipo di carta.

## 0.1.39 — 2026-12-13

### Aggiunto
- Filtro *Forza* dei minion nella ricerca delle carte (attacco o difesa), su Mac e iPhone.
- In *Aggiungi carte* (Mac) le carte si trascinano fra mazzo, Collection e Maybeboard nella colonna a destra, o si
  spostano con il tasto destro.

## 0.1.38 — 2026-12-13

### Aggiunto
- Cartelle dentro i gruppi di Avatar, per raggruppare i mazzi (Mac e iPhone). Le versioni precedenti dell’app, se
  salvano un mazzo, ne perdono la cartella.

## 0.1.37 — 2026-12-13

### Cambiato
- Contatore di vita (iPhone): lo storico non sta più nelle due metà ma si apre con il pulsante *Storico*; è unico
  per i due giocatori, dal più recente, con l'ora di ogni cambiamento. I giocatori si chiamano «Io» (in basso) e
  «Te» (in alto), e il nome compare in ogni metà.

## 0.1.35 — 2026-12-12

### Corretto
- Contatore di vita (iPhone): la vita non supera più 20, il massimo; a 20 il `+` è disattivato.

## 0.1.33 — 2026-12-12

### Aggiunto
- Contatore di vita (iPhone): due giocatori, vita da 20 a 0 (Death's Door), storico dei cambiamenti con annulla e
  separatori di turno, mana `disponibile/totale` con *Inizia turno*. Si apre dalla lista dei mazzi; opzione
  *Schermo sempre acceso* nelle Impostazioni, valida solo nel contatore.

## 0.1.27 — 2026-12-12

### Aggiunto
- Probabilità di soglia (Mac e iPhone): selettore *Mulligan* (nessuno, 1, 2 o 3 siti). Si cambiano al più quei siti
  della mano iniziale, solo quelli che non servono per la soglia; vale per calcolatore, grafico e tabella, e sotto la
  percentuale c'è il confronto fra i quattro valori.
- Probabilità di soglia (Mac e iPhone): Valley of Delight conta come l'elemento che serve, Mirror Realm come una copia
  del sito migliore in gioco (nulla con soli siti incolori). La nota sotto il calcolatore elenca quelli del mazzo.

### Cambiato
- Probabilità di soglia (Mac e iPhone): la tabella si calcola fuori dal thread principale e ogni soglia una volta sola.

## 0.1.25 — 2026-12-12

### Aggiunto
- Sviluppo: `INITIATIVE.md` (iniziative in corso, follow-up e domande aperte) e questo `CHANGELOG.md`.

## 0.1.22 — 2026-12-12

Versione di partenza: le release precedenti non sono descritte qui (vedi la cronologia di git e le release
`build-N` su GitHub). Contiene, fra l'altro: Analytics con probabilità di soglia (Mac e iPhone), accesso con Discord,
sincronizzazione con Play Sorcery Online dall'app Mac, aggiunta di carte dentro la finestra del mazzo, copie di
riserva dei mazzi, aggiornamenti installati solo se firmati dallo stesso team.
