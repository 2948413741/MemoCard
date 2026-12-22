import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import WidgetKit
import MemoCardCore

/// Settings screen covering OpenAI-compatible API (Keychain), typography/sticky defaults,
/// desktop widget filtering, lossless JSON backup export/import, App Group status, and Ad Hoc OSLog diagnostics.
struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: [SortDescriptor(\Deck.sortOrder), SortDescriptor(\Deck.createdAt)])
    private var decks: [Deck]

    @State private var preferences = AppPreferences.shared
    @State private var widgetFilter = SharedStorage.shared.loadWidgetFilterConfig()
    @State private var syncedActiveCardCount = SharedStorage.shared.loadWidgetSnapshot().activeCards.count

    @State private var apiKeyDraft = ""
    @State private var apiKeySaved = false
    @State private var isTestingAI = false
    @State private var aiTestMessage: String?
    @State private var aiTestSucceeded = false

    @State private var backupDocument = MemoCardBackupDocument()
    @State private var showBackupExporter = false
    @State private var showBackupImporter = false
    @State private var backupStatusMessage: String?

    @State private var logs: [DiagnosticsService.LogItem] = []
    @State private var showDiagnosticsSheet = false
    @State private var showLogExporter = false
    @State private var logExportDocument = MarkdownCardDocument()

    var body: some View {
        Form {
            Section {
                TextField("API Base URL", text: $preferences.aiBaseURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)

                TextField("模型名称（如 gpt-4o-mini / gemini-2.5-flash）", text: $preferences.aiModel)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                SecureField("API Key（仅存本机 Keychain）", text: $apiKeyDraft)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                HStack(spacing: 12) {
                    Button("保存 Key 到 Keychain") {
                        do {
                            try KeychainStore.saveAPIKey(apiKeyDraft)
                            apiKeySaved = !apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            aiTestSucceeded = true
                            aiTestMessage = apiKeySaved ? "API Key 已安全保存至本机 Keychain。" : "已清除 Keychain 中的 API Key。"
                        } catch {
                            aiTestSucceeded = false
                            aiTestMessage = error.localizedDescription
                        }
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        Task { await testAIConnection() }
                    } label: {
                        if isTestingAI {
                            ProgressView().controlSize(.small)
                        } else {
                            Text("测试连通性")
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(isTestingAI)
                }

                if let aiTestMessage {
                    Text(aiTestMessage)
                        .font(.caption)
                        .foregroundStyle(aiTestSucceeded ? .green : .red)
                }
            } header: {
                Text("AI 助手（OpenAI 兼容 API）")
            } footer: {
                Text("API Key 仅保存在本机 iOS Keychain，绝不会写入代码仓库，也不会包含在导出的备份文件中。")
            }

            Section {
                Picker("小部件展示学科", selection: Binding<UUID?>(
                    get: { widgetFilter.selectedDeckID },
                    set: {
                        widgetFilter.selectedDeckID = $0
                        saveAndReloadWidgetFilter()
                    }
                )) {
                    Text("全部学科").tag(UUID?.none)
                    ForEach(decks) { deck in
                        Text(deck.name).tag(UUID?.some(deck.id))
                    }
                }

                Toggle("仅展示「生疏」与「模糊」卡片", isOn: Binding(
                    get: { widgetFilter.onlyUnfamiliarOrVague },
                    set: {
                        widgetFilter.onlyUnfamiliarOrVague = $0
                        saveAndReloadWidgetFilter()
                    }
                ))

                Picker("小部件轮播排序", selection: Binding(
                    get: { widgetFilter.sortMode },
                    set: {
                        widgetFilter.sortMode = $0
                        saveAndReloadWidgetFilter()
                    }
                )) {
                    ForEach(WidgetSortMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }

                Picker("图片卡片填充方式", selection: Binding(
                    get: { widgetFilter.imageFillMode },
                    set: {
                        widgetFilter.imageFillMode = $0
                        saveAndReloadWidgetFilter()
                    }
                )) {
                    ForEach(WidgetImageFillMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }

                Toggle("图片卡片显示右下角悬浮操作胶囊", isOn: Binding(
                    get: { widgetFilter.showOverlayControlsOnImageCards },
                    set: {
                        widgetFilter.showOverlayControlsOnImageCards = $0
                        saveAndReloadWidgetFilter()
                    }
                ))
            } header: {
                Text("桌面小部件筛选与外观配置")
            } footer: {
                Text("图片/手写卡片现已默认采用零边距满幅图库布局；关闭右下角悬浮胶囊可获得与系统照片小部件完全一致的纯净视觉。")
            }

            Section("阅读与新建便签默认项") {
                HStack {
                    Text("Markdown 字号：\(Int(preferences.markdownFontSize)) pt")
                    Slider(value: $preferences.markdownFontSize, in: 13...24, step: 1)
                }

                Picker("默认便签底色", selection: $preferences.defaultStickyColor) {
                    ForEach(StickyColor.allCases) { color in
                        Text(color.title).tag(color)
                    }
                }

                Picker("默认手写纸张", selection: $preferences.defaultPaperStyle) {
                    ForEach(PaperStyle.allCases) { style in
                        Label(style.title, systemImage: style.symbolName).tag(style)
                    }
                }
            }

            Section {
                Button {
                    prepareAndExportBackup()
                } label: {
                    Label("导出全量备份（含图片、手写与归档）", systemImage: "square.and.arrow.up")
                }

                Button {
                    showBackupImporter = true
                } label: {
                    Label("从备份文件恢复/合并卡片", systemImage: "square.and.arrow.down")
                }

                if let backupStatusMessage {
                    Text(backupStatusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("离线数据备份与恢复")
            } footer: {
                Text("通过系统“文件”选择器导出/导入完整 JSON 备份（可直接存入 iCloud Drive，无需 CloudKit 证书权限；自动剔除 API Key）。")
            }

            Section {
                LabeledContent("Bundle ID", value: Bundle.main.bundleIdentifier ?? "未知")
                LabeledContent(
                    "版本",
                    value: "\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"))"
                )
                LabeledContent("共享存储状态", value: SharedStorage.shared.storageStatusSummary)
                LabeledContent("已同步到小部件卡片数", value: "\(syncedActiveCardCount) 张")

                Button {
                    SnapshotSyncService.syncSnapshot(from: modelContext)
                    syncedActiveCardCount = SharedStorage.shared.loadWidgetSnapshot().activeCards.count
                    backupStatusMessage = "已手动刷新桌面小部件快照（共 \(syncedActiveCardCount) 张待复习卡片）。"
                } label: {
                    Label("立即同步桌面小部件快照", systemImage: "arrow.triangle.2.circlepath")
                }

                Button {
                    logs = DiagnosticsService.collectRecentLogs()
                    showDiagnosticsSheet = true
                } label: {
                    Label("查看应用内诊断日志（OSLogStore）", systemImage: "stethoscope")
                }
            } header: {
                Text("证书、小部件与 Ad Hoc 诊断")
            } footer: {
                Text("若使用 Ad Hoc（get-task-allow=false）证书自签运行，可通过内置日志配合云端 .dSYM 排查异常。")
            }
        }
        .navigationTitle("设置与诊断")
        .onAppear {
            apiKeyDraft = KeychainStore.loadAPIKey()
            apiKeySaved = !apiKeyDraft.isEmpty
            widgetFilter = SharedStorage.shared.loadWidgetFilterConfig()
            syncedActiveCardCount = SharedStorage.shared.loadWidgetSnapshot().activeCards.count
        }
        .fileExporter(
            isPresented: $showBackupExporter,
            document: backupDocument,
            contentType: .json,
            defaultFilename: "MemoCard-Backup-\(formattedDateStamp()).json"
        ) { result in
            switch result {
            case .success:
                backupStatusMessage = "备份导出成功。"
            case .failure(let error):
                backupStatusMessage = "导出失败：\(error.localizedDescription)"
            }
        }
        .fileImporter(
            isPresented: $showBackupImporter,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                do {
                    let summary = try BackupService.restoreBackup(from: url, into: modelContext)
                    backupStatusMessage = "恢复完成：新增 \(summary.importedDecks) 个学科、\(summary.importedCards) 张卡片（跳过已存在 \(summary.skippedExistingCards) 张）。"
                } catch {
                    backupStatusMessage = "恢复失败：\(error.localizedDescription)"
                }
            case .failure(let error):
                backupStatusMessage = "选择文件失败：\(error.localizedDescription)"
            }
        }
        .sheet(isPresented: $showDiagnosticsSheet) {
            NavigationStack {
                List {
                    if logs.isEmpty {
                        ContentUnavailableView("暂无近期进程日志", systemImage: "doc.text.magnifyingglass")
                    } else {
                        ForEach(logs) { item in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(item.level)
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(.secondary.opacity(0.15), in: Capsule())
                                    Text(item.category)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text(item.date, style: .time)
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                                Text(item.message)
                                    .font(.caption.monospaced())
                                    .textSelection(.enabled)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
                .navigationTitle("诊断日志")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("关闭") { showDiagnosticsSheet = false }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            logExportDocument = MarkdownCardDocument(
                                text: DiagnosticsService.exportReportText(logs: logs)
                            )
                            showLogExporter = true
                        } label: {
                            Label("导出日志", systemImage: "square.and.arrow.up")
                        }
                    }
                }
                .fileExporter(
                    isPresented: $showLogExporter,
                    document: logExportDocument,
                    contentType: .plainText,
                    defaultFilename: "MemoCard-Diagnostics-\(formattedDateStamp()).txt"
                ) { _ in }
            }
        }
    }

    private func testAIConnection() async {
        isTestingAI = true
        aiTestMessage = nil
        defer { isTestingAI = false }
        do {
            try KeychainStore.saveAPIKey(apiKeyDraft)
            let client = OpenAIClient()
            let reply = try await client.testConnection(config: preferences.currentOpenAIConfig())
            aiTestSucceeded = true
            aiTestMessage = "连接成功！模型返回：\(reply.prefix(80))"
        } catch {
            aiTestSucceeded = false
            aiTestMessage = error.localizedDescription
        }
    }

    private func prepareAndExportBackup() {
        do {
            backupDocument = try BackupService.buildBackupDocument(from: modelContext)
            showBackupExporter = true
        } catch {
            backupStatusMessage = "生成备份失败：\(error.localizedDescription)"
        }
    }

    private func saveAndReloadWidgetFilter() {
        SharedStorage.shared.saveWidgetFilterConfig(widgetFilter)
        SnapshotSyncService.syncSnapshot(from: modelContext)
        syncedActiveCardCount = SharedStorage.shared.loadWidgetSnapshot().activeCards.count
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func formattedDateStamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmm"
        return formatter.string(from: Date())
    }
}
