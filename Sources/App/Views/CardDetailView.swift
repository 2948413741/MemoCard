import SwiftUI
import SwiftData
import PhotosUI
import UniformTypeIdentifiers
import UIKit
import MemoCardCore

/// Full flexible card editor & viewer combining Markdown+LaTeX, multiple images,
/// Apple Pencil sticky-note canvas, optional Self-Test answer mask, AI OCR/Summarize, and 4-level mastery.
struct CardDetailView: View {
    @Bindable var card: StudyCard
    var initiallyFocusHandwriting: Bool = false
    var onArchived: ((StudyCard) -> Void)?
    var onDeleted: (() -> Void)?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    @Query(sort: [SortDescriptor(\Deck.sortOrder), SortDescriptor(\Deck.createdAt)])
    private var decks: [Deck]

    @State private var preferences = AppPreferences.shared
    @State private var isEditingMarkdown = false
    @State private var showSelfTestAnswer = false
    @State private var showFullScreenCanvas = false
    @State private var showHandwritingSection = false
    @State private var showScanner = false
    @State private var showFileImporter = false
    @State private var showMarkdownExporter = false
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var inspectedImageFilename: String?
    @State private var newTagText = ""

    @State private var isRunningAI = false
    @State private var aiStatusMessage: String?
    @State private var aiErrorMessage: String?
    @State private var showDeleteConfirm = false
    @State private var toastMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerSection
                masterySection
                markdownSection
                imagesSection
                handwritingSection
                selfTestAnswerSection
                aiAssistSection
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: 960)
            .frame(maxWidth: .infinity)
        }
        .background(card.stickyColor.surfaceColor(for: colorScheme).opacity(0.45).ignoresSafeArea())
        .navigationTitle(card.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu {
                    Button {
                        pasteFromClipboard()
                    } label: {
                        Label("从剪贴板粘贴图片或文本", systemImage: "doc.on.clipboard")
                    }

                    Button {
                        showFileImporter = true
                    } label: {
                        Label("导入图片或 Markdown 文件", systemImage: "folder.badge.plus")
                    }

                    if DocumentScannerView.isSupported {
                        Button {
                            showScanner = true
                        } label: {
                            Label("相机扫描文档/题目", systemImage: "doc.viewfinder")
                        }
                    }

                    Divider()

                    Button {
                        showMarkdownExporter = true
                    } label: {
                        Label("导出为 Markdown (.md)", systemImage: "square.and.arrow.up")
                    }

                    Divider()

                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Label("删除卡片", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .overlay(alignment: .bottom) {
            if let toastMessage {
                Text(toastMessage)
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .adaptiveGlassCapsule()
                    .padding(.bottom, 16)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .onAppear {
            showHandwritingSection = card.hasHandwriting || initiallyFocusHandwriting
            isEditingMarkdown = card.markdownBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !initiallyFocusHandwriting
            if initiallyFocusHandwriting {
                showFullScreenCanvas = true
            }
        }
        .onChange(of: selectedPhotoItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            Task {
                await importPickedPhotos(newItems)
                selectedPhotoItems = []
            }
        }
        .sheet(isPresented: $showScanner) {
            DocumentScannerView { scannedImages in
                for img in scannedImages {
                    if let name = try? MediaStorageService.shared.saveImage(img) {
                        card.imageFilenames.append(name)
                    }
                }
                persistChanges()
                showToast("已添加 \(scannedImages.count) 张扫描图片")
            }
        }
        .sheet(isPresented: $showFullScreenCanvas) {
            NavigationStack {
                PencilCanvasView(
                    drawingData: Binding(
                        get: { card.drawingData },
                        set: { card.drawingData = $0 }
                    ),
                    paperStyle: card.paperStyle,
                    stickyColor: card.stickyColor,
                    isEditable: true,
                    showToolPicker: true,
                    canvasHeight: 580
                ) { data, snapshot in
                    saveHandwriting(data: data, snapshot: snapshot)
                }
                .padding()
                .navigationTitle("专注手写便签")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Picker("纸张", selection: Binding(
                            get: { card.paperStyle },
                            set: { card.paperStyle = $0; persistChanges() }
                        )) {
                            ForEach(PaperStyle.allCases) { style in
                                Label(style.title, systemImage: style.symbolName).tag(style)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 260)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("完成") {
                            showFullScreenCanvas = false
                        }
                        .fontWeight(.semibold)
                    }
                }
            }
            .presentationSizing(.page)
        }
        .sheet(item: Binding(
            get: { inspectedImageFilename.map { InspectedImage(id: $0) } },
            set: { inspectedImageFilename = $0?.id }
        )) { item in
            NavigationStack {
                Group {
                    if let uiImage = MediaStorageService.shared.loadImage(filename: item.id) {
                        ScrollView([.horizontal, .vertical]) {
                            Image(uiImage: uiImage)
                                .resizable()
                                .scaledToFit()
                                .padding()
                        }
                    } else {
                        ContentUnavailableView("无法加载图片", systemImage: "photo")
                    }
                }
                .navigationTitle("图片预览")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("关闭") { inspectedImageFilename = nil }
                    }
                }
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.image, .plainText, .utf8PlainText],
            allowsMultipleSelection: true
        ) { result in
            handleFileImport(result)
        }
        .fileExporter(
            isPresented: $showMarkdownExporter,
            document: MarkdownCardDocument(text: BackupService.markdownExport(for: card)),
            contentType: .plainText,
            defaultFilename: "\(card.displayTitle).md"
        ) { _ in }
        .alert("确定删除这张卡片？", isPresented: $showDeleteConfirm) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                deleteCard()
            }
        } message: {
            Text("删除后卡片及其手写和本地图片将无法恢复。")
        }
    }

    // MARK: - Sections

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("输入卡片标题（留空将自动提取首行摘要）", text: $card.title)
                .font(.title2.bold())
                .textFieldStyle(.plain)
                .onChange(of: card.title) { _, _ in
                    card.updatedAt = Date()
                    persistChanges()
                }

            // Deck, StickyColor & PaperStyle controls
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    Menu {
                        Button("未分类") {
                            card.deck = nil
                            persistChanges()
                        }
                        ForEach(decks) { deck in
                            Button {
                                card.deck = deck
                                persistChanges()
                            } label: {
                                Label(deck.name, systemImage: deck.iconName)
                            }
                        }
                    } label: {
                        Label(card.deck?.name ?? "未分类学科", systemImage: card.deck?.iconName ?? "folder")
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(.primary.opacity(0.07), in: Capsule())
                    }

                    // Sticky-note color dots
                    HStack(spacing: 6) {
                        ForEach(StickyColor.allCases) { swatch in
                            Button {
                                card.stickyColor = swatch
                                persistChanges()
                            } label: {
                                Circle()
                                    .fill(swatch.accentColor)
                                    .frame(width: 22, height: 22)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(.primary, lineWidth: card.stickyColor == swatch ? 2 : 0)
                                            .padding(-2)
                                    )
                            }
                            .buttonStyle(.plain)
                            .help(swatch.title)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(.primary.opacity(0.05), in: Capsule())

                    // Paper style menu
                    Menu {
                        ForEach(PaperStyle.allCases) { style in
                            Button {
                                card.paperStyle = style
                                persistChanges()
                            } label: {
                                Label(style.title, systemImage: style.symbolName)
                            }
                        }
                    } label: {
                        Label("纸张：\(card.paperStyle.title)", systemImage: card.paperStyle.symbolName)
                            .font(.subheadline)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(.primary.opacity(0.07), in: Capsule())
                    }
                }
            }

            // Tags editor
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(card.tags, id: \.self) { tag in
                        HStack(spacing: 4) {
                            Text("#\(tag)")
                                .font(.caption.weight(.medium))
                            Button {
                                card.tags.removeAll { $0 == tag }
                                persistChanges()
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption2)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(card.stickyColor.accentColor.opacity(0.16), in: Capsule())
                    }

                    HStack(spacing: 4) {
                        TextField("添加标签", text: $newTagText)
                            .font(.caption)
                            .frame(width: 84)
                            .onSubmit(addTag)
                        if !newTagText.trimmingCharacters(in: .whitespaces).isEmpty {
                            Button(action: addTag) {
                                Image(systemName: "plus.circle.fill")
                                    .font(.caption)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(.primary.opacity(0.06), in: Capsule())
                }
            }
        }
        .padding(16)
        .adaptiveGlassCard(cornerRadius: 20)
    }

    private var masterySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("掌握程度", systemImage: "gauge.with.dots.needle.67percent")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if card.isArchived {
                    HStack(spacing: 8) {
                        Label("已归档", systemImage: "archivebox.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.green)
                        Button("移回待复习") {
                            card.unarchive(to: .familiar)
                            persistChanges()
                            showToast("已移回主待复习流")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                } else {
                    Text("已复习 \(card.reviewCount) 次")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 8) {
                ForEach(MasteryLevel.allCases) { level in
                    let isSelected = card.masteryLevel == level
                    Button {
                        applyMastery(level)
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: level.symbolName)
                                .font(.callout)
                            Text(level == .mastered ? "已掌握·归档" : level.title)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .foregroundStyle(isSelected ? .white : level.tintColor)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(isSelected ? level.tintColor : level.tintColor.opacity(0.12))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .adaptiveGlassCard(cornerRadius: 20)
    }

    private var markdownSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Markdown 与 LaTeX 笔记", systemImage: "doc.richtext")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Picker("模式", selection: $isEditingMarkdown) {
                    Text("渲染预览").tag(false)
                    Text("编辑源码").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 180)
            }

            if isEditingMarkdown {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        snippetButton("行内公式", insert: " $x^2 + y^2 = r^2$ ")
                        snippetButton("块级公式", insert: "\n$$\n\\int_a^b f(x)\\,dx\n$$\n")
                        snippetButton("代码块", insert: "\n```swift\n\n```\n")
                        snippetButton("加粗", insert: "**重点**")
                        snippetButton("引用", insert: "\n> ")
                    }
                }

                TextEditor(text: $card.markdownBody)
                    .font(.system(.body, design: .monospaced))
                    .frame(minHeight: 190)
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .background(.background.opacity(0.7), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(.primary.opacity(0.1), lineWidth: 1)
                    )
                    .onChange(of: card.markdownBody) { _, _ in
                        card.updatedAt = Date()
                        persistChanges()
                    }
            } else if card.markdownBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button {
                    isEditingMarkdown = true
                } label: {
                    HStack {
                        Image(systemName: "plus.circle")
                        Text("点击输入 Markdown 文本、$LaTeX$ 公式或代码块")
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            } else {
                MarkdownWebView(
                    markdown: card.markdownBody,
                    fontSize: preferences.markdownFontSize
                )
            }
        }
        .padding(16)
        .adaptiveGlassCard(cornerRadius: 20)
    }

    private var imagesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("图片附件（\(card.imageFilenames.count)）", systemImage: "photo.on.rectangle.angled")
                    .font(.subheadline.weight(.semibold))
                Spacer()

                PhotosPicker(
                    selection: $selectedPhotoItems,
                    maxSelectionCount: 6,
                    matching: .images
                ) {
                    Label("照片库", systemImage: "photo.badge.plus")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    pasteFromClipboard()
                } label: {
                    Label("粘贴", systemImage: "doc.on.clipboard")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                if DocumentScannerView.isSupported {
                    Button {
                        showScanner = true
                    } label: {
                        Label("扫描", systemImage: "doc.viewfinder")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            if card.imageFilenames.isEmpty {
                Text("支持从照片库、剪贴板、文件或相机扫描添加错题图与笔记截图。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(card.imageFilenames, id: \.self) { filename in
                            ZStack(alignment: .topTrailing) {
                                if let image = MediaStorageService.shared.loadImage(filename: filename) {
                                    Image(uiImage: image)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 180, height: 140)
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                        .onTapGesture {
                                            inspectedImageFilename = filename
                                        }
                                }

                                Button {
                                    removeImage(filename)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.title3)
                                        .symbolRenderingMode(.palette)
                                        .foregroundStyle(.white, .black.opacity(0.65))
                                }
                                .padding(6)
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .adaptiveGlassCard(cornerRadius: 20)
    }

    private var handwritingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("手写便签画布", systemImage: "pencil.and.scribble")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if showHandwritingSection {
                    Button {
                        showFullScreenCanvas = true
                    } label: {
                        Label("全屏手写", systemImage: "arrow.up.left.and.arrow.down.right")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                Button(showHandwritingSection ? "收起" : "展开手写") {
                    withAnimation {
                        showHandwritingSection.toggle()
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if showHandwritingSection {
                PencilCanvasView(
                    drawingData: Binding(
                        get: { card.drawingData },
                        set: { card.drawingData = $0 }
                    ),
                    paperStyle: card.paperStyle,
                    stickyColor: card.stickyColor,
                    isEditable: true,
                    showToolPicker: false,
                    canvasHeight: 300
                ) { data, snapshot in
                    saveHandwriting(data: data, snapshot: snapshot)
                }
            } else if let thumbName = card.drawingThumbnailFilename,
                      let img = MediaStorageService.shared.loadImage(filename: thumbName) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 160)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .onTapGesture { showFullScreenCanvas = true }
            } else {
                Text("点击「展开手写」或「全屏手写」使用 Apple Pencil 直接书写公式、草图与便签。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .adaptiveGlassCard(cornerRadius: 20)
    }

    private var selfTestAnswerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: Binding(
                get: { card.hasSelfTestAnswer },
                set: {
                    card.hasSelfTestAnswer = $0
                    persistChanges()
                }
            )) {
                Label("开启自测答案区（复习时默认遮罩隐藏）", systemImage: "eye.slash")
                    .font(.subheadline.weight(.semibold))
            }

            if card.hasSelfTestAnswer {
                if isEditingMarkdown {
                    TextEditor(text: $card.answerMarkdown)
                        .font(.system(.body, design: .monospaced))
                        .frame(minHeight: 110)
                        .scrollContentBackground(.hidden)
                        .padding(10)
                        .background(.background.opacity(0.7), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .onChange(of: card.answerMarkdown) { _, _ in
                            card.updatedAt = Date()
                            persistChanges()
                        }
                } else {
                    if showSelfTestAnswer {
                        VStack(alignment: .leading, spacing: 8) {
                            if card.answerMarkdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Text("尚未填写自测答案，切换到「编辑源码」或点击下方「AI 提炼要点与答案」自动生成。")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                MarkdownWebView(
                                    markdown: card.answerMarkdown,
                                    fontSize: preferences.markdownFontSize
                                )
                            }
                            Button("隐藏答案") {
                                withAnimation { showSelfTestAnswer = false }
                            }
                            .font(.caption)
                            .buttonStyle(.bordered)
                        }
                    } else {
                        Button {
                            withAnimation { showSelfTestAnswer = true }
                        } label: {
                            HStack {
                                Image(systemName: "eye.fill")
                                Text("点击揭晓自测答案")
                                    .fontWeight(.medium)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 18)
                            .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(16)
        .adaptiveGlassCard(cornerRadius: 20)
    }

    private var aiAssistSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("AI 辅助整理（自定义 OpenAI 兼容 API）", systemImage: "sparkles")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if isRunningAI {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            HStack(spacing: 10) {
                Button {
                    Task { await runAIOCR() }
                } label: {
                    Label("图片/手写 OCR 转 Markdown", systemImage: "text.viewfinder")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isRunningAI)

                Button {
                    Task { await runAISummarize() }
                } label: {
                    Label("AI 提炼要点与自测答案", systemImage: "wand.and.stars")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(isRunningAI)
            }

            if let aiStatusMessage {
                Text(aiStatusMessage)
                    .font(.caption)
                    .foregroundStyle(.green)
            }
            if let aiErrorMessage {
                Text(aiErrorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding(16)
        .adaptiveGlassCard(cornerRadius: 20)
    }

    // MARK: - Helpers & Actions

    private func snippetButton(_ title: String, insert: String) -> some View {
        Button(title) {
            card.markdownBody += insert
            persistChanges()
        }
        .font(.caption)
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    private func addTag() {
        let cleaned = newTagText.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard !cleaned.isEmpty, !card.tags.contains(cleaned) else {
            newTagText = ""
            return
        }
        card.tags.append(cleaned)
        newTagText = ""
        persistChanges()
    }

    private func applyMastery(_ level: MasteryLevel) {
        let wasArchived = card.isArchived
        card.applyReviewMastery(level)
        persistChanges()
        if level.shouldAutoArchive && !wasArchived {
            showToast("已标记为「已掌握」并自动移入归档区")
            onArchived?(card)
        } else {
            showToast("掌握度已更新为「\(level.title)」")
        }
    }

    private func saveHandwriting(data: Data?, snapshot: UIImage?) {
        card.drawingData = data
        if let snapshot {
            card.drawingThumbnailFilename = try? MediaStorageService.shared.saveHandwritingThumbnail(
                snapshot,
                cardID: card.id
            )
        } else if data == nil, let oldThumb = card.drawingThumbnailFilename {
            MediaStorageService.shared.deleteFile(filename: oldThumb)
            card.drawingThumbnailFilename = nil
        }
        card.updatedAt = Date()
        persistChanges()
    }

    private func removeImage(_ filename: String) {
        card.imageFilenames.removeAll { $0 == filename }
        MediaStorageService.shared.deleteFile(filename: filename)
        persistChanges()
    }

    private func pasteFromClipboard() {
        let pasteboard = UIPasteboard.general
        if let image = pasteboard.image {
            if let name = try? MediaStorageService.shared.saveImage(image) {
                card.imageFilenames.append(name)
                persistChanges()
                showToast("已从剪贴板粘贴图片")
            }
        } else if let text = pasteboard.string, !text.isEmpty {
            if card.markdownBody.isEmpty {
                card.markdownBody = text
            } else {
                card.markdownBody += "\n\n" + text
            }
            persistChanges()
            showToast("已从剪贴板追加文本")
        } else {
            showToast("剪贴板中暂无图片或文本")
        }
    }

    private func importPickedPhotos(_ items: [PhotosPickerItem]) async {
        var added = 0
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self),
               let image = UIImage(data: data),
               let filename = try? MediaStorageService.shared.saveImage(image) {
                card.imageFilenames.append(filename)
                added += 1
            }
        }
        if added > 0 {
            persistChanges()
            showToast("已导入 \(added) 张图片")
        }
    }

    private func handleFileImport(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result else { return }
        var addedImages = 0
        var addedText = false
        for url in urls {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { continue }
            if let img = UIImage(data: data),
               let name = try? MediaStorageService.shared.saveImage(img) {
                card.imageFilenames.append(name)
                addedImages += 1
            } else if let str = String(data: data, encoding: .utf8), !str.isEmpty {
                card.markdownBody = card.markdownBody.isEmpty ? str : (card.markdownBody + "\n\n" + str)
                addedText = true
            }
        }
        persistChanges()
        if addedImages > 0 || addedText {
            showToast("文件导入完成")
        }
    }

    private func collectOCRImageData() -> [Data] {
        var list: [Data] = []
        if let drawingThumb = card.drawingThumbnailFilename,
           let data = MediaStorageService.shared.ocrImageData(filename: drawingThumb) {
            list.append(data)
        }
        for name in card.imageFilenames.prefix(4) {
            if let data = MediaStorageService.shared.ocrImageData(filename: name) {
                list.append(data)
            }
        }
        return list
    }

    private func runAIOCR() async {
        aiErrorMessage = nil
        aiStatusMessage = nil
        let images = collectOCRImageData()
        guard !images.isEmpty else {
            aiErrorMessage = "请先添加图片或绘制手写便签，再执行 OCR 识别。"
            return
        }
        isRunningAI = true
        defer { isRunningAI = false }

        do {
            let client = OpenAIClient()
            let md = try await client.ocrToMarkdown(
                config: preferences.currentOpenAIConfig(),
                imageDataList: images
            )
            if card.markdownBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                card.markdownBody = md
            } else {
                card.markdownBody += "\n\n---\n\n" + md
            }
            isEditingMarkdown = false
            persistChanges()
            aiStatusMessage = "OCR 识别成功，已写入 Markdown 笔记。"
        } catch {
            aiErrorMessage = error.localizedDescription
        }
    }

    private func runAISummarize() async {
        aiErrorMessage = nil
        aiStatusMessage = nil
        isRunningAI = true
        defer { isRunningAI = false }

        do {
            let client = OpenAIClient()
            let result = try await client.summarizeForReview(
                config: preferences.currentOpenAIConfig(),
                title: card.title,
                markdown: card.markdownBody,
                imageDataList: collectOCRImageData()
            )
            if card.markdownBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                card.markdownBody = result.keyPointsMarkdown
            } else {
                card.markdownBody += "\n\n### AI 复习要点\n\n" + result.keyPointsMarkdown
            }
            if let answer = result.selfTestAnswerMarkdown, !answer.isEmpty {
                card.hasSelfTestAnswer = true
                card.answerMarkdown = answer
            }
            isEditingMarkdown = false
            persistChanges()
            aiStatusMessage = "AI 复习要点与自测答案已生成。"
        } catch {
            aiErrorMessage = error.localizedDescription
        }
    }

    private func deleteCard() {
        for filename in card.imageFilenames {
            MediaStorageService.shared.deleteFile(filename: filename)
        }
        if let thumb = card.drawingThumbnailFilename {
            MediaStorageService.shared.deleteFile(filename: thumb)
        }
        modelContext.delete(card)
        try? modelContext.save()
        SnapshotSyncService.syncSnapshot(from: modelContext)
        onDeleted?()
        dismiss()
    }

    private func persistChanges() {
        card.updatedAt = Date()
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

private struct InspectedImage: Identifiable {
    let id: String
}
