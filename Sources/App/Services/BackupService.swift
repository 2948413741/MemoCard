import Foundation
import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import PencilKit
import MemoCardCore

/// SwiftUI FileDocument for exporting/importing full MemoCard JSON backups (including images & PencilKit drawings, excluding API keys).
struct MemoCardBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    var data: Data

    init(data: Data = Data()) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let content = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = content
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Plain Markdown export document for sharing individual cards.
struct MarkdownCardDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }
    var text: String

    init(text: String = "") {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents,
              let str = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.text = str
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

@MainActor
enum BackupService {
    struct ImportSummary {
        let importedDecks: Int
        let importedCards: Int
        let skippedExistingCards: Int
    }

    /// Exports all decks, cards, mastery/archive states, embedded images, and PencilKit drawings.
    /// Explicitly excludes Keychain API credentials.
    static func buildBackupDocument(from context: ModelContext) throws -> MemoCardBackupDocument {
        let decks = try context.fetch(FetchDescriptor<Deck>(sortBy: [SortDescriptor(\.sortOrder)]))
        let cards = try context.fetch(FetchDescriptor<StudyCard>(sortBy: [SortDescriptor(\.createdAt)]))

        let deckRecords = decks.map {
            MemoCardBackupArchive.DeckRecord(
                id: $0.id,
                name: $0.name,
                iconName: $0.iconName,
                colorHex: $0.colorHex,
                sortOrder: $0.sortOrder
            )
        }

        let cardRecords: [MemoCardBackupArchive.CardRecord] = cards.map { card in
            let embeddedImages: [MemoCardBackupArchive.EmbeddedImage] = card.imageFilenames.compactMap { name in
                guard let raw = MediaStorageService.shared.loadData(filename: name) else { return nil }
                return .init(filename: name, dataBase64: raw.base64EncodedString())
            }
            return .init(
                id: card.id,
                title: card.title,
                markdownBody: card.markdownBody,
                answerMarkdown: card.answerMarkdown,
                hasSelfTestAnswer: card.hasSelfTestAnswer,
                images: embeddedImages,
                drawingDataBase64: card.drawingData?.base64EncodedString(),
                paperStyle: card.paperStyle,
                stickyColor: card.stickyColor,
                masteryLevel: card.masteryLevel,
                isArchived: card.isArchived,
                archivedAt: card.archivedAt,
                deckID: card.deck?.id,
                tags: card.tags,
                reviewCount: card.reviewCount,
                lastReviewedAt: card.lastReviewedAt,
                createdAt: card.createdAt,
                updatedAt: card.updatedAt
            )
        }

        let archive = MemoCardBackupArchive(decks: deckRecords, cards: cardRecords)
        let data = try BackupCodec.encode(archive)
        return MemoCardBackupDocument(data: data)
    }

    /// Merges a backup archive into the current SwiftData store without duplicating existing IDs.
    static func restoreBackup(from url: URL, into context: ModelContext) throws -> ImportSummary {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }
        let data = try Data(contentsOf: url)
        let archive = try BackupCodec.decode(data)

        let existingDecks = try context.fetch(FetchDescriptor<Deck>())
        var deckByID = Dictionary(uniqueKeysWithValues: existingDecks.map { ($0.id, $0) })

        var importedDecks = 0
        for rec in archive.decks where deckByID[rec.id] == nil {
            let deck = Deck(
                id: rec.id,
                name: rec.name,
                iconName: rec.iconName,
                colorHex: rec.colorHex,
                sortOrder: rec.sortOrder
            )
            context.insert(deck)
            deckByID[rec.id] = deck
            importedDecks += 1
        }

        let existingCards = try context.fetch(FetchDescriptor<StudyCard>())
        let existingCardIDs = Set(existingCards.map(\.id))

        var importedCards = 0
        var skipped = 0

        for rec in archive.cards {
            if existingCardIDs.contains(rec.id) {
                skipped += 1
                continue
            }

            var savedImages: [String] = []
            for img in rec.images {
                if let raw = Data(base64Encoded: img.dataBase64) {
                    try? MediaStorageService.shared.saveRawData(raw, filename: img.filename)
                    savedImages.append(img.filename)
                }
            }

            let drawingData = rec.drawingDataBase64.flatMap { Data(base64Encoded: $0) }
            var thumbName: String? = nil
            if let drawingData, let pkDrawing = try? PKDrawing(data: drawingData), !pkDrawing.bounds.isEmpty {
                let bounds = pkDrawing.bounds.insetBy(dx: -24, dy: -24)
                let image = pkDrawing.image(from: bounds, scale: 2.0)
                thumbName = try? MediaStorageService.shared.saveHandwritingThumbnail(image, cardID: rec.id)
            }

            let card = StudyCard(
                id: rec.id,
                title: rec.title,
                markdownBody: rec.markdownBody,
                answerMarkdown: rec.answerMarkdown,
                hasSelfTestAnswer: rec.hasSelfTestAnswer,
                imageFilenames: savedImages,
                drawingData: drawingData,
                drawingThumbnailFilename: thumbName,
                paperStyle: rec.paperStyle,
                stickyColor: rec.stickyColor,
                masteryLevel: rec.masteryLevel,
                isArchived: rec.isArchived,
                archivedAt: rec.archivedAt,
                deck: rec.deckID.flatMap { deckByID[$0] },
                tags: rec.tags,
                reviewCount: rec.reviewCount,
                lastReviewedAt: rec.lastReviewedAt,
                createdAt: rec.createdAt,
                updatedAt: rec.updatedAt
            )
            context.insert(card)
            importedCards += 1
        }

        try context.save()
        SnapshotSyncService.syncSnapshot(from: context)
        return ImportSummary(
            importedDecks: importedDecks,
            importedCards: importedCards,
            skippedExistingCards: skipped
        )
    }

    static func markdownExport(for card: StudyCard) -> String {
        var lines: [String] = []
        lines.append("# \(card.displayTitle)")
        lines.append("")
        var meta: [String] = ["掌握度：\(card.masteryLevel.title)"]
        if let deckName = card.deck?.name { meta.append("学科：\(deckName)") }
        if !card.tags.isEmpty { meta.append("标签：\(card.tags.joined(separator: ", "))") }
        lines.append("> \(meta.joined(separator: " | "))")
        lines.append("")
        if !card.markdownBody.isEmpty {
            lines.append(card.markdownBody)
            lines.append("")
        }
        if card.hasSelfTestAnswer, !card.answerMarkdown.isEmpty {
            lines.append("---")
            lines.append("## 自测答案")
            lines.append(card.answerMarkdown)
        }
        return lines.joined(separator: "\n")
    }
}
