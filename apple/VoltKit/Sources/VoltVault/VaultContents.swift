import Foundation

extension VaultSession {
    public struct Entry: Equatable, Sendable {
        public let id: UUID
        public let item: Item

        /// True if the name, username, a URL or a tag contains `query`, ignoring case and accents,
        /// and, with `tag`, the item carries it.
        public func matches(_ query: String, tag: String? = nil) -> Bool {
            let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
            if let tag,
                !item.tags.contains(where: { $0.compare(tag, options: options) == .orderedSame })
            {
                return false
            }
            let fields = [item.name, item.username ?? ""] + item.urls + item.tags
            return query.isEmpty || fields.contains { $0.range(of: query, options: options) != nil }
        }
    }

    public struct Contents: Equatable, Sendable {
        /// Sorted by name.
        public let entries: [Entry]
        /// Items that do not decrypt: tampered with or damaged.
        public let corrupted: [UUID]
    }
}

extension VaultSession {
    public func contents() throws -> Contents {
        let keys = try requireKeys()
        var entries: [Entry] = []
        var corrupted: [UUID] = []
        for stored in try store.items() where !stored.isDeleted {
            do {
                entries.append(Entry(id: stored.id, item: try keys.open(stored)))
            } catch {
                corrupted.append(stored.id)
            }
        }
        entries.sort { $0.item.name.localizedStandardCompare($1.item.name) == .orderedAscending }
        return Contents(entries: entries, corrupted: corrupted)
    }

    /// Entries whose name, username, URL or tag contains `query`, ignoring case and accents.
    /// With `tag`, only entries carrying it. Runs in memory: no index is stored.
    public func search(_ query: String, tag: String? = nil) throws -> [Entry] {
        try contents().entries.filter { $0.matches(query, tag: tag) }
    }

    /// Tags in use, sorted.
    public func tags() throws -> [String] {
        let all = try contents().entries.flatMap(\.item.tags)
        return Set(all).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}
