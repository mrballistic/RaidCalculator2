//
//  Datasheet.swift
//  RaidCalculator2
//
//  SPIKE (throwaway): the site's Datasheet design system, in SwiftUI. Tokens,
//  type and the small components. The values come from
//  RaidCalculator-web/docs/design/datasheet/README.md.
//

import CoreText
import SwiftUI
import UIKit

// MARK: - Colour

enum DS {
    // nonisolated: SwiftUI resolves the colour on its async render thread, and a
    // main-actor closure traps there.
    nonisolated private static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        })
    }

    /// Page.
    static let paper = dynamic(0xF7F3EA, 0x1C1B19)
    /// Field and menu fill only.
    static let surface = dynamic(0xFFFFFF, 0x2A2926)
    /// Text, the figure, rules, control outlines, data marks.
    static let ink = dynamic(0x0B0B0B, 0xF4F2EC)
    /// Labels, captions.
    static let ink2 = dynamic(0x3D3D3A, 0xC9C6BE)
    /// Notes, unused hatch, empty-bay outline.
    static let ink3 = dynamic(0x5E5E59, 0xA19E96)
    /// Things you can touch. Never a data colour.
    static let accent = dynamic(0xC22500, 0xFF6B3D)
    static let danger = dynamic(0xA8123A, 0xFF8C9A)
    /// Text on an ink fill.
    static let onInk = dynamic(0xF7F3EA, 0x1C1B19)
    /// Row separators only, never a control boundary.
    static let rule = dynamic(0xC3C0B9, 0x585754)

    static let margin: CGFloat = 20
    static let outline: CGFloat = 1.5
}

// MARK: - Type

enum DSFont {
    /// Registers the bundled Archivo variable font once, for this process.
    private static let registered: Bool = {
        guard let url = Bundle.main.url(forResource: "Archivo", withExtension: "ttf") else { return false }
        return CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }()

    /// Archivo at a point on its weight (100–900) and width (62–125) axes.
    static func font(size: CGFloat, weight: CGFloat, width: CGFloat) -> UIFont {
        _ = registered
        let wght = 0x7767_6874, wdth = 0x7764_7468
        let descriptor = UIFontDescriptor(fontAttributes: [
            .family: "Archivo",
            UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): [wght: weight, wdth: width],
        ])
        return UIFont(descriptor: descriptor, size: size)
    }
}

/// Archivo, scaled with Dynamic Type.
private struct DSType: ViewModifier {
    let size: CGFloat
    let weight: CGFloat
    let width: CGFloat
    let scales: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize))
        let scaled = scales ? UIFontMetrics.default.scaledValue(for: size, compatibleWith: traits) : size
        content.font(Font(DSFont.font(size: scaled, weight: weight, width: width)).monospacedDigit())
    }
}

/// Archivo as the default font of everything inside, scaled with Dynamic
/// Type, for text that takes no size of its own (row titles, stepper values).
private struct DSDefaultFont: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize))
        let scaled = UIFontMetrics.default.scaledValue(for: 16, compatibleWith: traits)
        content.environment(\.font, Font(DSFont.font(size: scaled, weight: 400, width: 100)))
    }
}

extension View {
    func dsDefaultFont() -> some View { modifier(DSDefaultFont()) }

    func dsType(_ size: CGFloat, weight: CGFloat = 400, width: CGFloat = 100, scales: Bool = true) -> some View {
        modifier(DSType(size: size, weight: weight, width: width, scales: scales))
    }

    /// Group label: SETUP, DRIVES, USABLE CAPACITY.
    func dsGroupLabel() -> some View {
        dsType(12.5, weight: 800)
            .textCase(.uppercase)
            .kerning(1.25)
            .foregroundStyle(DS.ink)
    }

    /// Small figure: +4 TB, counts, compare figures.
    func dsSmallFigure(_ size: CGFloat = 24) -> some View {
        dsType(size, weight: 900, width: 75).foregroundStyle(DS.ink)
    }
}

