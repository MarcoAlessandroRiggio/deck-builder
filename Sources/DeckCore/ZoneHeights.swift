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
public enum ColumnFlow {
    /// Quante sezioni, a partire dalla prima, stanno in `capacity` senza scorrere; almeno una.
    public static func fitting(_ heights: [Double], capacity: Double) -> Int {
        var used = 0.0
        var count = 0
        for height in heights {
            if count > 0, used + height > capacity { break }
            used += height
            count += 1
        }
        return count
    }
}
