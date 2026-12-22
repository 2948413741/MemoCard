import Foundation
import SwiftData
import MemoCardCore

@Model
final class StudyCard {
    @Attribute(.unique) var id: UUID
    var title: String
    var markdownBody: String
    var answerMarkdown: String
    var hasSelfTestAnswer: Bool

    /// Filenames of saved card images in MediaStorageService.
    var imageFilenames: [String]

    /// Serialized PKDrawing binary data for lossless re-editing.
    @Attribute(.externalStorage) var drawingData: Data?
    /// Rendered PNG filename of the handwriting canvas for fast grid & WidgetKit thumbnails.
    var drawingThumbnailFilename: String?

    var paperStyleRawValue: String
    var stickyColorRawValue: String
    var masteryRawValue: Int

    var isArchived: Bool
    var archivedAt: Date?

    var deck: Deck?
    var tags: [String]

    var reviewCount: Int
    var lastReviewedAt: Date?
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        title: String = "",
        markdownBody: String = "",
        answerMarkdown: String = "",
        hasSelfTestAnswer: Bool = false,
        imageFilenames: [String] = [],
        drawingData: Data? = nil,
        drawingThumbnailFilename: String? = nil,
        paperStyle: PaperStyle = .grid,
        stickyColor: StickyColor = .cream,
        masteryLevel: MasteryLevel = .unfamiliar,
        isArchived: Bool = false,
        archivedAt: Date? = nil,
        deck: Deck? = nil,
        tags: [String] = [],
        reviewCount: Int = 0,
        lastReviewedAt: Date? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.markdownBody = markdownBody
        self.answerMarkdown = answerMarkdown
        self.hasSelfTestAnswer = hasSelfTestAnswer
        self.imageFilenames = imageFilenames
        self.drawingData = drawingData
        self.drawingThumbnailFilename = drawingThumbnailFilename
        self.paperStyleRawValue = paperStyle.rawValue
        self.stickyColorRawValue = stickyColor.rawValue
        self.masteryRawValue = masteryLevel.rawValue
        let resolvedArchived = isArchived || masteryLevel.shouldAutoArchive
        self.isArchived = resolvedArchived
        self.archivedAt = resolvedArchived ? (archivedAt ?? Date()) : nil
        self.deck = deck
        self.tags = tags
        self.reviewCount = reviewCount
        self.lastReviewedAt = lastReviewedAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    var masteryLevel: MasteryLevel {
        get { MasteryLevel(rawValue: masteryRawValue) ?? .unfamiliar }
        set {
            masteryRawValue = newValue.rawValue
            updatedAt = Date()
            if newValue.shouldAutoArchive {
                isArchived = true
                archivedAt = Date()
            } else if isArchived {
                isArchived = false
                archivedAt = nil
            }
        }
    }

    var stickyColor: StickyColor {
        get { StickyColor(rawValue: stickyColorRawValue) ?? .cream }
        set {
            stickyColorRawValue = newValue.rawValue
            updatedAt = Date()
        }
    }

    var paperStyle: PaperStyle {
        get { PaperStyle(rawValue: paperStyleRawValue) ?? .grid }
        set {
            paperStyleRawValue = newValue.rawValue
            updatedAt = Date()
        }
    }

    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        let excerpt = MarkdownExcerpt.plainText(from: markdownBody, maxLength: 32)
        if !excerpt.isEmpty { return excerpt }
        if drawingData != nil { return "手写便签" }
        if !imageFilenames.isEmpty { return "图片复习卡" }
        return "未命名卡片"
    }

    var plainTextExcerpt: String {
        MarkdownExcerpt.plainText(from: markdownBody, maxLength: 160)
    }

    var hasHandwriting: Bool {
        if let data = drawingData, !data.isEmpty { return true }
        return false
    }

    /// Updates mastery during review, incrementing reviewCount and auto-archiving if `.mastered`.
    func applyReviewMastery(_ level: MasteryLevel) {
        reviewCount += 1
        lastReviewedAt = Date()
        masteryLevel = level
    }

    /// Unarchives a mastered card back into the active review stream as `.familiar` (or specified level).
    func unarchive(to level: MasteryLevel = .familiar) {
        masteryRawValue = (level == .mastered ? MasteryLevel.familiar : level).rawValue
        isArchived = false
        archivedAt = nil
        updatedAt = Date()
    }
}
