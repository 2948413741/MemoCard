import SwiftUI
import SwiftData
import PhotosUI
import UniformTypeIdentifiers
import UIKit
import MemoCardCore

/// Adaptive multi-column sticky-note card wall supporting quick multi-source creation
/// (Apple Pencil sticky note, Markdown, Clipboard, Photos, Document Scanner, Files) and immersive review.
struct CardWallView: View {
    let title: String
    let cards: [StudyCard]
    let selectedDeck: Deck?
    var onOpenCard: (StudyCard, Bool) -> Void

    @Environment(\.modelContext) private var modelContext
    @State private var preferences = AppPreferences.shared

    @State private var searchText = ""
    @State private var sortByMasteryFirst = true
    @State private var contentFilter: ContentFilter = .all

    @State private var showReviewSession = false
    @State private var showScanner = false
    @State private var showFileImporter = false
    @State private var pickedPhotos: [PhotosPickerItem] = []

    @State private var recentlyArchivedCard: StudyCard?
    @State private var toastMessage: String?

    enum ContentFilter: String, CaseIterable, Identifiable {
        case all = "全部"
        case handwriting = "手写"
        case image = "图片"
        case markdown = "文本"
        var id: String { rawValue }
    }

    private var displayedCards: [StudyCard] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = cards.filter { card in
            switch contentFilter {
            case .all: break
            case .handwriting: if !card.hasHandwriting { return false }
            case .image: if card.imageFilenames.isEmpty { return false }
            case .markdown: if card.markdownBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
            }
            guard !query.isEmpty else { return true }
            return card.displayTitle.lowercased().contains(query)
                || card.markdownBody.lowercased().contains(query)
                || card.tags.contains { $0.lowercased().contains(query) }
                || (card.deck?.name.lowercased().contains(query) ?? false)
        }

