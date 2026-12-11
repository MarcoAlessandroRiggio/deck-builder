import Foundation

/// Lista testuale `quantità nome`, il formato accettato da "Import a deck" di Play Sorcery Online:
/// Avatar e mazzo principale entrano nel mazzo, il sideboard va nella Collection,
/// il maybeboard viene ignorato.
public enum Decklist {
    public static func export(_ deck: Deck, catalog: CardCatalog) -> String {
        func lines(_ zone: Zone) -> [String] {
            deck.entries.filter { $0.zone == zone }
                .map { (name: catalog[$0.card]?.name ?? $0.card, count: $0.count) }
                .sorted { $0.name < $1.name }
                .map { "\($0.count) \($0.name)" }
        }
        var blocks: [String] = []
        let main = lines(.avatar) + lines(.spellbook) + lines(.atlas)
        if !main.isEmpty { blocks.append(main.joined(separator: "\n")) }
        let side = lines(.collection)
        if !side.isEmpty { blocks.append((["Sideboard"] + side).joined(separator: "\n")) }
        return blocks.joined(separator: "\n\n")
    }

    /// Impronta della lista: cambia solo se cambia ciò che verrebbe caricato.
    public static func fingerprint(_ deck: Deck, catalog: CardCatalog) -> String {
        hash(export(deck, catalog: catalog))
    }

    /// FNV-1a: stabile fra un avvio e l'altro, a differenza di Hasher.
    static func hash(_ text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3
        }
        return String(hash, radix: 16)
    }

    public struct ImportResult: Sendable {
        public var deck: Deck
        public var unknown: [String]
    }

    public static func parse(_ text: String, name: String, catalog: CardCatalog) -> ImportResult {
        var deck = Deck(name: name)
        var unknown: [String] = []
        var section: Zone?  // nil = mazzo principale, zona dedotta dalla carta

        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("//") { continue }

            var count = 1
            var cardName = line
            var hasCount = false
            if let match = line.wholeMatch(of: /(\d{1,3})\s*[xX]?\s+(.+)/), let n = Int(match.1) {
                count = n
                cardName = String(match.2)
                hasCount = true
            }

            if let card = catalog.card(named: cardName) {
                guard count > 0 else { continue }
                let natural = Zone.natural(for: card)
                deck.add(card, to: section ?? natural, count: count)
            } else if !hasCount, let header = header(line) {
                section = header.zone
            } else {
                unknown.append(line)
            }
        }
        return ImportResult(deck: deck, unknown: unknown)
    }

    /// Riconosce intestazioni come "Sideboard", "Atlas (30)" o "Spellbook:".
    private static func header(_ line: String) -> (zone: Zone?, Void)? {
        let title = CardCatalog.normalize(line.replacing(/\(\d+\)/, with: ""))
        switch title {
        case "sideboard", "collection": return (.collection, ())
        case "maybeboard", "maybe": return (.maybeboard, ())
        case "avatar", "spellbook", "atlas", "sites", "site", "deck", "main", "main deck", "mainboard",
             "minion", "minions", "magic", "magics", "aura", "auras", "artifact", "artifacts":
            return (nil, ())
        default: return nil
        }
    }
}
