import AppIntents
import UIKit
import MemoCardCore

/// Single-target iPadOS Shortcuts intent: draws the next highest-priority active review card.
/// Works even in the no-widget single-target fallback build!
struct DrawReviewCardShortcutIntent: AppIntent {
    static var title: LocalizedStringResource = "抽一张待复习卡片"
    static var description = IntentDescription("从墨卡（MemoCard）中按生疏优先抽取一张未掌握的复习卡片。")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let snapshot = SharedStorage.shared.loadWidgetSnapshot()
        let key = "shortcut_default"
        let offset = SharedStorage.shared.rotationOffset(for: key)
        guard let card = snapshot.card(at: offset, sortMode: .unfamiliarFirst) else {
            return .result(dialog: "太棒了！墨卡中当前没有待复习卡片，全部已掌握归档。")
        }
        SharedStorage.shared.advanceRotationOffset(for: key)
        let summary = card.excerpt.isEmpty ? "（含图片或手写便签内容，请打开墨卡查看）" : card.excerpt
        return .result(dialog: "【\(card.masteryLevel.title)】\(card.title)\n\(summary)")
    }
}

/// Opens MemoCard directly into a brand-new Apple Pencil handwritten sticky note.
struct OpenNewHandwritingShortcutIntent: AppIntent {
    static var title: LocalizedStringResource = "新建手写便签"
    static var description = IntentDescription("打开墨卡并立即新建一张 Apple Pencil 手写便签卡片。")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        if let url = URL(string: "memocard://new-handwriting") {
            await UIApplication.shared.open(url)
        }
        return .result()
    }
}

/// Opens MemoCard directly into full-screen Immersive Review Mode.
struct StartImmersiveReviewShortcutIntent: AppIntent {
    static var title: LocalizedStringResource = "开始沉浸复习"
    static var description = IntentDescription("打开墨卡并立即进入全屏沉浸复习模式。")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        if let url = URL(string: "memocard://review") {
            await UIApplication.shared.open(url)
        }
        return .result()
    }
}

struct MemoCardAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: DrawReviewCardShortcutIntent(),
            phrases: [
                "用 \(.applicationName) 抽一张复习卡",
                "在 \(.applicationName) 抽取待复习卡片"
            ],
            shortTitle: "抽一张复习卡",
            systemImageName: "rectangle.stack.fill"
        )
        AppShortcut(
            intent: OpenNewHandwritingShortcutIntent(),
            phrases: [
                "用 \(.applicationName) 新建手写便签",
                "在 \(.applicationName) 记一张手写卡"
            ],
            shortTitle: "新建手写便签",
            systemImageName: "pencil.tip"
        )
        AppShortcut(
            intent: StartImmersiveReviewShortcutIntent(),
            phrases: [
                "用 \(.applicationName) 开始沉浸复习"
            ],
            shortTitle: "开始沉浸复习",
            systemImageName: "play.circle.fill"
        )
    }
}
