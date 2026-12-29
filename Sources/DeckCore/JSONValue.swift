import Foundation

/// Un valore JSON qualunque. Serve a conservare i campi di un mazzo che questa versione dell'app non conosce
/// (scritti da una più recente), così salvandolo non si perdono.
public enum JSONValue: Codable, Hashable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if value.decodeNil() {
            self = .null
        } else if let bool = try? value.decode(Bool.self) {
            self = .bool(bool)
        } else if let number = try? value.decode(Double.self) {
            self = .number(number)
        } else if let string = try? value.decode(String.self) {
            self = .string(string)
        } else if let array = try? value.decode([JSONValue].self) {
            self = .array(array)
        } else {
            self = .object(try value.decode([String: JSONValue].self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .null: try value.encodeNil()
        case .bool(let bool): try value.encode(bool)
        case .number(let number): try value.encode(number)
        case .string(let string): try value.encode(string)
        case .array(let array): try value.encode(array)
        case .object(let object): try value.encode(object)
        }
    }
}

// MARK: Campi sconosciuti

private struct AnyKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

extension Decoder {
    /// I campi dell'oggetto che non sono fra quelli conosciuti.
    func unknownFields(besides known: [String]) throws -> [String: JSONValue] {
        let all = try container(keyedBy: AnyKey.self)
        var fields: [String: JSONValue] = [:]
        for key in all.allKeys where !known.contains(key.stringValue) {
            fields[key.stringValue] = try all.decode(JSONValue.self, forKey: key)
        }
        return fields
    }
}

extension Encoder {
    /// Li riscrive accanto a quelli conosciuti.
    func encode(unknownFields: [String: JSONValue]) throws {
        var values = container(keyedBy: AnyKey.self)
        for (key, value) in unknownFields { try values.encode(value, forKey: AnyKey(stringValue: key)) }
    }
}
