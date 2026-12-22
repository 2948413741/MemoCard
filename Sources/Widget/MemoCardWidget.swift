import SwiftUI
import WidgetKit
import AppIntents
import UIKit
import MemoCardCore

struct MemoCardWidgetEntry: TimelineEntry {
    let date: Date
    let filterConfig: WidgetFilterConfig
    let card: WidgetCardItem?
    let activeCount: Int
    let archivedCount: Int
    let poolCount: Int
    let displayIndex: Int
    let isUsingAppGroup: Bool
}

struct MemoCardTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> MemoCardWidgetEntry {
        MemoCardWidgetEntry(
            date: Date(),
            filterConfig: WidgetFilterConfig(),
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
            displayIndex: 1,
            isUsingAppGroup: true
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (MemoCardWidgetEntry) -> Void) {
        if context.isPreview {
            let live = makeEntry(date: Date(), extraOffset: 0)
            completion(live.card != nil ? live : placeholder(in: context))
        } else {
            completion(makeEntry(date: Date(), extraOffset: 0))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MemoCardWidgetEntry>) -> Void) {
        let now = Date()
        var entries: [MemoCardWidgetEntry] = []
        // Rotate cards every 30 minutes across 4 hours, while interactive buttons refresh immediately.
        for step in 0..<8 {
            let entryDate = Calendar.current.date(byAdding: .minute, value: step * 30, to: now) ?? now
            entries.append(makeEntry(date: entryDate, extraOffset: step))
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }

    private func makeEntry(date: Date, extraOffset: Int) -> MemoCardWidgetEntry {
        let storage = SharedStorage.shared
        let filter = storage.loadWidgetFilterConfig()
        let snapshot = storage.loadWidgetSnapshot()
        let pool = snapshot.filteredCards(
            deckID: filter.selectedDeckID,
            onlyUnfamiliarOrVague: filter.onlyUnfamiliarOrVague,
            sortMode: filter.sortMode
        )
        let baseOffset = storage.rotationOffset(for: filter.stateKey)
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
            filterConfig: filter,
            card: card,
            activeCount: snapshot.activeCount,
            archivedCount: snapshot.archivedCount,
            poolCount: pool.count,
            displayIndex: displayIdx,
            isUsingAppGroup: storage.isUsingAppGroup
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

    private static let genericTitles: Set<String> = [
        "图片复习卡", "手写便签", "剪贴板图片卡", "扫描复习卡", "未命名卡片"
    ]

    private func cardContentView(_ card: WidgetCardItem) -> some View {
        let deepLink = URL(string: "memocard://card/\(card.id.uuidString)")
        let thumbnail = loadWidgetThumbnail(card.thumbnailFilename)
        let isVisualFirst = thumbnail != nil && card.excerpt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasCustomTitle = !Self.genericTitles.contains(card.title.trimmingCharacters(in: .whitespacesAndNewlines))

        return VStack(alignment: .leading, spacing: 6) {
            // Compact top bar: Mastery pill, optional deck/custom title, progress counter
            HStack(spacing: 6) {
                HStack(spacing: 3) {
                    Image(systemName: card.masteryLevel.symbolName)
                        .font(.system(size: 10, weight: .bold))
                    Text(card.masteryLevel.title)
                        .font(.system(size: 11, weight: .bold))
                }
                .foregroundStyle(card.masteryLevel.tintColor)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(card.masteryLevel.tintColor.opacity(0.15), in: Capsule())

                if isVisualFirst && hasCustomTitle {
                    Text(card.title)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                } else if let deckName = card.deckName {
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
                    if let thumbnail, isVisualFirst {
                        // Visual-first card (image or handwriting only): give maximum uncropped full-frame space!
                        Image(uiImage: thumbnail)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    } else if let thumbnail {
                        // Mixed text + image card: always use scaledToFit so study text/diagrams are never cropped.
                        if family == .systemMedium || family == .systemExtraLarge {
                            HStack(alignment: .center, spacing: 10) {
                                textBody(card)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                Image(uiImage: thumbnail)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(maxWidth: family == .systemExtraLarge ? 360 : 140, maxHeight: .infinity)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 6) {
                                textBody(card)
                                Image(uiImage: thumbnail)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                    } else {
                        textBody(card)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }

            // Sleek interactive action row: Next Card + Mark Mastered (Archive)
            HStack(spacing: 8) {
                Button(intent: NextCardWidgetIntent(stateKey: entry.filterConfig.stateKey)) {
                    Label("换一张", systemImage: "arrow.triangle.2.circlepath")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)

                Button(intent: MarkMasteredWidgetIntent(cardID: card.id)) {
                    Label("已掌握", systemImage: "checkmark.seal.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(MasteryLevel.mastered.tintColor, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(11)
    }

    private func textBody(_ card: WidgetCardItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(card.title)
                .font(family == .systemMedium ? .headline : .title3.bold())
                .foregroundStyle(.primary)
                .lineLimit(2)

            if !card.excerpt.isEmpty {
                Text(card.excerpt)
                    .font(family == .systemExtraLarge ? .body : .caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(family == .systemMedium ? 3 : 6)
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
            Image(systemName: entry.isUsingAppGroup ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                .font(.largeTitle)
                .foregroundStyle(entry.isUsingAppGroup ? .green : .orange)

            if entry.isUsingAppGroup {
                Text("当前筛选下暂无待复习卡片")
                    .font(.headline)
                Text("已累计归档 \(entry.archivedCount) 张掌握内容 · 点击打开墨卡新增便签")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else {
                Text("尚未连通 App Group 共享容器")
                    .font(.headline)
                Text("请在墨卡 → 设置查看共享存储状态，或通过 GitHub Secrets 注入 APP_GROUP_ID 后重编签名。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(14)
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
        StaticConfiguration(
            kind: kind,
            provider: MemoCardTimelineProvider()
        ) { entry in
            MemoCardWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("墨卡 · 桌面复习卡片")
        .description("在 iPad 桌面展示未掌握的复习卡片与手写便签，支持一键切换或标记已掌握归档。")
        .supportedFamilies([.systemMedium, .systemLarge, .systemExtraLarge])
        .contentMarginsDisabled()
    }
}
