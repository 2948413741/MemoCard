import Foundation

/// Full lossless backup payload for exporting/importing cards, decks, mastery states,
/// images, and PencilKit drawings via iPadOS Files. Explicitly excludes any API keys/secrets.
public struct MemoCardBackupArchive: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let exportedAt: Date
    public let appName: String
    public let decks: [DeckRecord]
    public let cards: [CardRecord]

    public struct DeckRecord: Codable, Equatable, Identifiable, Sendable {
        public let id: UUID
        public let name: String
        public let iconName: String
        public let colorHex: String
        public let sortOrder: Int

        public init(id: UUID, name: String, iconName: String, colorHex: String, sortOrder: Int) {
            self.id = id
            self.name = name
            self.iconName = iconName
            self.colorHex = colorHex
            self.sortOrder = sortOrder
        }
    }

    public struct EmbeddedImage: Codable, Equatable, Sendable {
        public let filename: String
        public let dataBase64: String

        public init(filename: String, dataBase64: String) {
            self.filename = filename
            self.dataBase64 = dataBase64
        }
    }

    public struct CardRecord: Codable, Equatable, Identifiable, Sendable {
        public let id: UUID
        public let title: String
        public let markdownBody: String
        public let answerMarkdown: String
        public let hasSelfTestAnswer: Bool
        public let images: [EmbeddedImage]
        public let drawingDataBase64: String?
        public let paperStyle: PaperStyle
        public let stickyColor: StickyColor
        public let masteryLevel: MasteryLevel
        public let isArchived: Bool
        public let archivedAt: Date?
        public let deckID: UUID?
        public let tags: [String]
        public let reviewCount: Int
        public let lastReviewedAt: Date?
        public let createdAt: Date
        public let updatedAt: Date

        public init(
            id: UUID,
            title: String,
            markdownBody: String,
            answerMarkdown: String,
            hasSelfTestAnswer: Bool,
            images: [EmbeddedImage],
            drawingDataBase64: String?,
            paperStyle: PaperStyle,
            stickyColor: StickyColor,
            masteryLevel: MasteryLevel,
            isArchived: Bool,
            archivedAt: Date?,
            deckID: UUID?,
            tags: [String],
            reviewCount: Int,
            lastReviewedAt: Date?,
            createdAt: Date,
            updatedAt: Date
        ) {
            self.id = id
            self.title = title
            self.markdownBody = markdownBody
            self.answerMarkdown = answerMarkdown
            self.hasSelfTestAnswer = hasSelfTestAnswer
            self.images = images
            self.drawingDataBase64 = drawingDataBase64
            self.paperStyle = paperStyle
            self.stickyColor = stickyColor
            self.masteryLevel = masteryLevel
            self.isArchived = isArchived
            self.archivedAt = archivedAt
            self.deckID = deckID
            self.tags = tags
            self.reviewCount = reviewCount
            self.lastReviewedAt = lastReviewedAt
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }
    }

    public init(
        schemaVersion: Int = MemoCardBackupArchive.currentSchemaVersion,
        exportedAt: Date = Date(),
        appName: String = "MemoCard",
        decks: [DeckRecord],
        cards: [CardRecord]
    ) {
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.appName = appName
        self.decks = decks
        self.cards = cards
    }
}

public enum BackupCodec {
    public static func encode(_ archive: MemoCardBackupArchive) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(archive)
    }

    public static func decode(_ data: Data) throws -> MemoCardBackupArchive {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(MemoCardBackupArchive.self, from: data)
    }
}
