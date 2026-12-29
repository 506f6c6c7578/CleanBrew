import NucleusCore

struct Output {
    let isJSON: Bool

    func write(_ json: @autoclosure () -> JSONField, text: () -> Void) throws {
        if isJSON { print(try json().document()) } else { text() }
    }

    func list<Item>(_ items: [Item], empty: String? = nil, columns: (Item) -> [String], json: (Item) -> [String: JSONField]) throws {
        try write(.list(items.map { .object(json($0)) })) {
            for item in items { Terminal.printColumns(columns(item)) }
            if items.isEmpty, let empty { print(empty) }
        }
    }
}
