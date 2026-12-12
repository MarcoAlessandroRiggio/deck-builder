# Changelog

Le modifiche che l'utente vede (e quelle importanti per chi sviluppa), dalla più recente. Le regole sono in
`AGENTS.md` ▸ *Iniziative e changelog*.

La versione è `0.1.N`, dove `N` è il numero della corsa della CI che pubblica la release `build-N` (push su `main`).
Finché il numero non è noto, le voci stanno sotto *Non rilasciato*; chi pubblica la release rinomina la sezione in
`## 0.1.N — AAAA-MM-GG`.

Categorie: **Aggiunto**, **Cambiato**, **Corretto**, **Tolto**; indica se riguarda Mac, iPhone o entrambi.

## Non rilasciato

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
