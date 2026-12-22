import SwiftUI
import SwiftData
import MemoCardCore

/// Dedicated view for archived (mastered) cards, keeping the main review stream clutter-free
/// while supporting search, 1-tap unarchive, and periodic archive spot-check review.
struct ArchiveView: View {
    let archivedCards: [StudyCard]
    var onOpenCard: (StudyCard) -> Void

    @Environment(\.modelContext) private var modelContext
    @State private var searchText = ""
    @State private var showSpotCheck = false
    @State private var showClearAllConfirm = false

    private var filtered: [StudyCard] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return archivedCards }
        return archivedCards.filter { card in
            card.displayTitle.lowercased().contains(query)
                || card.markdownBody.lowercased().contains(query)
                || card.tags.contains { $0.lowercased().contains(query) }
                || (card.deck?.name.lowercased().contains(query) ?? false)
        }
    }

    var body: some View {
        Group {
            if archivedCards.isEmpty {
                ContentUnavailableView(
                    "暂无已归档卡片",
                    systemImage: "archivebox",
                    description: Text("当你在复习或详情页将卡片标记为「已掌握」时，它会自动归档到这里，避免待复习列表越积越多。")
                )
            } else {
                List {
                    Section {
                        ForEach(filtered) { card in
                            HStack(spacing: 12) {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(card.stickyColor.accentColor)
                                    .frame(width: 6, height: 46)

                                VStack(alignment: .leading, spacing: 4) {
                                    Text(card.displayTitle)
                                        .font(.headline)
                                        .lineLimit(1)

                                    HStack(spacing: 8) {
                                        if let deck = card.deck {
                                            Label(deck.name, systemImage: deck.iconName)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        if let archivedAt = card.archivedAt {
                                            Text("归档于 \(archivedAt, style: .date)")
                                                .font(.caption)
                                                .foregroundStyle(.tertiary)
                                        }
                                        Text("已复习 \(card.reviewCount) 次")
                                            .font(.caption)
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    onOpenCard(card)
                                }

                                Spacer()

                                Button {
                                    unarchive(card)
                                } label: {
                                    Label("解档复习", systemImage: "arrow.uturn.backward.circle")
                                        .font(.caption.weight(.semibold))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                            .padding(.vertical, 4)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    deleteCard(card)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                Button {
                                    unarchive(card)
                                } label: {
                                    Label("移回待复习", systemImage: "arrow.uturn.backward")
                                }
                                .tint(.blue)
                            }
                        }
                    } header: {
                        Text("已掌握归档（共 \(filtered.count) 张）")
                    }
                }
            }
        }
        .navigationTitle("已掌握归档")
        .searchable(text: $searchText, prompt: "搜索已归档卡片标题、内容或标签")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !archivedCards.isEmpty {
                    Button {
                        showSpotCheck = true
                    } label: {
                        Label("随机抽查", systemImage: "shuffle.circle.fill")
                    }

                    Button(role: .destructive) {
                        showClearAllConfirm = true
                    } label: {
                        Label("清空归档", systemImage: "trash")
                    }
                }
            }
        }
        .fullScreenCover(isPresented: $showSpotCheck) {
            ReviewSessionView(
                title: "归档随机抽查",
                initialCards: Array(archivedCards.shuffled().prefix(15)),
                isArchiveSpotCheck: true
            )
        }
        .alert("清空所有已归档卡片？", isPresented: $showClearAllConfirm) {
            Button("取消", role: .cancel) {}
            Button("永久删除", role: .destructive) {
                for card in archivedCards {
                    deleteCard(card)
                }
            }
        } message: {
            Text("将永久删除 \(archivedCards.count) 张已归档卡片，建议先在设置页导出备份。")
        }
    }

    private func unarchive(_ card: StudyCard) {
        card.unarchive(to: .familiar)
        try? modelContext.save()
        SnapshotSyncService.syncSnapshot(from: modelContext)
    }

    private func deleteCard(_ card: StudyCard) {
        for filename in card.imageFilenames {
            MediaStorageService.shared.deleteFile(filename: filename)
        }
        if let thumb = card.drawingThumbnailFilename {
            MediaStorageService.shared.deleteFile(filename: thumb)
        }
        modelContext.delete(card)
        try? modelContext.save()
        SnapshotSyncService.syncSnapshot(from: modelContext)
    }
}
