import SwiftUI
import MemoCardCore

/// Adaptive Liquid Glass surface modifier for iPadOS 26/27 with material fallback.
struct AdaptiveGlassCardModifier: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            content
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(.white.opacity(0.25), lineWidth: 0.75)
                )
        }
    }
}

struct AdaptiveGlassCapsuleModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular, in: Capsule())
        } else {
            content
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(.white.opacity(0.25), lineWidth: 0.75)
                )
        }
    }
}

extension View {
    func adaptiveGlassCard(cornerRadius: CGFloat = 20) -> some View {
        modifier(AdaptiveGlassCardModifier(cornerRadius: cornerRadius))
    }

    func adaptiveGlassCapsule() -> some View {
        modifier(AdaptiveGlassCapsuleModifier())
    }
}

/// Vector paper pattern drawn underneath the PencilKit sticky-note canvas.
struct PaperBackgroundView: View {
    let style: PaperStyle
    let stickyColor: StickyColor
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            stickyColor.surfaceColor(for: colorScheme)

            Canvas { context, size in
                let lineColor: Color = colorScheme == .dark
                    ? Color.white.opacity(0.08)
                    : Color.black.opacity(0.07)

                switch style {
                case .blank:
                    break

                case .grid:
                    let step: CGFloat = 28
                    var path = Path()
                    var x: CGFloat = step
                    while x < size.width {
                        path.move(to: CGPoint(x: x, y: 0))
                        path.addLine(to: CGPoint(x: x, y: size.height))
                        x += step
                    }
                    var y: CGFloat = step
                    while y < size.height {
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: size.width, y: y))
                        y += step
                    }
                    context.stroke(path, with: .color(lineColor), lineWidth: 0.75)

                case .lined:
                    let step: CGFloat = 34
                    var path = Path()
                    var y: CGFloat = step
                    while y < size.height {
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: size.width, y: y))
                        y += step
                    }
                    context.stroke(path, with: .color(lineColor), lineWidth: 0.9)

                case .dot:
                    let step: CGFloat = 26
                    var y: CGFloat = step
                    while y < size.height {
                        var x: CGFloat = step
                        while x < size.width {
                            let dot = CGRect(x: x - 1.1, y: y - 1.1, width: 2.2, height: 2.2)
                            context.fill(Path(ellipseIn: dot), with: .color(lineColor.opacity(1.6)))
                            x += step
                        }
                        y += step
                    }
                }
            }
            .allowsHitTesting(false)
        }
    }
}

/// Reusable Mastery pill badge used across card wall, detail, archive, and review views.
struct MasteryBadgeView: View {
    let level: MasteryLevel
    var compact: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: level.symbolName)
                .font(.system(size: compact ? 10 : 11, weight: .semibold))
            Text(level.title)
                .font(.system(size: compact ? 11 : 12, weight: .semibold))
        }
        .foregroundStyle(level.tintColor)
        .padding(.horizontal, compact ? 8 : 10)
        .padding(.vertical, compact ? 3 : 5)
        .background(level.tintColor.opacity(0.14), in: Capsule())
    }
}
