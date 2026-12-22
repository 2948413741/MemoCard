import Foundation

/// Lightweight, WidgetKit-safe representation of a deck for widget configuration pickers.
public struct WidgetDeckSummary: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let name: String
    public let iconName: String

    public init(id: UUID, name: String, iconName: String) {
        self.id = id
        self.name = name
        self.iconName = iconName
    }
}

/// Lightweight, WidgetKit-safe representation of an active review card.
public struct WidgetCardItem: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let title: String
    public let excerpt: String
    public let masteryLevel: MasteryLevel
    public let stickyColor: StickyColor
    public let deckID: UUID?
    public let deckName: String?
    public let tags: [String]
    public let hasSelfTestAnswer: Bool
    public let hasHandwriting: Bool
    public let imageCount: Int
    /// Relative filename inside the shared thumbnails directory (if any image or handwriting thumbnail exists).
    public let thumbnailFilename: String?
    public let updatedAt: Date

    public init(
        id: UUID,
        title: String,
        excerpt: String,
        masteryLevel: MasteryLevel,
        stickyColor: StickyColor,
        deckID: UUID?,
        deckName: String?,
        tags: [String],
        hasSelfTestAnswer: Bool,
        hasHandwriting: Bool,
        imageCount: Int,
        thumbnailFilename: String?,
        updatedAt: Date
    ) {
        self.id = id
        self.title = title
        self.excerpt = excerpt
        self.masteryLevel = masteryLevel
        self.stickyColor = stickyColor
        self.deckID = deckID
        self.deckName = deckName
        self.tags = tags
        self.hasSelfTestAnswer = hasSelfTestAnswer
        self.hasHandwriting = hasHandwriting
        self.imageCount = imageCount
        self.thumbnailFilename = thumbnailFilename
        self.updatedAt = updatedAt
    }
}

/// Sorting mode selectable in WidgetKit configuration.
public enum WidgetSortMode: String, Codable, CaseIterable, Sendable {
    case unfamiliarFirst
    case recentFirst
    case shuffled

    public var title: String {
        switch self {
        case .unfamiliarFirst: return "生疏优先"
        case .recentFirst: return "最近更新"
        case .shuffled: return "随机轮播"
        }
    }
}

/// Serialized JSON payload shared between MemoCard main app and WidgetKit extension.
public struct WidgetSnapshot: Codable, Equatable, Sendable {
    public var generatedAt: Date
    public var activeCount: Int
    public var archivedCount: Int
    public var decks: [WidgetDeckSummary]
    public var activeCards: [WidgetCardItem]

    public init(
        generatedAt: Date = Date(),
        activeCount: Int = 0,
        archivedCount: Int = 0,
        decks: [WidgetDeckSummary] = [],
        activeCards: [WidgetCardItem] = []
    ) {
        self.generatedAt = generatedAt
        self.activeCount = activeCount
        self.archivedCount = archivedCount
        self.decks = decks
        self.activeCards = activeCards
    }

    /// Returns filtered and sorted active cards matching optional deck & mastery filter.
    public func filteredCards(
        deckID: UUID? = nil,
        onlyUnfamiliarOrVague: Bool = false,
        sortMode: WidgetSortMode = .unfamiliarFirst
    ) -> [WidgetCardItem] {
        var result = activeCards.filter { card in
            if card.masteryLevel == .mastered { return false }
            if let deckID, card.deckID != deckID { return false }
            if onlyUnfamiliarOrVague, card.masteryLevel == .familiar { return false }
            return true
        }

        switch sortMode {
        case .unfamiliarFirst:
            result.sort { lhs, rhs in
                if lhs.masteryLevel.reviewPriorityRank != rhs.masteryLevel.reviewPriorityRank {
                    return lhs.masteryLevel.reviewPriorityRank < rhs.masteryLevel.reviewPriorityRank
                }
                return lhs.updatedAt > rhs.updatedAt
            }
        case .recentFirst:
            result.sort { $0.updatedAt > $1.updatedAt }
        case .shuffled:
            // Deterministic daily shuffle order based on UUID hash to avoid flicker across timeline ticks.
            result.sort { lhs, rhs in
                lhs.id.uuidString < rhs.id.uuidString
            }
        }
        return result
    }

    /// Selects the card at the given wrap-around rotation index.
    public func card(
        at offset: Int,
        deckID: UUID? = nil,
        onlyUnfamiliarOrVague: Bool = false,
        sortMode: WidgetSortMode = .unfamiliarFirst
    ) -> WidgetCardItem? {
        let pool = filteredCards(
            deckID: deckID,
            onlyUnfamiliarOrVague: onlyUnfamiliarOrVague,
            sortMode: sortMode
        )
        guard !pool.isEmpty else { return nil }
        let normalized = ((offset % pool.count) + pool.count) % pool.count
        return pool[normalized]
    }