// MARK: - Rules

/// The 3 pt ink rule that opens a section.
struct DSSectionRule: View {
    var body: some View {
        Rectangle().fill(DS.ink).frame(height: 3)
    }
}

/// The 1 pt hairline between rows.
struct DSHairline: View {
    var body: some View {
        Rectangle().fill(DS.rule).frame(height: 1)
    }
}

/// A section: the rule, its label, then rows with hairlines between them.
struct DSSection<Content: View>: View {
    let title: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DSSectionRule()
            if let title {
                Text(title)
                    .dsGroupLabel()
                    .padding(.top, 12)
                    .padding(.bottom, 6)
                    .accessibilityAddTraits(.isHeader)
            }
            content
        }
        .padding(.top, 28)
    }
}

/// One row: label left, anything right, 52 pt tall, hairline beneath.
struct DSRow<Trailing: View>: View {
    let label: String
    @ViewBuilder let trailing: Trailing

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                Text(label)
                    .dsType(16, weight: 400)
                    .foregroundStyle(DS.ink)
                Spacer(minLength: 8)
                trailing
            }
            .frame(minHeight: 52)
            DSHairline()
        }
    }
}

// MARK: - Controls

/// The value side of a select row: the value and an up/down chevron, on a
/// Liquid Glass capsule.
struct DSSelectValue: View {
    let text: String
    var isAccent = false
    var isPlaceholder = false

    var body: some View {
        HStack(spacing: 6) {
            if !text.isEmpty {
                Text(text)
                    .dsType(16, weight: isPlaceholder ? 400 : 700)
                    .foregroundStyle(isAccent ? DS.accent : isPlaceholder ? DS.ink3 : DS.ink)
            }
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(isAccent ? DS.accent : DS.ink)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 36)
        .glassEffect(.regular.interactive(), in: .capsule)
    }
}

/// Value in weight 800, then two 44 pt square outlined buttons, 6 pt apart.
struct DSStepper: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    let identifier: String

    var body: some View {
        DSRow(label: title) {
            HStack(spacing: 6) {
                Text(value, format: .number)
                    .dsType(18, weight: 800)
                    .foregroundStyle(DS.ink)
                    .contentTransition(.numericText())
                    .padding(.trailing, 10)
                    .accessibilityIdentifier(identifier)
                button("minus", enabled: value > range.lowerBound) { value -= 1 }
                    .accessibilityLabel(Text("Decrement"))
                button("plus", enabled: value < range.upperBound) { value += 1 }
                    .accessibilityLabel(Text("Increment"))
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func button(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .bold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(DSSquareButtonStyle())
        .disabled(!enabled)
    }
}

/// Square outlined button that fills with ink while pressed.
struct DSSquareButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(configuration.isPressed ? DS.onInk : isEnabled ? DS.ink : DS.ink3)
            .background(configuration.isPressed ? DS.ink : .clear)
            .overlay(Rectangle().strokeBorder(isEnabled ? DS.ink : DS.ink3, lineWidth: DS.outline))
            .animation(.easeOut(duration: configuration.isPressed ? 0 : 0.18), value: configuration.isPressed)
    }
}

/// Primary: ink fill. Outlined: 1.5 pt ink outline. Both 48 pt tall, weight 700.
struct DSButtonStyle: ButtonStyle {
    enum Kind { case primary, outlined }
    var kind: Kind = .outlined

    func makeBody(configuration: Configuration) -> some View {
        let filled = kind == .primary || configuration.isPressed
        configuration.label
            .dsType(16, weight: 700)
            .foregroundStyle(filled ? DS.onInk : DS.ink)
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, 16)
            .background(filled ? DS.ink : .clear)
            .overlay(Rectangle().strokeBorder(DS.ink, lineWidth: DS.outline))
            .contentShape(Rectangle())
            .animation(.easeOut(duration: configuration.isPressed ? 0 : 0.18), value: configuration.isPressed)
    }
}

