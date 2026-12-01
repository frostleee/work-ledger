import Foundation

/// A store for a single local ledger. Atomic replacement protects the previous snapshot on save failure.
public struct LedgerStore: Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// Missing data starts a new ledger; unreadable or damaged data is never treated as empty.
    public func load() throws -> Ledger {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return Ledger()
        }
        return try JSONDecoder().decode(Ledger.self, from: data)
    }

    public func save(_ ledger: Ledger) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let bytes = try encoder.encode(ledger)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: url, options: .atomic)
    }
}
