# Deck Builder per Sorcery: Contested Realm

Client macOS e iPhone in Swift e SwiftUI.

## Configurare un nuovo computer

Per chi parte da zero (per esempio un secondo sviluppatore). I passi dettagliati e i controlli, pensati anche per un
agente che aiuta nella configurazione, sono in [AGENTS.md](AGENTS.md) ▸ *Ambiente da zero*. In breve:

1. Installa **Xcode** dall'App Store e collega i suoi strumenti: `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`.
2. Clona il repository ed esegui `swift test`.
3. **App Mac**: installa il DMG dalle *Releases* (o `./build-app.sh`). In Impostazioni premi *Accedi con Discord*
   (il proprietario deve aver abilitato il tuo account).
4. **App iPhone** (facoltativa): accedi in Xcode con il tuo Apple ID, copia `iPhone/Config/Local.xcconfig.example` in
   `Local.xcconfig` con il tuo team e un prefisso del bundle id **solo tuo**, collega il telefono, attiva la
   *Modalità sviluppatore* e lancia `FORCE=1 ./iPhone/scripts/reinstall.sh`. Dettagli sotto, in *App per iPhone*.

## Compilare e avviare

```bash
./build-app.sh
```

```bash
open build/DeckBuilder.app
```

Per sviluppare, apri `Package.swift` in Xcode. Test:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swift test
```

Su `main` si arriva solo con una pull request che passa i test. A ogni pull request e a ogni unione, GitHub Actions esegue i test e crea l’app (`.github/workflows/ci.yml`).

## Installare dalla CI

1. Su GitHub, in *Releases*, scarica `DeckBuilder.dmg` dall’ultima versione.
2. Apri `DeckBuilder.dmg`, e trascina l’app in *Applicazioni*.
3. L’app non è notarizzata da Apple, quindi al primo avvio macOS la blocca: vai in *Impostazioni di Sistema ▸ Privacy e sicurezza* e scegli *Apri comunque*.

Serve un Mac con Apple Silicon e macOS 15 o successivo. Il DMG non contiene le immagini delle carte: vedi *Immagini* qui sotto.

In locale il DMG si crea con `./build-app.sh` seguito da `./make-dmg.sh`.

## Aggiornamenti automatici

Ogni pull request unita su `main` pubblica, se passano i test, una release `build-N`. L’app installata la cerca all’avvio e quando ci torni (al massimo una volta l’ora), chiede conferma, si sostituisce e si riavvia. Si può cercare a mano con *Deck Builder ▸ Cerca aggiornamenti…*. Le compilazioni locali (build 0) non cercano da sole.

Non serve nessun token: il repository è pubblico. Se le ricerche automatiche non riescono da una settimana, l’app avvisa.

Un aggiornamento si installa solo se è firmato dallo stesso team dell’app in uso. L’app è firmata con un certificato Apple gratuito, ma non notarizzata: dopo gli aggiornamenti macOS non richiede di nuovo il Portachiavi (succede un’ultima volta passando dalle versioni firmate “ad hoc”).

## Uso

- **Avvio:** l'app Mac e il sito riaprono l'ultimo mazzo visto su quel dispositivo.
- **Aggiungere carte:** il bottone “Aggiungi carte” (⌘F) mostra la ricerca con le anteprime e, a destra, il mazzo sempre visibile (la carta appena aggiunta è evidenziata; a destra il mazzo è diviso per tipo e Collection e Maybeboard si possono chiudere e le carte si trascinano fra mazzo, Collection e Maybeboard); “Fine” o Esc tornano al mazzo. Sotto ogni carta aggiungi e regoli le copie, verso il mazzo, la Collection o il Maybeboard; Invio aggiunge il primo risultato.
- **Mazzi:** nella barra laterale sono divisi per Avatar, in ordine alfabetico; quelli senza Avatar stanno in fondo. Ogni gruppo si può chiudere. Dentro un Avatar puoi creare **cartelle** tue (tasto destro sul mazzo ▸ Cartella, o menu Mazzo ▸ Cartella; sul Mac si trascinano anche i mazzi sulla cartella, e sul nome dell’Avatar per toglierli; su iPhone tieni premuto, o nel menu “Altro” del mazzo): si rinominano o sciolgono dalla riga della cartella, esistono finché hanno un mazzo e, per i mazzi condivisi, le vedono anche gli altri.
- **Copie:** l’editor non va oltre il limite della rarità (Ordinary 4, Exceptional 3, Elite 2, Unique 1), contando insieme mazzo e Collection; il Maybeboard è libero. Fanno eccezione le carte il cui testo lo permette. Le liste importate restano come sono, e Analytics segnala gli eccessi.
- **Tag:** seleziona una o più carte, clic destro ▸ Tag. Raggruppando per tag puoi trascinare una carta sull'intestazione.
- **Immagini:** se c'è una cartella locale (`~/Library/Application Support/DeckBuilder/images` o quella scelta in Impostazioni, ⌘,) con i nomi originali del [Drive ufficiale](https://drive.google.com/drive/folders/17IrJkRGmIU9fDSTU2JQEU9JlFzb5liLJ), l'app usa quella. Per le carte che non ci sono, scarica al primo uso la miniatura (circa 40 KB) o, per l'anteprima grande, l'immagine intera dal repository [sorcery-tcg-cards-db](https://github.com/doppiam/sorcery-tcg-cards-db), e le tiene su disco in `image-cache`. Si disattiva o si svuota in Impostazioni ▸ Immagini. Senza immagine viene mostrato il testo della carta.
- **Confrontare:** nella sezione *Confronto* (sotto *Strumenti*; dal mazzo aperto con il pulsante con le due frecce o ⇧⌘D) scegli un tuo mazzo e, accanto, un altro mazzo, una lista incollata o un link di Curiosa: vedi, zona per zona, cosa ha in più o in meno il secondo. Con il selettore *Analytics* vedi la schermata Analytics di entrambe le liste una accanto all'altra. La lista non viene salvata; il Maybeboard non si confronta.
- **Importare:** File ▸ Importa lista (⇧⌘I), con il link di un mazzo pubblico di Curiosa o con una lista di testo. Nota: i [termini](https://sorcerytcg.com/terms) di sorcerytcg.com vietano l’accesso automatico; l’app legge solo la pagina del link, una volta per importazione. Se il sito cambia, la lettura può smettere di funzionare.
- **Spostare le carte:** trascinale direttamente sulla zona di arrivo: la colonna dello Spellbook o i riquadri Atlas, Collection e Maybeboard (nelle immagini, sulle sezioni). Si sposta una copia; con ⌘ tutte. In Spellbook e Atlas entrano solo le carte di quel tipo.
- **Vista a immagini:** il selettore in alto passa dall’elenco alle pile di carte, divise secondo lo stesso raggruppamento. Con il tasto destro su una carta si aggiungono o tolgono copie, la si sposta o la si rimuove; i tag si cambiano dall’elenco.
- **Anteprima:** segue il mouse. Selezionando una carta resta bloccata su quella; Esc, il bottone “Sblocca” o un clic su uno spazio vuoto la liberano.
- **FAQ:** l’API non le fornisce. “Apri le FAQ”, sotto l’anteprima, apre nel browser la pagina della carta su Curiosa; conviene prima selezionare la carta, così l’anteprima non cambia.
- **Statistiche:** nella sezione Analytics, scegliendo il mazzo. Le note del mazzo sono nel pulsante in alto nell’editor.
- **Mano di prova:** pulsante con la mano (⇧⌘H): 3 siti e 3 incantesimi, *Pesca* per ognuno dei due mazzi, un clic ingrandisce la carta. Con *Mulligan…* cambi fino a 3 carte, una volta sola, prima di pescare o di spostare carte: vanno in fondo al loro mazzo e ne peschi altrettante. A destra ci sono il *Cimitero* e l'*Esilio*: trascina lì le carte, o usa il menu contestuale; allo stesso modo tornano in mano.
- **Atlas:** in Analytics, per ogni elemento, quanti siti lo danno e che parte dell'Atlas sono; accanto, la quota della soglia chiesta dallo Spellbook e quella data dai siti (sommando le copie). *Pochi siti* compare quando la quota data è almeno 10 punti sotto a quella chiesta, o quando nessun sito dà un elemento che serve. Sotto, i siti che danno più di un elemento o nessuno; Valley of Delight e Mirror Realm, che danno soglia per effetto del testo, si contano a parte e restano fuori dalle quote.
- **Probabilità di soglia:** in Analytics, la probabilità di avere soglia e mana con un certo numero di siti in gioco (requisito a mano o preso da una carta), con il grafico per numero di siti, nella parte *Calcolatore e grafico* (con la tabella degli elementi; parte chiusa, un clic su una riga della tabella la apre), e una tabella a colori con le probabilità da 1 a 10 siti in gioco: tutte le soglie del mazzo insieme, le carte lanciate al loro costo e ogni soglia chiesta dallo Spellbook (un clic la porta nel calcolatore). Si parte con 3 siti in mano (finché se ne giocano meno si scelgono i migliori), poi ogni sito pescato va in gioco. Il selettore *Mulligan* (nessuno, 1, 2 o 3 siti) cambia al più quel numero di siti della mano iniziale, solo quelli che non servono per la soglia, e vale per calcolatore, grafico e tabella; sotto la percentuale c'è il confronto fra i quattro valori. Valley of Delight conta come l'elemento che serve, Mirror Realm come una copia del sito migliore in gioco (nulla se in gioco ci sono solo siti incolori). Per ora non contano il resto del testo delle carte, altre fonti di soglia e ricerche nell'Atlas.
- **Indice di Merlino:** in Analytics dice se Merlin è ragionevolmente giocabile nel mazzo (anche se non c'è ancora), con un voto da 0 a 100. Conta due cose e vale la più debole: la probabilità di poterlo lanciare con un certo numero di siti in gioco (si sceglie nel riquadro, da 3 a 10: di serie 5; bene dal 60%, al limite dal 40%) e quella che la prossima magia dello Spellbook sia una magic che si riesce a lanciare (la soglia si sceglie nel riquadro, a passi di 5: di serie 35%; al limite dal 20%). Senza mulligan; il mana speso nel turno non conta.
- **Indice delle corti:** in Analytics dice quanto il mazzo regge Court of Equity (magie Elite +1 di costo, Unique +2) e Mobbed Court (1 e 2 vite perse). Voto = 100 meno cento volte la tassa media per magia dello Spellbook, (Elite + 2 × Unique) / carte: *Sostenibile* fino a 0,25, *Al limite* fino a 0,50, poi *Insostenibile*. Mostra anche quante Unique ed Elite giochi.
- **Carte:** copia locale dell'[API ufficiale](https://api.sorcerytcg.com/), aggiornata all'avvio se più vecchia di 7 giorni.
- **Dati:** un file JSON per mazzo in `~/Library/Application Support/DeckBuilder/decks`, copiato su DynamoDB se colleghi l’account (sotto).

## App per iPhone

**Versioni** (Mac e iPhone): nel mazzo, *Versioni* (pulsante con l’orologio sul Mac, ⇧⌘S; menu *Altro* su iPhone). *Salva versione* fotografa Avatar, Spellbook, Atlas e Collection. Si confrontano due versioni, o una versione con la lista attuale, anche da *Confronto*; *Ripristina* rimette le carte di allora, dopo aver salvato quelle di adesso. Si sincronizzano come i mazzi.

Un'app a parte (`iPhone/`) per vedere e modificare i mazzi dal telefono: elenco per Avatar, una zona per volta (Spellbook, Atlas, Collection, Maybeboard) come elenco o immagini, ricerca e aggiunta carte, copie e tag (raggruppando per tag, il titolo ha il menu per rinominare o eliminare), note, condivisione, annulla (scuoti il telefono), copia della lista, “Recupera mazzo…” nelle Impostazioni. Usa gli stessi dati, le stesse regole e la stessa sincronizzazione dell'app Mac. Dal menu del mazzo apre la probabilità di soglia (come sul Mac). Non ha le altre analytics, import, mano di prova né caricamento su PSO.

**Confronto** (sezione *Strumenti* in fondo alla lista dei mazzi, oppure il menu *Altro* di un mazzo ▸ *Confronta con…*): come sul Mac, le differenze zona per zona fra un tuo mazzo e un altro mazzo, una lista incollata o un link di Curiosa; la lista non si salva.

**Prezzi** (sezione *Strumenti*, o il pulsante nella schermata senza mazzi): cerchi una carta e vedi i prezzi in euro di un'edizione per volta (all'inizio la più economica; si cambia con *Edizione*), per le copie normali o, con l'interruttore *Foil*, per le foil, con il link alla pagina di vendita. Da [Trolls of the Realm](https://trollsoftherealm.com) arrivano il prezzo del negozio e la disponibilità (spedizione esclusa); da [Cardmarket](https://www.cardmarket.com) la tendenza di mercato, il minimo e la media a 30 giorni, dal listino che pubblica ogni giorno (non le singole offerte). Da [CardTrader](https://www.cardtrader.com) arrivano l'offerta meno cara e la meno cara Near Mint: passano dal nostro server, che usa il token API del proprietario; serve solo l'accesso con Discord. I prezzi restano salvati per 6 ore e il pulsante *Aggiorna* li richiede di nuovo; il listino Cardmarket si riscarica al massimo una volta al giorno. CardNexus non c'è ancora.

**Contatore di vita** (pulsante col cuore nella lista dei mazzi): due giocatori, «Io» in basso (azzurro) e «Te» in alto (arancione), rivolto verso l'avversario, pensato per essere tenuto da una persona sola. Tocca a sinistra o a destra del numero per −1/+1; la vita non supera 20; a 0 il giocatore è a *Death's Door* (compare la sagoma di un corvo sul trespolo) e la vita non cambia più. Mentre si tocca, sopra il numero compare il conto dei tocchi di fila (es. −7), finché la variazione non entra nello storico. Il mana si conta a mano, solo nella propria metà («Io»): si legge come sulle carte, il corrente in un cerchio pieno, poi «/» e il totale dei siti in un cerchio vuoto, ognuno con i suoi − e +. Il corrente può superare il totale; cambiando il totale cambia anche il corrente della stessa quantità e *Reset* riporta il corrente al totale. Tenendo premuto + o − il cambiamento si ripete. Nella barra al centro: *Annulla* (la freccia) toglie l'ultima voce dello storico, di chiunque sia (anche una variazione ancora in corso), anche da Death's Door, ma non i tocchi sul mana; *Schermo acceso/auto* evita che lo schermo si oscuri mentre il contatore è aperto (è la stessa opzione delle Impostazioni); l'icona dello storico apre quello unico, dal più recente, con l'ora; una variazione entra nello storico quando la vita sta ferma per un secondo e mezzo, così i tocchi ravvicinati sono una voce sola con la differenza netta (es. −3; se tornano al punto di partenza non resta nulla); nel menu «…» ci sono *Nuova partita* e *Capovolgi l'avversario*, da togliere se vuoi leggere dritta anche la sua metà. La partita resta salvata sul telefono, slegata dai mazzi e non sincronizzata.

**Orologio da scacchi** (facoltativo, spento di serie: *Orologio* nel menu «…» del contatore o nelle Impostazioni): al posto dei nomi compaiono due fasce con il tempo di ogni giocatore, di serie 20 minuti con 10 secondi di incremento (da 5 a 90 minuti, incremento fino a 60 secondi o nessuno). Si tocca la fascia di chi comincia; poi chi gioca tocca la sua, quella colorata, per passare il turno e ricevere l'incremento. La pausa è nella barra al centro; da fermo, il tempo riparte per il giocatore di cui si tocca la fascia, così si corregge anche un turno passato per sbaglio (l'incremento già dato resta). Sotto il minuto la fascia di chi gioca diventa rossa; a tempo finito il telefono vibra e l'orologio si ferma fino a *Nuova partita*, ma vita e mana si usano ancora. Il tempo scorre anche con l'app in background o il contatore chiuso (senza avviso): se vi fermate, mettete in pausa. Tempo e incremento cambiati a partita cominciata valgono dalla prossima; *Annulla* e lo storico non riguardano l'orologio.

Non è distribuita: ognuno la compila e la installa dal proprio Mac, con un Apple ID anche gratuito.

1. Serve Xcode, un iPhone con iOS 18 e la *Modalità sviluppatore* attiva (Impostazioni ▸ Privacy e sicurezza).
2. Copia `iPhone/Config/Local.xcconfig.example` in `iPhone/Config/Local.xcconfig` e metti il tuo *Team* e un prefisso del bundle id **tutto tuo** (con l'account gratuito due persone non possono usare lo stesso).
3. Apri `iPhone/DeckBuilderPhone.xcodeproj`, scegli il tuo iPhone e premi Esegui (alla prima volta, sul telefono: Impostazioni ▸ Generali ▸ VPN e gestione dispositivo ▸ fidati del tuo profilo).
4. Nelle impostazioni dell'app premi *Accedi con Discord* (come sul Mac): i mazzi arrivano con la sincronizzazione.

Con l'account gratuito l'app **scade dopo 7 giorni**: va reinstallata. Non ha aggiornamenti automatici.

**Rinnovo automatico dal Mac.** Dopo la prima installazione con il cavo, in Xcode (*Window ▸ Devices and Simulators*) spunta *Connect via network* per il telefono. Poi lancia una volta `./iPhone/scripts/install-agent.sh`: ogni 6 ore (e ad ogni accesso) il Mac guarda se la firma installata (contata da quando è nato il profilo, non dall'installazione) ha più di 4 giorni e, se l'iPhone è raggiungibile (stessa rete Wi-Fi, sbloccato o in carica), ricompila e reinstalla con un profilo di firma nuovo, ripartendo dai 7 giorni. Se al Mac sono abbinati più iPhone, scrivi in `iPhone/Config/Local.xcconfig` quale usare (`DEVICE_ID = <UDID>`). Se qualcosa non va (telefono non trovato con la firma a 5 giorni dalla scadenza, compilazione o installazione non riuscite) arriva una notifica sul Mac con il pulsante **Riprova**, che rilancia subito la reinstallazione; a fine tentativo ne arriva un'altra con l'esito. Le notifiche vengono da una piccola app (`iPhone/scripts/notifier`) compilata la prima volta: autorizzala in Impostazioni di Sistema ▸ Notifiche ▸ *Deck Builder per iPhone*, meglio con stile *Avvisi* così resta a schermo. `FORCE=1 ./iPhone/scripts/reinstall.sh` rinnova subito, `TEST_NOTIFY=1 ./iPhone/scripts/reinstall.sh` manda una notifica di prova; `./iPhone/scripts/install-agent.sh --remove` toglie l'agente. Log in `~/Library/Logs/DeckBuilderPhone/`. Non è garantito: il Mac deve essere acceso (non in stop) e il telefono sulla stessa rete almeno una volta ogni pochi giorni.

Se il telefono risponde in rete ma Xcode lo dà *unavailable*, lo script riavvia da solo i servizi di Xcode per i dispositivi (`CoreDeviceService` e `remotepairingd`) e riprova.

**Se il Mac non trova il telefono in Wi-Fi** (nell'elenco di Xcode risulta *unavailable* e lo script segnala «non raggiungibile»): sblocca l'iPhone e tieni lo schermo acceso; controlla che sia sulla stessa rete del Mac, senza rete ospite, ripetitore che isola i dispositivi o VPN; altrimenti collegalo con il cavo, che funziona sempre. Un telefono a riposo risulta «disconnected»: è normale, il collegamento si riapre da solo.

La voce *Modalità sviluppatore* sul telefono compare solo dopo che Xcode lo ha visto collegato. Con l'account gratuito il prefisso del bundle id deve essere diverso per ognuno e le app installate così sono al massimo 3 per dispositivo. Le immagini si scaricano al primo uso, come sul Mac.

## Web app

Per chi non ha un Mac c'è un sito (`web/`) con le funzioni dell'app Mac e gli stessi mazzi: si entra con l'account Discord
abilitato.

- **Senza connessione**: dopo la prima visita si apre anche senza rete. Le modifiche restano nel browser e si sincronizzano al
  ritorno della rete; si vedono solo le immagini già viste. Accesso, Play Sorcery Online e sincronizzazione chiedono la rete.
- **Versioni nuove**: quando ce n'è una compare un avviso; *Aggiorna* ricarica la pagina.
- **Esci** toglie i mazzi e le copie di riserva da quel browser; restano nell'account.
- Differenze dal Mac: niente import dal link di Curiosa (si incolla la lista) e niente cartella locale delle immagini.

## Sincronizzazione

I mazzi si sincronizzano con la tabella DynamoDB del repository [deck-builder-infra](https://github.com/MarcoAlessandroRiggio/deck-builder-infra). È facoltativa: senza account l’app lavora solo in locale.

1. Chiedi al proprietario di abilitare il tuo account Discord (gli serve il tuo *ID utente*: in Discord, Impostazioni ▸ Avanzate ▸ *Modalità sviluppatore*, poi tasto destro sul tuo nome ▸ *Copia ID utente*).
2. Nelle Impostazioni (⌘,), sotto *Sincronizzazione*, premi *Accedi con Discord* e autorizza. La sessione resta nel Portachiavi e si rinnova da sola. Le vecchie chiavi AWS non valgono più: chi le usava accede con Discord dallo stesso punto e ritrova i suoi mazzi. Se su questo dispositivo ci sono i mazzi di un altro utente, l'app chiede conferma prima di caricarli nello spazio di chi accede.

- I mazzi sono **personali** finché non scegli un team in *Condividi con* dal menu sul mazzo (la voce c'è se fai parte di almeno un team). Un mazzo sta in un team solo: per averlo in due, duplicalo. Lo vedono, modificano ed eliminano tutti i membri, e accanto al mazzo c'è il nome del team.
- Chi esce da un team perde i suoi mazzi da tutti i dispositivi entro un'ora circa (ne resta una copia in *Recupera mazzo*); al team restano. I mazzi condivisi con **tutti** prima dei team restano così finché non li sposti; non se ne possono aggiungere.
- I **team** li gestisce il *Grandmaster* dal Mac (barra laterale ▸ Strumenti ▸ *Team*): nome, membri, eliminazione di quelli senza mazzi. Gli altri utenti sono *Apprendice*; il proprio ruolo si legge nelle Impostazioni.
- L’allineamento avviene all’avvio, tornando all’app, pochi secondi dopo una modifica e con ⌘R.
- Se lo stesso mazzo cambia in due posti, **vince la modifica più recente** e l’altra va persa.
- Un mazzo eliminato altrove finisce nel Cestino.
- Con l'app aperta le modifiche fatte altrove arrivano da sole in pochi secondi (*Aggiornamenti in tempo reale* nelle
  Impostazioni). Su iPhone solo in primo piano: riaprendola si allinea subito. Se due persone cambiano lo stesso mazzo condiviso
  quasi insieme vince la modifica più recente.
- Se la tabella non accetta un mazzo (per esempio con note lunghissime) l’app dice quale; gli altri si sincronizzano lo stesso.
- Se qualcosa non va, Impostazioni ▸ *Esporta registro…* (Mac e iPhone) salva un file di testo con avvii ed errori, senza password né token, da mandare a chi ti aiuta. L'app non lo invia mai da sola.
- Prima di sostituire o eliminare un mazzo l’app ne mette da parte una copia (le ultime 10 per mazzo): si ritrovano sul Mac in File ▸ “Recupera mazzo…” e su iPhone nelle Impostazioni, e si recuperano come nuovo mazzo personale.
- Per tenere una copia altrove: File ▸ *Esporta tutti i mazzi…* (su iPhone nelle Impostazioni) salva in un file tutti i mazzi con le loro versioni. *Ripristina da un archivio…* rimette quelli che mancano, come mazzi personali nuovi, e non cambia quelli che hai già.
- Se macOS chiede di leggere il Portachiavi, scegli *Consenti sempre*: vale anche per le versioni successive.

## Play Sorcery Online

Con un account PSO collegato i mazzi si caricano dall'app, con la [Deck API](https://playsorcery.online/developers). Serve l'accesso con Discord (vedi *Sincronizzazione*) e una versione dell'app con il server PSO configurato.

1. Impostazioni (⌘,) ▸ *Collega account PSO…*: si accede a PSO nel browser e si autorizza. Si possono collegare più account, ognuno con il suo Discord. Finché PSO non approva l'app per tutti, si collega solo l'account di chi l'ha registrata.
2. Mazzo ▸ *Carica su Play Sorcery Online*: per ogni account si vede lo stato del mazzo. *Carica* lo crea (privato), *Aggiorna* lo allinea; *Collega a…* usa un mazzo che c'è già su PSO.
3. Se il mazzo è cambiato su PSO, l'app chiede: *Sovrascrivi PSO* oppure *Porta qui* (restano Maybeboard, tag e note; si può annullare).
4. File ▸ *Importa da Play Sorcery Online* aggiunge all'app un mazzo che è solo su PSO.

Niente parte da solo, ed eliminare un mazzo nell'app non lo elimina da PSO. PSO non ha Maybeboard, tag e note; le stampe scelte là si conservano, ma una carta foil potrebbe tornare normale dopo un aggiornamento.

Senza account collegato resta il caricamento manuale: copia la lista e incollala in *Import a deck*; per ogni etichetta aggiunta nelle Impostazioni l'app ricorda se la versione caricata è aggiornata. Importare di nuovo una lista di testo dovrebbe creare una copia del mazzo su PSO, non aggiornare quello esistente.

## Struttura

- `Sources/DeckCore`: modello, catalogo, liste, statistiche, salvataggio, accesso con Discord, client AWS e sincronizzazione (testato, senza interfaccia).
- `Sources/DeckBuilder`: interfaccia SwiftUI per Mac.
- `iPhone`: progetto Xcode dell'app per iPhone (dipende da `DeckCore`).

Per chi sviluppa (anche agenti): regole, vincoli e trappole note sono in [AGENTS.md](AGENTS.md).

## Da fare

- Sezione Analytics (dati PSO in sola lettura, chiave nel Portachiavi, citando PSO).
- Sincronizzazione con PSO anche dall'app per iPhone.
