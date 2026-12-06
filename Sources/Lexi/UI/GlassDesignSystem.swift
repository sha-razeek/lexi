import AppKit
import SwiftUI

// MARK: - Color Helpers

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (99, 102, 241)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: 1.0
        )
    }

    static func posAccent(for pos: String) -> Color {
        switch pos.lowercased() {
        case "noun", "name": return Color(hex: "#60A5FA")
        case "verb": return Color(hex: "#34D399")
        case "adj": return Color(hex: "#FBBF24")
        case "adv": return Color(hex: "#C084FC")
        case "prep", "conj", "det", "art": return Color(hex: "#38BDF8")
        case "pron": return Color(hex: "#F472B6")
        case "intj", "phrase", "proverb": return Color(hex: "#FB923C")
        default: return Color(hex: "#94A3B8")
        }
    }
}

// MARK: - Modern Liquid Glass Modifiers (macOS 26+ Native Glass + macOS 15 Vibrancy Fallback)

struct AdaptiveGlassPill: ViewModifier {
    var tint: Color?
    var interactive: Bool = true

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
                .glassEffect(
                    {
                        var g = Glass.regular
                        if let tint { g = g.tint(tint.opacity(0.22)) }
                        if interactive { g = g.interactive() }
                        return g
                    }(),
                    in: Capsule()
                )
        } else {
            content
                .background(
                    Capsule()
                        .fill(.ultraThinMaterial)
                        .overlay(
                            Capsule()
                                .fill((tint ?? .white).opacity(tint == nil ? 0.06 : 0.16))
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [.white.opacity(0.32), .white.opacity(0.08)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ),
                                    lineWidth: 0.75
                                )
                        )
                )
        }
    }
}

struct AdaptiveGlassCard: ViewModifier {
    var cornerRadius: CGFloat = 14
    var tint: Color? = nil

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.primary.opacity(0.045))
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill((tint ?? .clear).opacity(0.08))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [.white.opacity(0.24), .white.opacity(0.05)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.65
                            )
                    )
            )
    }
}

extension View {
    func adaptiveGlassPill(tint: Color? = nil, interactive: Bool = true) -> some View {
        modifier(AdaptiveGlassPill(tint: tint, interactive: interactive))
    }

    func adaptiveGlassCard(cornerRadius: CGFloat = 14, tint: Color? = nil) -> some View {
        modifier(AdaptiveGlassCard(cornerRadius: cornerRadius, tint: tint))
    }
}

// MARK: - Subtle Glass Icon Button

struct GlassIconButton: View {
    let systemName: String
    var isActive: Bool = false
    var activeColor: Color = .accentColor
    var helpText: String = ""
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isActive ? activeColor : (isHovered ? .primary : .secondary))
                .frame(width: 26, height: 26)
                .background(
                    Circle()
                        .fill(
                            isActive
                                ? activeColor.opacity(0.18)
                                : (isHovered ? Color.primary.opacity(0.1) : Color.primary.opacity(0.04))
                        )
                )
                .overlay(
                    Circle()
                        .strokeBorder(
                            isActive ? activeColor.opacity(0.35) : Color.white.opacity(isHovered ? 0.28 : 0.12),
                            lineWidth: 0.6
                        )
                )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(helpText)
    }
}

// MARK: - Wrapping Flow Layout for Synonym / Tag Chips

struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 320
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > maxWidth && x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }
        return CGSize(width: maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX && x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }
    }
}
