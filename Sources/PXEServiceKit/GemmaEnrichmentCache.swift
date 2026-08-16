import CryptoKit
import Foundation
import PXECore

/// Bounded on-disk cache of validated Gemma verdicts, keyed by the evidence
/// bundle fingerprint plus the scanner/prompt/policy/model identities. A
/// verdict is only ever reused for the exact same ISO evidence and the exact
/// same model, so a model swap or a scanner/prompt/policy change invalidates
/// naturally. The cache is advisory: absence, corruption, or write failures
/// degrade to re-running the classifier.
public struct GemmaEnrichmentCache: Sendable {
    public static let schemaVersion = 1
    public static let defaultCapacity = 64

    private let url: URL
    private let capacity: Int
    private let lock = NSLock()

    public init(url: URL, capacity: Int = GemmaEnrichmentCache.defaultCapacity) {
        self.url = url
        self.capacity = max(1, capacity)
    }

    /// Stable cache key for a bundle + model identity. Nil when caching is
    /// disabled (no model identity, e.g. absent payload or a test double).
    public static func key(
        for bundle: ISOEvidenceBundle,
        modelIdentity: String?
    ) -> String? {
        guard let modelIdentity else { return nil }
        let fingerprint = sha256Hex(canonicalJSON(of: bundle))
        let payload: [String: String] = [
            "isoFingerprint": fingerprint,
            "scannerSchemaVersion": String(GemmaEnrichmentEnvelope.currentScannerSchemaVersion),
            "promptVersion": String(GemmaEnrichmentEnvelope.currentPromptVersion),
            "policyVersion": String(GemmaEnrichmentEnvelope.currentPolicyVersion),
            "modelIdentity": modelIdentity,
        ]
        return sha256Hex(canonicalJSON(of: payload))
    }

    public func entry(forKey key: String) -> GemmaEvidenceVerdict? {
        lock.withLock {
            guard var entries = Self.loadEntries(at: url),
                  let verdict = entries.verdicts[key] else { return nil }
            // Refresh recency.
            entries.order.removeAll { $0 == key }
            entries.order.append(key)
            try? Self.write(entries, to: url)
            return verdict
        }
    }

    public func store(_ verdict: GemmaEvidenceVerdict, forKey key: String) {
        lock.withLock {
            var entries = Self.loadEntries(at: url) ?? Entries()
            if entries.verdicts[key] == nil {
                entries.order.append(key)
            }
            entries.verdicts[key] = verdict
            while entries.order.count > capacity {
                let oldest = entries.order.removeFirst()
                entries.verdicts.removeValue(forKey: oldest)
            }
            try? Self.write(entries, to: url)
        }
    }

    private struct Entries: Codable {
        var schemaVersion: Int = GemmaEnrichmentCache.schemaVersion
        var order: [String] = []
        var verdicts: [String: GemmaEvidenceVerdict] = [:]
    }

    private static func loadEntries(at url: URL) -> Entries? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        guard let entries = try? JSONDecoder().decode(Entries.self, from: data),
              entries.schemaVersion == schemaVersion else { return nil }
        return entries
    }

    private static func write(_ entries: Entries, to url: URL) {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        let directory = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let temporary = url.appendingPathExtension("tmp")
        guard (try? data.write(to: temporary, options: .atomic)) != nil else { return }
        try? FileManager.default.replaceItemAt(url, withItemAt: temporary)
    }

    private static func canonicalJSON<T: Encodable>(of value: T) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(value)) ?? Data()
    }

    private static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
