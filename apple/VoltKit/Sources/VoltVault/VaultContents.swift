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
