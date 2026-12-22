import Foundation

/// Four-level mastery taxonomy governing review priority and automatic archiving.
public enum MasteryLevel: Int, Codable, CaseIterable, Identifiable, Sendable {
    case unfamiliar = 0
    case vague = 1
    case familiar = 2
    case mastered = 3

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .unfamiliar: return "生疏"
        case .vague: return "模糊"
        case .familiar: return "熟悉"
        case .mastered: return "已掌握"
        }
    }

    public var shortHint: String {
        switch self {
        case .unfamiliar: return "需要高频重点复习"
        case .vague: return "有印象但不稳固"
        case .familiar: return "基本掌握，偶尔巩固"
        case .mastered: return "已掌握，自动移入归档"
        }
    }

    public var symbolName: String {
        switch self {
        case .unfamiliar: return "flame.fill"
        case .vague: return "cloud.fog.fill"
        case .familiar: return "leaf.fill"
        case .mastered: return "checkmark.seal.fill"
        }
    }

    /// Whether transitioning to this level automatically archives the card out of the active review stream.
    public var shouldAutoArchive: Bool {
        self == .mastered
    }

    /// Lower score means higher urgency in "生疏优先" review sorting.
    public var reviewPriorityRank: Int {
        rawValue
    }

    /// Active (non-archived) mastery levels shown in the main review stream.
    public static var activeLevels: [MasteryLevel] {
        [.unfamiliar, .vague, .familiar]
    }
}
