import Foundation
import SwiftData
import WidgetKit
import OSLog
import MemoCardCore

/// Synchronizes SwiftData cards/decks with SharedStorage for WidgetKit, and reconciles
/// interactive WidgetKit actions (e.g. "已掌握") back into SwiftData on app activation.
@MainActor
enum SnapshotSyncService {
    private static let logger = Logger(subsystem: "com.memocard.app", category: "SnapshotSync")

    /// Applies any pending widget mutations (such as marking a card mastered from the Home Screen)
    /// into SwiftData before refreshing the shared snapshot.
    static func reconcilePendingWidgetMutations(in context: ModelContext) {
        let pending = SharedStorage.shared.consumePendingMutations()
        guard !pending.isEmpty else { return }

        let descriptor = FetchDescriptor<StudyCard>()
        guard let allCards = try? context.fetch(descriptor) else { return }
        let byID = Dictionary(uniqueKeysWithValues: allCards.map { ($0.id, $0) })

        var changed = false
        for mutation in pending {
            guard let card = byID[mutation.cardID] else { continue }
            switch mutation.action {
            case .markMastered:
                if !card.isArchived || card.masteryLevel != .mastered {
                    card.applyReviewMastery(.mastered)
                    changed = true
                    logger.info("Reconciled widget mastery archive for card \(card.id.uuidString, privacy: .public)")
                }
            }
        }

        if changed {
            try? context.save()
        }
    }

    /// Rebuilds widget-snapshot.json + downscaled thumbnails and triggers WidgetKit reload.
    static func syncSnapshot(from context: ModelContext) {
        let cardDescriptor = FetchDescriptor<StudyCard>(
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        let deckDescriptor = FetchDescriptor<Deck>(
            sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.createdAt)]
        )

        guard let allCards = try? context.fetch(cardDescriptor),
              let allDecks = try? context.fetch(deckDescriptor) else {
            return
        }

        let activeCards = allCards.filter { !$0.isArchived }
        let archivedCount = allCards.count - activeCards.count

        // Cap widget snapshot to 80 highest-priority active cards to keep JSON tiny & instant.
        let prioritized = activeCards.sorted { lhs, rhs in
            if lhs.masteryLevel.reviewPriorityRank != rhs.masteryLevel.reviewPriorityRank {
                return lhs.masteryLevel.reviewPriorityRank < rhs.masteryLevel.reviewPriorityRank
            }
            return lhs.updatedAt > rhs.updatedAt
        }

        var items: [WidgetCardItem] = []
        items.reserveCapacity(min(prioritized.count, 80))

        for card in prioritized.prefix(80) {
            var widgetThumb: String? = nil
            if let drawingThumb = card.drawingThumbnailFilename {
                widgetThumb = MediaStorageService.shared.writeWidgetThumbnail(
                    from: drawingThumb,
                    cardID: card.id
                )
            } else if let firstImage = card.imageFilenames.first {
                widgetThumb = MediaStorageService.shared.writeWidgetThumbnail(
                    from: firstImage,
                    cardID: card.id
                )
            }

            items.append(
                WidgetCardItem(
                    id: card.id,
                    title: card.displayTitle,
                    excerpt: card.plainTextExcerpt,
                    masteryLevel: card.masteryLevel,
                    stickyColor: card.stickyColor,
                    deckID: card.deck?.id,
                    deckName: card.deck?.name,
                    tags: card.tags,
                    hasSelfTestAnswer: card.hasSelfTestAnswer && !card.answerMarkdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    hasHandwriting: card.hasHandwriting,
                    imageCount: card.imageFilenames.count,
                    thumbnailFilename: widgetThumb,
                    updatedAt: card.updatedAt
                )
            )
        }

        let deckSummaries = allDecks.map {
            WidgetDeckSummary(id: $0.id, name: $0.name, iconName: $0.iconName)
        }

        let snapshot = WidgetSnapshot(
            generatedAt: Date(),
            activeCount: activeCards.count,
            archivedCount: archivedCount,
            decks: deckSummaries,
            activeCards: items
        )

        SharedStorage.shared.saveWidgetSnapshot(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
