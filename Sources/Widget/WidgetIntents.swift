import AppIntents
import WidgetKit
import MemoCardCore

/// Deck entity selectable when long-pressing the MemoCard Home Screen widget -> Edit Widget.
struct WidgetDeckEntity: AppEntity, Identifiable {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "学科/卡组"
    static var defaultQuery = WidgetDeckQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }

    static let allDecks = WidgetDeckEntity(id: "all", name: "全部学科")
}

struct WidgetDeckQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [WidgetDeckEntity] {
        let all = availableEntities()
        let set = Set(identifiers)
        let matched = all.filter { set.contains($0.id) }
        return matched.isEmpty ? [.allDecks] : matched
    }

    func suggestedEntities() async throws -> [WidgetDeckEntity] {
        availableEntities()
    }

    func defaultResult() async -> WidgetDeckEntity? {
        .allDecks
    }

    private func availableEntities() -> [WidgetDeckEntity] {
        let snapshot = SharedStorage.shared.loadWidgetSnapshot()
        let deckItems = snapshot.decks.map {
            WidgetDeckEntity(id: $0.id.uuidString, name: $0.name)
        }
        return [.allDecks] + deckItems
    }
}

enum WidgetSortAppEnum: String, AppEnum {
    case unfamiliarFirst
    case recentFirst
    case shuffled

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "轮播排序"
    static var caseDisplayRepresentations: [WidgetSortAppEnum: DisplayRepresentation] = [
        .unfamiliarFirst: "生疏优先",
        .recentFirst: "最近更新",
        .shuffled: "随机轮播"
    ]

    var coreSortMode: WidgetSortMode {
        switch self {
        case .unfamiliarFirst: return .unfamiliarFirst
        case .recentFirst: return .recentFirst
        case .shuffled: return .shuffled
        }
    }
}

/// Configurable WidgetKit intent allowing each Home Screen widget instance to pick a deck and priority mode.
struct ReviewWidgetConfigurationIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "配置复习小部件"
    static var description = IntentDescription("筛选桌面复习小部件展示的学科卡组与排序策略。")

    @Parameter(title: "学科/卡组", default: WidgetDeckEntity.allDecks)
    var deck: WidgetDeckEntity?

    @Parameter(title: "仅显示生疏与模糊", default: false)
    var onlyUnfamiliarOrVague: Bool

    @Parameter(title: "排序策略", default: .unfamiliarFirst)
    var sortMode: WidgetSortAppEnum

    var selectedDeckUUID: UUID? {
        guard let id = deck?.id, id != "all" else { return nil }
        return UUID(uuidString: id)
    }

    var stateKey: String {
        let deckKey = deck?.id ?? "all"
        return "\(deckKey)_\(onlyUnfamiliarOrVague ? "hard" : "all")_\(sortMode.rawValue)"
    }
}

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
