import SwiftUI
import MemoCardCore

/// Colorful sticky-note card tile shown in the adaptive iPad masonry wall.
struct StickyCardTileView: View {
    let card: StudyCard
    var onSelectMastery: (MasteryLevel) -> Void
    var onDelete: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Top header: Mastery badge + Deck pill
            HStack(spacing: 6) {
                MasteryBadgeView(level: card.masteryLevel, compact: true)

                if let deck = card.deck {
                    HStack(spacing: 3) {
                        Image(systemName: deck.iconName)
                            .font(.system(size: 10))
                        Text(deck.name)
                            .lineLimit(1)
                    }
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(.primary.opacity(0.06), in: Capsule())
                }

                Spacer(minLength: 0)

                if card.hasSelfTestAnswer {
                    Image(systemName: "eye.slash.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .help("含自测答案区")
                }
            }

            // Card title
            Text(card.displayTitle)
                .font(.headline)
                .foregroundStyle(.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            // Thumbnail preview (handwriting takes precedence if no photos, or first photo)
            if let thumbImage = primaryPreviewImage {
                Image(uiImage: thumbImage)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .frame(height: 132)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(.primary.opacity(0.08), lineWidth: 0.5)
                    )
            }

            // Plain-text Markdown/LaTeX excerpt
            let excerpt = card.plainTextExcerpt
            if !excerpt.isEmpty {
                Text(excerpt)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(primaryPreviewImage == nil ? 5 : 3)
                    .multilineTextAlignment(.leading)
            }

            // Footer: content type indicators & tags
            HStack(spacing: 8) {
                if card.hasHandwriting {
                    Label("手写", systemImage: "pencil.tip")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                if !card.imageFilenames.isEmpty {
                    Label("\(card.imageFilenames.count)", systemImage: "photo")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                if let firstTag = card.tags.first {
                    Text("#\(firstTag)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Text(card.updatedAt, style: .date)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(card.stickyColor.surfaceColor(for: colorScheme))
        )
        .overlay(alignment: .top) {
            UnevenRoundedRectangle(
                topLeadingRadius: 18,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 0,
                topTrailingRadius: 18,
                style: .continuous
            )
            .fill(card.stickyColor.accentColor.opacity(0.8))
            .frame(height: 4)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(card.stickyColor.accentColor.opacity(0.28), lineWidth: 1)
        )
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.25 : 0.06), radius: 8, x: 0, y: 3)
        .contextMenu {
            Section("标记掌握度") {
                ForEach(MasteryLevel.allCases) { level in
                    Button {
                        onSelectMastery(level)
                    } label: {
                        Label(
                            level == .mastered ? "已掌握（自动归档）" : level.title,
                            systemImage: level.symbolName
                        )
                    }
                }
            }
            Divider()
            Button(role: .destructive) {
                onDelete()
            } label: {
                Label("删除卡片", systemImage: "trash")
            }
        }
    }

    private var primaryPreviewImage: UIImage? {
        if let drawingThumb = card.drawingThumbnailFilename,
           let img = MediaStorageService.shared.loadImage(filename: drawingThumb) {
            return img
        }
        if let firstImg = card.imageFilenames.first,
           let img = MediaStorageService.shared.loadImage(filename: firstImg) {
            return img
        }
        return nil
    }
}
