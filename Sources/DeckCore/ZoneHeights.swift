/// Altezze di Collection e Maybeboard, impilati nella terza colonna dell'elenco.
public enum ZoneHeights {
    /// La Collection ha la precedenza: prende ciò che le serve e il Maybeboard il resto,
    /// ma nessuno dei due scende sotto `minimum`, finché c'è posto per tutti e due.
    public static func share(
        _ available: Double, collection: Double, minimum: Double
    ) -> (collection: Double, maybeboard: Double) {
        guard available > 2 * minimum else { return (max(0, available / 2), max(0, available / 2)) }
        let height = min(max(collection, minimum), available - minimum)
        return (height, available - height)
    }
}

/// Sezioni dello Spellbook distribuite fra la prima colonna e la seconda.
public enum ColumnFlow {}

extension ColumnFlow {
    /// Quante righe di ciascuna sezione stanno nella prima colonna (in ordine). Una sezione che non ci sta tutta si
    /// spezza se restano almeno `minimumRows` righe; altrimenti passa intera nella colonna dopo. La prima sezione
    /// resta sempre, almeno con una riga. `rows` sono le righe delle sezioni; l'intestazione pesa `overhead`.
    public static func split(
        rows: [Int], capacity: Double, minimumRows: Int = 3,
        rowHeight: Double = ZoneHeights.rowHeight, overhead: Double = ZoneHeights.sectionOverhead
    ) -> [Int] {
        var taken: [Int] = []
        var used = 0.0
        for (index, count) in rows.enumerated() {
            let whole = overhead + rowHeight * Double(count)
            if used + whole <= capacity {
                taken.append(count)
                used += whole
                continue
            }
            let fits = Int((capacity - used - overhead) / rowHeight)
            if index == 0 { taken.append(min(max(fits, 1), count)) } else if fits >= minimumRows { taken.append(min(fits, count)) }
            break
        }
        return taken
    }
}

extension ZoneHeights {
    /// Divide `available` fra due riquadri impilati: se i contenuti ci stanno entrambi, il primo prende il suo;
    /// se no, lo spazio segue le dimensioni dei contenuti, ma nessuno scende sotto `minimum`.
    public static func stack(_ available: Double, first: Double, second: Double, minimum: Double) -> Double {
        guard available > 2 * minimum else { return max(0, available / 2) }
        if first + second <= available { return first }
        let proportional = available * first / max(first + second, 1)
        return min(max(proportional, minimum), available - minimum)
    }
}