        return filtered.sorted { lhs, rhs in
            if sortByMasteryFirst, lhs.masteryLevel.reviewPriorityRank != rhs.masteryLevel.reviewPriorityRank {
                return lhs.masteryLevel.reviewPriorityRank < rhs.masteryLevel.reviewPriorityRank
            }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    private let gridColumns = [
        GridItem(.adaptive(minimum: 250, maximum: 380), spacing: 14, alignment: .top)
    ]

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                if displayedCards.isEmpty {
                    emptyStateView
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            filterBar
                            LazyVGrid(columns: gridColumns, spacing: 14) {
                                ForEach(displayedCards) { card in
                                    Button {
                                        onOpenCard(card, false)
                                    } label: {
                                        StickyCardTileView(
                                            card: card,
                                            onSelectMastery: { level in
                                                applyQuickMastery(card, level: level)
                                            },
                                            onDelete: {
                                                deleteCard(card)
                                            }
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(.horizontal, 18)
                        .padding(.top, 10)
                        .padding(.bottom, 90)
                    }
                }
            }

            if let recentlyArchivedCard {
                HStack(spacing: 12) {
                    Image(systemName: "archivebox.fill")
                        .foregroundStyle(.green)
                    Text("「\(recentlyArchivedCard.displayTitle)」已掌握并归档")
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                    Button("撤销") {
                        recentlyArchivedCard.unarchive(to: .familiar)
                        try? modelContext.save()
                        SnapshotSyncService.syncSnapshot(from: modelContext)
                        withAnimation { self.recentlyArchivedCard = nil }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .adaptiveGlassCapsule()
                .padding(.bottom, 18)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if let toastMessage {
                Text(toastMessage)
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .adaptiveGlassCapsule()
                    .padding(.bottom, 18)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .navigationTitle(title)
        .searchable(text: $searchText, prompt: "搜索标题、Markdown、标签或学科")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !displayedCards.isEmpty {
                    Button {
                        showReviewSession = true
                    } label: {
                        Label("沉浸复习", systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                }

                Button {
                    createHandwrittenStickyCard()
                } label: {
                    Label("手写便签", systemImage: "pencil.tip.crop.circle.badge.plus")
                }

                Menu {
                    Button {
                        createMarkdownCard()
                    } label: {
                        Label("新建 Markdown 卡片", systemImage: "doc.richtext")
                    }

                    Button {
                        createHandwrittenStickyCard()
                    } label: {
                        Label("新建手写便签（Apple Pencil）", systemImage: "pencil.and.scribble")
                    }

                    Divider()

                    Button {
                        createCardFromClipboard()
                    } label: {
                        Label("从剪贴板创建卡片", systemImage: "doc.on.clipboard")
                    }

                    Button {
                        showFileImporter = true
                    } label: {
                        Label("导入图片或 .md 文件", systemImage: "folder.badge.plus")
                    }

                    if DocumentScannerView.isSupported {
                        Button {
                            showScanner = true
                        } label: {
                            Label("相机扫描题目/笔记", systemImage: "doc.viewfinder")
                        }
                    }
                } label: {
                    Label("新建", systemImage: "plus.circle.fill")
                }

                PhotosPicker(
                    selection: $pickedPhotos,
                    maxSelectionCount: 6,
                    matching: .images
                ) {
                    Label("导入图片", systemImage: "photo.badge.plus")
                }
            }
        }
        .onChange(of: pickedPhotos) { _, items in
            guard !items.isEmpty else { return }
            Task {
                await createCardFromPickedPhotos(items)
                pickedPhotos = []
            }
        }
        .sheet(isPresented: $showScanner) {
            DocumentScannerView { images in
                createCardFromImages(images, defaultTitle: "扫描复习卡")
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.image, .plainText, .utf8PlainText],
            allowsMultipleSelection: true
        ) { result in
            createCardFromFiles(result)
        }
        .fullScreenCover(isPresented: $showReviewSession) {
            ReviewSessionView(
                title: "沉浸复习 · \(title)",
                initialCards: displayedCards
            )
        }
    }

    // MARK: - Subviews

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                Picker("内容类型", selection: $contentFilter) {
                    ForEach(ContentFilter.allCases) { filter in
                        Text(filter.rawValue).tag(filter)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 280)

                Toggle(isOn: $sortByMasteryFirst) {
                    Label("生疏优先", systemImage: "flame")
                        .font(.caption.weight(.semibold))
                }
                .toggleStyle(.button)
                .controlSize(.small)

                Spacer(minLength: 0)

                Text("共 \(displayedCards.count) 张待复习")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 18) {
            ContentUnavailableView(
                cards.isEmpty ? "这里还没有待复习卡片" : "没有匹配的卡片",
                systemImage: cards.isEmpty ? "rectangle.stack.badge.plus" : "magnifyingglass",
                description: Text(
                    cards.isEmpty
                        ? "点击下方快速新建手写便签、Markdown 卡片，或直接粘贴截图开始复习。"
                        : "请尝试调整搜索词或内容筛选条件。"
                )
            )
            if cards.isEmpty {
                HStack(spacing: 12) {
                    Button {
                        createHandwrittenStickyCard()
                    } label: {
                        Label("新建手写便签", systemImage: "pencil.tip")
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        createMarkdownCard()
                    } label: {
                        Label("新建 Markdown 卡", systemImage: "doc.richtext")
                    }
                    .buttonStyle(.bordered)

                    Button {
                        createCardFromClipboard()
                    } label: {
                        Label("粘贴剪贴板", systemImage: "doc.on.clipboard")
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .padding()
    }

    // MARK: - Card Creation & Mutations

    private func createMarkdownCard() {
        let card = StudyCard(
            paperStyle: preferences.defaultPaperStyle,
            stickyColor: preferences.defaultStickyColor,
            masteryLevel: .unfamiliar,
            deck: selectedDeck
        )
        modelContext.insert(card)
        try? modelContext.save()
        SnapshotSyncService.syncSnapshot(from: modelContext)
        onOpenCard(card, false)
    }

    private func createHandwrittenStickyCard() {
        let card = StudyCard(
            title: "",
            paperStyle: preferences.defaultPaperStyle,
            stickyColor: preferences.defaultStickyColor,
            masteryLevel: .unfamiliar,
            deck: selectedDeck
        )
        modelContext.insert(card)
        try? modelContext.save()
        SnapshotSyncService.syncSnapshot(from: modelContext)
        onOpenCard(card, true)
    }

    private func createCardFromClipboard() {
        let pasteboard = UIPasteboard.general
        if let image = pasteboard.image {
            createCardFromImages([image], defaultTitle: "剪贴板图片卡")
        } else if let text = pasteboard.string, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let card = StudyCard(
                markdownBody: text,
                paperStyle: preferences.defaultPaperStyle,
                stickyColor: preferences.defaultStickyColor,
                masteryLevel: .unfamiliar,
                deck: selectedDeck
            )
            modelContext.insert(card)
            try? modelContext.save()
            SnapshotSyncService.syncSnapshot(from: modelContext)
            onOpenCard(card, false)
        } else {
            showToast("剪贴板中暂无可用图片或文本")
        }
    }

    private func createCardFromPickedPhotos(_ items: [PhotosPickerItem]) async {
        var images: [UIImage] = []
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self),
               let img = UIImage(data: data) {
                images.append(img)
            }
        }
        if !images.isEmpty {
            createCardFromImages(images, defaultTitle: "图片复习卡")
        }
    }

    private func createCardFromImages(_ images: [UIImage], defaultTitle: String) {
        var filenames: [String] = []
        for img in images {
            if let name = try? MediaStorageService.shared.saveImage(img) {
                filenames.append(name)
            }
        }
        guard !filenames.isEmpty else { return }
        let card = StudyCard(
            title: defaultTitle,
            imageFilenames: filenames,
            paperStyle: preferences.defaultPaperStyle,
            stickyColor: preferences.defaultStickyColor,
            masteryLevel: .unfamiliar,
            deck: selectedDeck
        )
        modelContext.insert(card)
        try? modelContext.save()
        SnapshotSyncService.syncSnapshot(from: modelContext)
        onOpenCard(card, false)
    }

    private func createCardFromFiles(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result else { return }
        var filenames: [String] = []
        var markdownParts: [String] = []
        var firstTitle: String = ""

        for url in urls {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { continue }
            if firstTitle.isEmpty {
                firstTitle = url.deletingPathExtension().lastPathComponent
            }
            if let img = UIImage(data: data),
               let name = try? MediaStorageService.shared.saveImage(img) {
                filenames.append(name)
            } else if let str = String(data: data, encoding: .utf8), !str.isEmpty {
                markdownParts.append(str)
            }
        }

        guard !filenames.isEmpty || !markdownParts.isEmpty else {
            showToast("未识别到可导入的图片或文本文件")
            return
        }

        let card = StudyCard(
            title: firstTitle,
            markdownBody: markdownParts.joined(separator: "\n\n---\n\n"),
            imageFilenames: filenames,
            paperStyle: preferences.defaultPaperStyle,
            stickyColor: preferences.defaultStickyColor,
            masteryLevel: .unfamiliar,
            deck: selectedDeck
        )
        modelContext.insert(card)
        try? modelContext.save()
        SnapshotSyncService.syncSnapshot(from: modelContext)
        onOpenCard(card, false)
    }

    private func applyQuickMastery(_ card: StudyCard, level: MasteryLevel) {
        card.applyReviewMastery(level)
        try? modelContext.save()
        SnapshotSyncService.syncSnapshot(from: modelContext)

        if level.shouldAutoArchive {
            withAnimation {
                recentlyArchivedCard = card
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) {
                withAnimation {
                    if recentlyArchivedCard?.id == card.id {
                        recentlyArchivedCard = nil
                    }
                }
            }
        } else {
            showToast("已标记为「\(level.title)」")
        }
    }

    private func deleteCard(_ card: StudyCard) {
        for name in card.imageFilenames {
            MediaStorageService.shared.deleteFile(filename: name)
        }
        if let thumb = card.drawingThumbnailFilename {
            MediaStorageService.shared.deleteFile(filename: thumb)
        }
        modelContext.delete(card)
        try? modelContext.save()
        SnapshotSyncService.syncSnapshot(from: modelContext)
    }

    private func showToast(_ text: String) {
        withAnimation { toastMessage = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            withAnimation {
                if toastMessage == text { toastMessage = nil }
            }
        }
    }
}
