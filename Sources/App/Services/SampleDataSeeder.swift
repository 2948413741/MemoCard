import Foundation
import SwiftData
import MemoCardCore

@MainActor
enum SampleDataSeeder {
    private static let seededKey = "memocard.hasSeededStarterCards.v1"

    static func seedIfNeeded(in context: ModelContext) {
        guard !UserDefaults.standard.bool(forKey: seededKey) else { return }

        let existing = (try? context.fetchCount(FetchDescriptor<StudyCard>())) ?? 0
        guard existing == 0 else {
            UserDefaults.standard.set(true, forKey: seededKey)
            return
        }

        let mathDeck = Deck(name: "数学与公式", iconName: "function", colorHex: "#4F46E5", sortOrder: 0)
        let studyDeck = Deck(name: "速记便签", iconName: "note.text", colorHex: "#20C997", sortOrder: 1)
        context.insert(mathDeck)
        context.insert(studyDeck)

        let card1 = StudyCard(
            title: "欧拉公式与泰勒级数（LaTeX 示例）",
            markdownBody: """
            对于任意实数 $x$，欧拉公式建立了指数函数与三角函数的联系：

            $$e^{ix} = \\cos x + i \\sin x$$

            当 $x = \\pi$ 时，得到经典恒等式 $e^{i\\pi} + 1 = 0$。

            ```python
            import cmath
            print(round(abs(cmath.exp(1j * cmath.pi) + 1), 12))
            ```
            """,
            answerMarkdown: """
            推导关键：将 $e^z$、$\\sin x$、$\\cos x$ 在 $x=0$ 处做麦克劳林展开并比较实部与虚部。
            """,
            hasSelfTestAnswer: true,
            paperStyle: .grid,
            stickyColor: .sky,
            masteryLevel: .unfamiliar,
            deck: mathDeck,
            tags: ["高等数学", "公式"]
        )

        let card2 = StudyCard(
            title: "高效使用墨卡：手写 + 掌握度归档",
            markdownBody: """
            - **快速录入**：点击顶部按钮可直接新建 **Apple Pencil 手写便签**、粘贴剪贴板图片/文本，或拍照扫描题目。
            - **AI 助手**：在设置中填入兼容 OpenAI 的 API 与 Key（仅存本机 Keychain），即可一键把图片或手写公式 OCR 转成 Markdown。
            - **防积压归档**：复习时标为 **「已掌握」**，卡片将自动移入左侧「已掌握归档」，让主界面与桌面小部件始终保持清爽！
            """,
            paperStyle: .dot,
            stickyColor: .cream,
            masteryLevel: .vague,
            deck: studyDeck,
            tags: ["使用指南"]
        )

        let card3 = StudyCard(
            title: "已归档示例：掌握后自动移出待复习流",
            markdownBody: """
            这张卡片已标记为 **已掌握**，因此不会出现在主便签墙和桌面小部件中。

            你可以随时在左侧 **已掌握归档** 中搜索查看、随机抽查，或一键解档重新复习。
            """,
            paperStyle: .lined,
            stickyColor: .mint,
            masteryLevel: .mastered,
            isArchived: true,
            archivedAt: Date(),
            deck: studyDeck,
            tags: ["归档示例"]
        )

        context.insert(card1)
        context.insert(card2)
        context.insert(card3)

        try? context.save()
        UserDefaults.standard.set(true, forKey: seededKey)
        SnapshotSyncService.syncSnapshot(from: context)
    }
}
