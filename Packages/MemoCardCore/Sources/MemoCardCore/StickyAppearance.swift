import Foundation

/// Sticky-note pastel palette for visual grouping on the iPad card wall and widgets.
public enum StickyColor: String, Codable, CaseIterable, Identifiable, Sendable {
    case cream
    case sky
    case mint
    case lavender
    case peach
    case graphite

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .cream: return "暖米黄"
        case .sky: return "晴空蓝"
        case .mint: return "薄荷绿"
        case .lavender: return "丁香紫"
        case .peach: return "蜜桃粉"
        case .graphite: return "素雅灰"
        }
    }

    /// Light-mode hex tint for SwiftUI/WidgetKit surfaces.
    public var lightHex: String {
        switch self {
        case .cream: return "#FFF9DB"
        case .sky: return "#E7F5FF"
        case .mint: return "#E6FCF5"
        case .lavender: return "#F3F0FF"
        case .peach: return "#FFF0F6"
        case .graphite: return "#F1F3F5"
        }
    }

    /// Dark-mode hex tint preserving readability and Liquid Glass contrast.
    public var darkHex: String {
        switch self {
        case .cream: return "#3A341F"
        case .sky: return "#1B2E40"
        case .mint: return "#18362D"
        case .lavender: return "#2B2440"
        case .peach: return "#3D222E"
        case .graphite: return "#25262B"
        }
    }

    /// Accent bar / border hex color.
    public var accentHex: String {
        switch self {
        case .cream: return "#F59F00"
        case .sky: return "#339AF0"
        case .mint: return "#20C997"
        case .lavender: return "#845EF7"
        case .peach: return "#F06595"
        case .graphite: return "#868E96"
        }
    }
}

/// Paper background pattern for the PencilKit handwritten sticky-note canvas.
public enum PaperStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case blank
    case grid
    case lined
    case dot

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .blank: return "空白"
        case .grid: return "方格"
        case .lined: return "横线"
        case .dot: return "点阵"
        }
    }

    public var symbolName: String {
        switch self {
        case .blank: return "rectangle"
        case .grid: return "grid"
        case .lined: return "line.3.horizontal"
        case .dot: return "circle.grid.3x3"
        }
    }
}