/// Text button: accent, weight 700, a 2 pt underline 4 pt below, 44 pt target.
struct DSTextButtonStyle: ButtonStyle {
    var color: Color = DS.accent

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .dsType(16, weight: 700)
            .multilineTextAlignment(.leading)
            .foregroundStyle(color)
            .padding(.bottom, 4)
            .overlay(alignment: .bottom) { Rectangle().fill(color).frame(height: 2) }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// Caution or advice: outlined. Error: ink fill.
struct DSNotice<Action: View>: View {
    enum Kind { case advice, error }
    let kind: Kind
    let text: String
    /// On the text alone. An identifier on the whole notice would replace
    /// the one on a button inside it.
    var textIdentifier: String? = nil
    @ViewBuilder let action: Action

    var body: some View {
        let isError = kind == .error
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "info.circle")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(isError ? DS.onInk : DS.ink)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(text)
                    .dsType(15, weight: isError ? 600 : 400)
                    .foregroundStyle(isError ? DS.onInk : DS.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(textIdentifier ?? "")
                action
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(isError ? DS.ink : .clear)
        .overlay(Rectangle().strokeBorder(DS.ink, lineWidth: DS.outline))
    }
}

extension DSNotice where Action == EmptyView {
    init(kind: Kind, text: String) {
        self.init(kind: kind, text: text) { EmptyView() }
    }
}

// MARK: - Data marks

/// Parallel diagonal lines, cut to the rect. `rising` runs bottom-left to top-right.
nonisolated struct DSHatch: Shape {
    var pitch: CGFloat
    var rising = true

    func path(in rect: CGRect) -> Path {
        var path = Path()
        var offset = -rect.height
        while offset < rect.width {
            let start = max(0, -offset)
            let end = min(rect.height, rect.width - offset)
            if end > start {
                if rising {
                    path.move(to: CGPoint(x: rect.minX + offset + start, y: rect.maxY - start))
                    path.addLine(to: CGPoint(x: rect.minX + offset + end, y: rect.maxY - end))
                } else {
                    path.move(to: CGPoint(x: rect.minX + offset + start, y: rect.minY + start))
                    path.addLine(to: CGPoint(x: rect.minX + offset + end, y: rect.minY + end))
                }
            }
            offset += pitch
        }
        return path
    }
}

/// A grid of dots, for mirrors.
nonisolated struct DSDots: Shape {
    var pitch: CGFloat
    var radius: CGFloat = 1

    func path(in rect: CGRect) -> Path {
        var path = Path()
        var y = rect.minY + pitch / 2
        while y < rect.maxY {
            var x = rect.minX + pitch / 2
            while x < rect.maxX {
                path.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
                x += pitch
            }
            y += pitch
        }
        return path
    }
}

/// One slice of a drive. Monochrome: roles differ by pattern, never by colour.
struct DSSegment: View {
    let role: SegmentRole
    /// Legend swatches use a tighter pitch.
    var compact = false

    var body: some View {
        ZStack {
            switch role {
            case .data:
                Rectangle().fill(DS.ink)
            case .parity:
                DSHatch(pitch: compact ? 4.5 : 6, rising: false).stroke(DS.ink, lineWidth: 1.5)
                Rectangle().strokeBorder(DS.ink, lineWidth: DS.outline)
            case .mirror:
                DSDots(pitch: compact ? 4 : 6).fill(DS.ink)
                Rectangle().strokeBorder(DS.ink, lineWidth: DS.outline)
            case .unused:
                DSHatch(pitch: compact ? 4.5 : 8, rising: true).stroke(DS.ink3, lineWidth: 1)
                DSHatch(pitch: compact ? 4.5 : 8, rising: false).stroke(DS.ink3, lineWidth: 1)
                Rectangle().strokeBorder(DS.ink3, lineWidth: 1)
            }
        }
        .clipped()
    }
}