    /// Removes a card that was marked mastered from the widget so the Home Screen reflects archiving immediately.
    public mutating func markCardMasteredLocally(cardID: UUID) {
        let before = activeCards.count
        activeCards.removeAll { $0.id == cardID }
        if activeCards.count < before {
            activeCount = max(0, activeCount - 1)
            archivedCount += 1
            generatedAt = Date()
        }
    }
}

/// Pending mutation recorded by the Widget extension to be reconciled into SwiftData by the main app.
public struct PendingWidgetMutation: Codable, Equatable, Sendable {
    public enum Action: String, Codable, Sendable {
        case markMastered
    }

    public let cardID: UUID
    public let action: Action
    public let timestamp: Date

    public init(cardID: UUID, action: Action = .markMastered, timestamp: Date = Date()) {
        self.cardID = cardID
        self.action = action
        self.timestamp = timestamp
    }
}

/// Image scaling mode for visual-first (image/handwriting) desktop widgets.
public enum WidgetImageFillMode: String, Codable, CaseIterable, Sendable {
    case fit
    case fill

    public var title: String {
        switch self {
        case .fit: return "完整不裁边（边缘融合）"
        case .fill: return "满屏铺满（图库效果）"
        }
    }
}

/// User-configured widget display preferences stored in SharedStorage so StaticConfiguration widgets
/// always render reliably on sideloaded builds while still supporting deck, mastery, and gallery layout options.
public struct WidgetFilterConfig: Codable, Equatable, Sendable {
    public var selectedDeckID: UUID?
    public var onlyUnfamiliarOrVague: Bool
    public var sortMode: WidgetSortMode
    public var imageFillMode: WidgetImageFillMode
    public var showOverlayControlsOnImageCards: Bool

    public init(
        selectedDeckID: UUID? = nil,
        onlyUnfamiliarOrVague: Bool = false,
        sortMode: WidgetSortMode = .unfamiliarFirst,
        imageFillMode: WidgetImageFillMode = .fit,
        showOverlayControlsOnImageCards: Bool = true
    ) {
        self.selectedDeckID = selectedDeckID
        self.onlyUnfamiliarOrVague = onlyUnfamiliarOrVague
        self.sortMode = sortMode
        self.imageFillMode = imageFillMode
        self.showOverlayControlsOnImageCards = showOverlayControlsOnImageCards
    }

    private enum CodingKeys: String, CodingKey {
        case selectedDeckID
        case onlyUnfamiliarOrVague
        case sortMode
        case imageFillMode
        case showOverlayControlsOnImageCards
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.selectedDeckID = try c.decodeIfPresent(UUID.self, forKey: .selectedDeckID)
        self.onlyUnfamiliarOrVague = try c.decodeIfPresent(Bool.self, forKey: .onlyUnfamiliarOrVague) ?? false
        self.sortMode = try c.decodeIfPresent(WidgetSortMode.self, forKey: .sortMode) ?? .unfamiliarFirst
        self.imageFillMode = try c.decodeIfPresent(WidgetImageFillMode.self, forKey: .imageFillMode) ?? .fit
        self.showOverlayControlsOnImageCards = try c.decodeIfPresent(Bool.self, forKey: .showOverlayControlsOnImageCards) ?? true
    }

    public var stateKey: String {
        let deckKey = selectedDeckID?.uuidString ?? "all"
        return "\(deckKey)_\(onlyUnfamiliarOrVague ? "hard" : "all")_\(sortMode.rawValue)"
    }
}

/// Extracts authorized App Group identifiers directly from a CMS-signed embedded.mobileprovision blob
/// without requiring hardcoded group IDs in public source repositories.
public enum ProvisioningProfileParser {
    public static func extractAppGroups(from profileData: Data) -> [String] {
        guard let startMarker = "<plist".data(using: .utf8),
              let endMarker = "</plist>".data(using: .utf8),
              let startRange = profileData.range(of: startMarker),
              let endRange = profileData.range(of: endMarker, in: startRange.lowerBound..<profileData.endIndex) else {
            return []
        }

        let plistData = profileData.subdata(in: startRange.lowerBound..<endRange.upperBound)
        guard let plist = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String] else {
            return []
        }

        return groups
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.contains("*") }
    }
}
