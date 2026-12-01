/// Altezze dei riquadri Atlas, Collection e Maybeboard nella colonna destra dell'elenco.
public enum ZoneHeights {
    /// Atlas e Collection hanno la precedenza e, se lo spazio non basta, se lo dividono alla pari
    /// (chi ne chiede meno cede l'avanzo all'altro). Il Maybeboard prende quello che resta.
    /// Nessun riquadro scende sotto `minimum`, finché c'è posto per tutti e tre.
    public static func share(
        _ available: Double, atlas: Double, collection: Double, minimum: Double
    ) -> (atlas: Double, collection: Double, maybeboard: Double) {
        let rest = available - 3 * minimum
        guard rest > 0 else {
            let third = max(0, available / 3)
            return (third, third, third)
        }
        let first = max(0, atlas - minimum)
        let second = max(0, collection - minimum)
        var extra = (first, second)
        if first + second > rest {
            let half = rest / 2
            if first <= half {
                extra = (first, rest - first)
            } else if second <= half {
                extra = (rest - second, second)
            } else {
                extra = (half, half)
            }
        }
        return (minimum + extra.0, minimum + extra.1, minimum + rest - extra.0 - extra.1)
    }
}
