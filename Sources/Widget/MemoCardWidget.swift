import SwiftUI
import WidgetKit
import AppIntents
import UIKit
import MemoCardCore

struct MemoCardWidgetEntry: TimelineEntry {
    let date: Date
    let configuration: ReviewWidgetConfigurationIntent
    let card: WidgetCardItem?
    let activeCount: Int
    let archivedCount: Int
    let poolCount: Int
    let displayIndex: Int
}

struct MemoCardTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> MemoCardWidgetEntry {
        MemoCardWidgetEntry(
            date: Date(),
            configuration: ReviewWidgetConfigurationIntent(),
            card: WidgetCardItem(
                id: UUID(),
                title: "欧拉公式与泰勒级数",
                excerpt: "e^{ix} = cos x + i sin x，当 x = π 时得到 e^{iπ} + 1 = 0。",
                masteryLevel: .unfamiliar,
                stickyColor: .sky,
                deckID: nil,
                deckName: "数学与公式",
                tags: ["公式"],
                hasSelfTestAnswer: true,
                hasHandwriting: false,
                imageCount: 0,
                thumbnailFilename: nil,
                updatedAt: Date()
            ),
            activeCount: 12,
            archivedCount: 8,
            poolCount: 12,
            displayIndex: 1
        )
    }

    func snapshot(for configuration: ReviewWidgetConfigurationIntent, in context: Context) async -> MemoCardWidgetEntry {
        makeEntry(for: configuration, date: Date(), extraOffset: 0)
    }

    func timeline(for configuration: ReviewWidgetConfigurationIntent, in context: Context) async -> Timeline<MemoCardWidgetEntry> {
        let now = Date()
        var entries: [MemoCardWidgetEntry] = []
        // Rotate cards gently every 30 minutes across 4 hours, while interactive buttons refresh immediately.
        for step in 0..<8 {
            let entryDate = Calendar.current.date(byAdding: .minute, value: step * 30, to: now) ?? now
            entries.append(makeEntry(for: configuration, date: entryDate, extraOffset: step))
        }
        return Timeline(entries: entries, policy: .atEnd)
    }

    private func makeEntry(
        for configuration: ReviewWidgetConfigurationIntent,
        date: Date,
        extraOffset: Int
    ) -> MemoCardWidgetEntry {
        let snapshot = SharedStorage.shared.loadWidgetSnapshot()
        let pool = snapshot.filteredCards(
            deckID: configuration.selectedDeckUUID,
            onlyUnfamiliarOrVague: configuration.onlyUnfamiliarOrVague,
            sortMode: configuration.sortMode.coreSortMode
        )
        let baseOffset = SharedStorage.shared.rotationOffset(for: configuration.stateKey)
        let combined = baseOffset + extraOffset
        let card: WidgetCardItem?
        let displayIdx: Int
        if pool.isEmpty {
            card = nil
            displayIdx = 0
        } else {
            let norm = ((combined % pool.count) + pool.count) % pool.count
            card = pool[norm]
            displayIdx = norm + 1
        }
        return MemoCardWidgetEntry(
            date: date,
            configuration: configuration,
            card: card,
            activeCount: snapshot.activeCount,
            archivedCount: snapshot.archivedCount,
            poolCount: pool.count,
            displayIndex: displayIdx
        )
    }
}

struct MemoCardWidgetEntryView: View {
    let entry: MemoCardWidgetEntry

    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if let card = entry.card {
                cardContentView(card)
            } else {
                emptyWidgetView
            }
        }
        .containerBackground(for: .widget) {
            if let card = entry.card {
                card.stickyColor.surfaceColor(for: colorScheme)
            } else {
                Color(.secondarySystemBackground)
            }
        }
    }

    private func cardContentView(_ card: WidgetCardItem) -> some View {
        let deepLink = URL(string: "memocard://card/\(card.id.uuidString)")
        let thumbnail = loadWidgetThumbnail(card.thumbnailFilename)

        return VStack(alignment: .leading, spacing: 8) {
            // Top bar: Mastery pill, deck name, progress counter
            HStack(spacing: 6) {
                HStack(spacing: 3) {
                    Image(systemName: card.masteryLevel.symbolName)
                        .font(.system(size: 10, weight: .bold))
                    Text(card.masteryLevel.title)
                        .font(.system(size: 11, weight: .bold))
                }
                .foregroundStyle(card.masteryLevel.tintColor)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(card.masteryLevel.tintColor.opacity(0.15), in: Capsule())

                if let deckName = card.deckName {
                    Text(deckName)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                Text("\(entry.displayIndex)/\(max(entry.poolCount, 1)) · 归档 \(entry.archivedCount)")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            // Card body (clickable deep link into MemoCard)
            Link(destination: deepLink ?? URL(string: "memocard://review")!) {
                Group {
                    if family == .systemMedium || family == .systemExtraLarge {
                        HStack(alignment: .top, spacing: 12) {
                            textBody(card)
                            if let thumbnail {
                                Image(uiImage: thumbnail)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: family == .systemExtraLarge ? 220 : 108)
                                    .frame(maxHeight: .infinity)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            textBody(card)
                            if let thumbnail {
                                Image(uiImage: thumbnail)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 132)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }

            // Interactive action row: Next Card + Mark Mastered (Archive)
            HStack(spacing: 8) {
                Button(intent: NextCardWidgetIntent(stateKey: entry.configuration.stateKey)) {
                    Label("换一张", systemImage: "arrow.triangle.2.circlepath")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)

                Button(intent: MarkMasteredWidgetIntent(cardID: card.id)) {
                    Label("已掌握", systemImage: "checkmark.seal.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(MasteryLevel.mastered.tintColor, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func textBody(_ card: WidgetCardItem) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(card.title)
                .font(family == .systemMedium ? .headline : .title3.bold())
                .foregroundStyle(.primary)
                .lineLimit(2)

            if !card.excerpt.isEmpty {
                Text(card.excerpt)
                    .font(family == .systemExtraLarge ? .body : .caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(family == .systemMedium ? 3 : 7)
            } else if card.hasHandwriting {
                Label("手写便签卡片（点击打开查看）", systemImage: "pencil.tip")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if card.imageCount > 0 {
                Label("含 \(card.imageCount) 张复习图片（点击查看）", systemImage: "photo")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if card.hasSelfTestAnswer {
                Label("含自测答案，点击进 App 遮罩检验", systemImage: "eye.slash")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var emptyWidgetView: some View {
        VStack(spacing: 8) {
            Image(systemName: "checkmark.seal.fill")
                .font(.largeTitle)
                .foregroundStyle(.green)
            Text("当前筛选下暂无待复习卡片")
                .font(.headline)
            Text("已累计归档 \(entry.archivedCount) 张掌握内容 · 点击打开墨卡新增便签")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetURL(URL(string: "memocard://new-handwriting"))
    }

    private func loadWidgetThumbnail(_ filename: String?) -> UIImage? {
        guard let filename else { return nil }
        let url = SharedStorage.shared.widgetThumbnailURL(filename: filename)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }
}

struct MemoCardReviewWidget: Widget {
    let kind: String = "MemoCardReviewWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: ReviewWidgetConfigurationIntent.self,
            provider: MemoCardTimelineProvider()
        ) { entry in
            MemoCardWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("墨卡 · 桌面复习卡片")
        .description("在 iPad 桌面展示未掌握的复习卡片与手写便签，支持一键切换或标记已掌握归档。")
        .supportedFamilies([.systemMedium, .systemLarge, .systemExtraLarge])
    }
}
