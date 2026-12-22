import Foundation
import OSLog
import MemoCardCore

/// Central nil-safe storage manager shared between the main MemoCard app and WidgetKit extension.
/// Resolves the App Group container dynamically from Info.plist and gracefully degrades to
/// the private Application Support sandbox if App Groups are unavailable (e.g. wildcard or no-widget build).
public final class SharedStorage: @unchecked Sendable {
    public static let shared = SharedStorage()

    private let logger = Logger(subsystem: "com.memocard.app", category: "SharedStorage")
    private let fileManager = FileManager.default
    private let lock = NSLock()

    private let snapshotFilename = "widget-snapshot.json"
    private let mutationsFilename = "pending-widget-mutations.json"
    private let stateFilename = "widget-state.json"

    private init() {}

    /// Configured App Group identifier from Info.plist (injected at CI time via Secrets or empty).
    public var configuredAppGroupID: String? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "AppGroupIdentifier") as? String else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("$(") else {
            return nil
        }
        return trimmed
    }

    /// True only when the runtime actually has write access to the App Group shared container.
    public var isUsingAppGroup: Bool {
        guard let groupID = configuredAppGroupID else { return false }
        return fileManager.containerURL(forSecurityApplicationGroupIdentifier: groupID) != nil
    }

    /// Human-readable status displayed in Settings -> Diagnostics.
    public var storageStatusSummary: String {
        if let groupID = configuredAppGroupID,
           fileManager.containerURL(forSecurityApplicationGroupIdentifier: groupID) != nil {
            return "App Group 共享容器已启用（\(groupID)）"
        }
        return "私有沙箱降级模式（未启用或证书未授权 App Groups）"
    }

    /// Root directory for shared widget snapshot, thumbnails, and pending mutations.
    public var rootDirectoryURL: URL {
        let baseURL: URL
        if let groupID = configuredAppGroupID,
           let groupURL = fileManager.containerURL(forSecurityApplicationGroupIdentifier: groupID) {
            baseURL = groupURL.appendingPathComponent("MemoCardShared", isDirectory: true)
        } else {
            let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fileManager.temporaryDirectory
            baseURL = support.appendingPathComponent("MemoCardShared", isDirectory: true)
        }
        ensureDirectory(baseURL)
        return baseURL
    }

    /// Directory holding downscaled JPEG thumbnails safe for WidgetKit memory limits.
    public var widgetThumbnailsDirectoryURL: URL {
        let url = rootDirectoryURL.appendingPathComponent("WidgetThumbnails", isDirectory: true)
        ensureDirectory(url)
        return url
    }

    public func widgetThumbnailURL(filename: String) -> URL {
        widgetThumbnailsDirectoryURL.appendingPathComponent(filename)
    }

    // MARK: - Widget Snapshot

    public func loadWidgetSnapshot() -> WidgetSnapshot {
        lock.lock()
        defer { lock.unlock() }
        let url = rootDirectoryURL.appendingPathComponent(snapshotFilename)
        guard let data = try? Data(contentsOf: url) else {
            return WidgetSnapshot()
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(WidgetSnapshot.self, from: data)) ?? WidgetSnapshot()
    }

    public func saveWidgetSnapshot(_ snapshot: WidgetSnapshot) {
        lock.lock()
        defer { lock.unlock() }
        let url = rootDirectoryURL.appendingPathComponent(snapshotFilename)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        do {
            let data = try encoder.encode(snapshot)
            try data.write(to: url, options: [.atomic])
        } catch {
            logger.error("Failed to write widget snapshot: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Widget Rotation Offset

    private struct WidgetRotationState: Codable {
        var offsets: [String: Int] = [:]
    }

    public func rotationOffset(for key: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return loadStateUnlocked().offsets[key] ?? 0
    }

    @discardableResult
    public func advanceRotationOffset(for key: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        var state = loadStateUnlocked()
        let next = (state.offsets[key] ?? 0) + 1
        state.offsets[key] = next
        saveStateUnlocked(state)
        return next
    }

    // MARK: - Pending Widget Mutations (e.g. Mark Mastered from Home Screen)

    public func recordMasteredFromWidget(cardID: UUID) {
        lock.lock()
        defer { lock.unlock() }

        // 1. Immediately update the snapshot so the widget advances on the next timeline tick.
        let snapURL = rootDirectoryURL.appendingPathComponent(snapshotFilename)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: snapURL),
           var snapshot = try? decoder.decode(WidgetSnapshot.self, from: data) {
            snapshot.markCardMasteredLocally(cardID: cardID)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            if let encoded = try? encoder.encode(snapshot) {
                try? encoded.write(to: snapURL, options: [.atomic])
            }
        }

        // 2. Append pending mutation for main app SwiftData reconciliation.
        var mutations = loadMutationsUnlocked()
        if !mutations.contains(where: { $0.cardID == cardID && $0.action == .markMastered }) {
            mutations.append(PendingWidgetMutation(cardID: cardID, action: .markMastered))
            saveMutationsUnlocked(mutations)
        }
    }

    public func consumePendingMutations() -> [PendingWidgetMutation] {
        lock.lock()
        defer { lock.unlock() }
        let mutations = loadMutationsUnlocked()
        if !mutations.isEmpty {
            saveMutationsUnlocked([])
        }
        return mutations
    }

    // MARK: - Private Helpers

    private func loadStateUnlocked() -> WidgetRotationState {
        let url = rootDirectoryURL.appendingPathComponent(stateFilename)
        guard let data = try? Data(contentsOf: url),
              let state = try? JSONDecoder().decode(WidgetRotationState.self, from: data) else {
            return WidgetRotationState()
        }
        return state
    }

    private func saveStateUnlocked(_ state: WidgetRotationState) {
        let url = rootDirectoryURL.appendingPathComponent(stateFilename)
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: url, options: [.atomic])
        }
    }

    private func loadMutationsUnlocked() -> [PendingWidgetMutation] {
        let url = rootDirectoryURL.appendingPathComponent(mutationsFilename)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: url),
              let list = try? decoder.decode([PendingWidgetMutation].self, from: data) else {
            return []
        }
        return list
    }

    private func saveMutationsUnlocked(_ list: [PendingWidgetMutation]) {
        let url = rootDirectoryURL.appendingPathComponent(mutationsFilename)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(list) {
            try? data.write(to: url, options: [.atomic])
        }
    }

    private func ensureDirectory(_ url: URL) {
        if !fileManager.fileExists(atPath: url.path) {
            try? fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }
}
