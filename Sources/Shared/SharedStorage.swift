import Foundation
import OSLog
import MemoCardCore

/// Central nil-safe storage manager shared between the main MemoCard app and WidgetKit extension.
/// Resolves App Group IDs in priority order:
/// 1. Explicit Info.plist `AppGroupIdentifier` (when injected via CI Secrets)
/// 2. Auto-discovered from `embedded.mobileprovision` (in Bundle.main or parent .app for extensions)
/// 3. Graceful fallback to private Application Support sandbox (never force-unwraps or crashes).
public final class SharedStorage: @unchecked Sendable {
    public static let shared = SharedStorage()

    private let logger = Logger(subsystem: "com.memocard.app", category: "SharedStorage")
    private let fileManager = FileManager.default
    private let lock = NSRecursiveLock()

    private let snapshotFilename = "widget-snapshot.json"
    private let mutationsFilename = "pending-widget-mutations.json"
    private let stateFilename = "widget-state.json"
    private let filterFilename = "widget-filter.json"

    private var cachedResolvedGroupID: String?
    private var didResolveGroupID = false

    private init() {}

    /// Configured App Group identifier from Info.plist (if injected at CI time).
    public var infoPlistAppGroupID: String? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "AppGroupIdentifier") as? String else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("$(") else {
            return nil
        }
        return trimmed
    }

    /// Resolves the first usable App Group container ID authorized at runtime, checking Info.plist first
    /// and then embedded.mobileprovision (so sideloaded builds with App Group profiles work automatically).
    public var activeAppGroupID: String? {
        lock.lock()
        defer { lock.unlock() }
        if didResolveGroupID {
            return cachedResolvedGroupID
        }
        didResolveGroupID = true

        var candidates: [String] = []
        if let explicit = infoPlistAppGroupID {
            candidates.append(explicit)
        }
        candidates.append(contentsOf: discoverAppGroupsFromProvisioningProfiles())

        var seen = Set<String>()
        for groupID in candidates where seen.insert(groupID).inserted {
            if fileManager.containerURL(forSecurityApplicationGroupIdentifier: groupID) != nil {
                cachedResolvedGroupID = groupID
                logger.info("Resolved active App Group container: \(groupID, privacy: .public)")
                return groupID
            }
        }
        cachedResolvedGroupID = nil
        return nil
    }

    /// True only when the runtime actually has write access to a shared App Group container.
    public var isUsingAppGroup: Bool {
        activeAppGroupID != nil
    }

    /// Human-readable status displayed in Settings -> Diagnostics.
    public var storageStatusSummary: String {
        if let groupID = activeAppGroupID {
            let source = (groupID == infoPlistAppGroupID) ? "CI 注入" : "证书自动发现"
            return "App Group 已启用（\(source)：\(groupID)）"
        }
        return "私有沙箱模式（未检测到可用 App Group 容器）"
    }

    /// Root directory for shared widget snapshot, thumbnails, filter config, and pending mutations.
    public var rootDirectoryURL: URL {
        let baseURL: URL
        if let groupID = activeAppGroupID,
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

    // MARK: - Widget Filter Config

    public func loadWidgetFilterConfig() -> WidgetFilterConfig {
        lock.lock()
        defer { lock.unlock() }
        let url = rootDirectoryURL.appendingPathComponent(filterFilename)
        guard let data = try? Data(contentsOf: url),
              let config = try? JSONDecoder().decode(WidgetFilterConfig.self, from: data) else {
            return WidgetFilterConfig()
        }
        return config
    }

    public func saveWidgetFilterConfig(_ config: WidgetFilterConfig) {
        lock.lock()
        defer { lock.unlock() }
        let url = rootDirectoryURL.appendingPathComponent(filterFilename)
        if let data = try? JSONEncoder().encode(config) {
            try? data.write(to: url, options: [.atomic])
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

    private func discoverAppGroupsFromProvisioningProfiles() -> [String] {
        var profileURLs: [URL] = []
        if let ownProfile = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision") {
            profileURLs.append(ownProfile)
        }
        // When running inside PlugIns/MemoCardWidget.appex, also check the host .app's embedded.mobileprovision.
        let bundleURL = Bundle.main.bundleURL
        if bundleURL.pathExtension == "appex" {
            let hostAppURL = bundleURL.deletingLastPathComponent().deletingLastPathComponent()
            let hostProfile = hostAppURL.appendingPathComponent("embedded.mobileprovision")
            if fileManager.fileExists(atPath: hostProfile.path) {
                profileURLs.append(hostProfile)
            }
        }

        var discovered: [String] = []
        for url in profileURLs {
            if let data = try? Data(contentsOf: url) {
                discovered.append(contentsOf: ProvisioningProfileParser.extractAppGroups(from: data))
            }
        }
        return discovered
    }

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
