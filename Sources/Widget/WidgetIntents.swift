import AppIntents
import WidgetKit
import MemoCardCore

/// Interactive Widget button intent: advances to the next active review card immediately.
struct NextCardWidgetIntent: AppIntent {
    static var title: LocalizedStringResource = "换一张复习卡片"
    static var openAppWhenRun: Bool = false

    @Parameter(title: "StateKey")
    var stateKey: String

    init() {
        self.stateKey = "all_all_unfamiliarFirst"
    }

    init(stateKey: String) {
        self.stateKey = stateKey
    }

    func perform() async throws -> some IntentResult {
        SharedStorage.shared.advanceRotationOffset(for: stateKey)
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

/// Interactive Widget button intent: marks the currently displayed card as Mastered & archives it immediately.
struct MarkMasteredWidgetIntent: AppIntent {
    static var title: LocalizedStringResource = "标记已掌握并归档"
    static var openAppWhenRun: Bool = false

    @Parameter(title: "CardID")
    var cardID: String

    init() {
        self.cardID = ""
    }

    init(cardID: UUID) {
        self.cardID = cardID.uuidString
    }

    func perform() async throws -> some IntentResult {
        if let uuid = UUID(uuidString: cardID) {
            SharedStorage.shared.recordMasteredFromWidget(cardID: uuid)
            WidgetCenter.shared.reloadAllTimelines()
        }
        return .result()
    }
}
