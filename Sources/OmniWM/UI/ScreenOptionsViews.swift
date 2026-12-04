// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import SwiftUI

extension ScreenKind {
    /// "Laptop", "External" or "Large".
    var title: String {
        switch self {
        case .laptop: String(localized: "Laptop")
        case .external: String(localized: "External")
        case .large: String(localized: "Large")
        }
    }

    /// "Laptop screen", "External screen" or "Large screen".
    var screenTitle: String {
        switch self {
        case .laptop: String(localized: "Laptop screen")
        case .external: String(localized: "External screen")
        case .large: String(localized: "Large screen")
        }
    }
}

extension ScreenFraction {
    /// Whole percent, rounded down: 1/3 is 33, 2/3 is 66.
    var wholePercent: Int {
        numerator * 100 / denominator
    }

    /// "33%".
    var percentLabel: String {
        "\(wholePercent)%"
    }
}

extension ScreenProfile {
    /// The same screen with `division` turned on or off. Turning off the last one does nothing.
    func toggling(_ division: Int) -> ScreenProfile {
        var values = divisions.values
        if let index = values.firstIndex(of: division) {
            guard values.count > 1 else { return self }
            values.remove(at: index)
        } else {
            values.append(division)
        }
        guard let next = ScreenDivisions(values) else { return self }
        return ScreenProfile(kind: kind, divisions: next, openingWidth: requestedOpeningWidth, rows: rows)
    }

    func opening(at width: ScreenFraction) -> ScreenProfile {
        ScreenProfile(kind: kind, divisions: divisions, openingWidth: width, rows: rows)
    }

    func withRows(_ rows: Int) -> ScreenProfile {
        ScreenProfile(kind: kind, divisions: divisions, openingWidth: requestedOpeningWidth, rows: rows)
    }
}

/// One chip per width the screen offers. A chip's identity is its width, so the chips a division change keeps
/// stay the same views and slide into place while the others come and go.
struct WidthChip: Identifiable, Equatable {
    let width: ScreenFraction
    let isSelected: Bool

    var id: ScreenFraction {
        width
    }

    var label: String {
        width.percentLabel
    }

    var accessibilityLabel: String {
        String(localized: "\(width.wholePercent) percent")
    }

    static func chips(for profile: ScreenProfile) -> [WidthChip] {
        profile.widths.map { WidthChip(width: $0, isSelected: $0 == profile.openingWidth) }
    }
}

/// The caption over each group of options.
enum ScreenOptionText {
    static let columnWidths = String(localized: "Column widths")
    static let newWindowWidth = String(localized: "New window width")
    static let rows = String(localized: "Rows")
}

/// How every option change moves: short and calm, or a plain cross-fade with Reduce Motion on.
enum ScreenOptionMotion {
    static func animation(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.15) : .smooth(duration: 0.22)
    }
}

/// Lays its children side by side in equal shares of the width it is offered, as tall as the tallest.
struct EqualWidthRow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let width = proposal.width ?? naturalWidth(of: subviews)
        let cell = cellWidth(in: width, count: subviews.count)
        let height = subviews.map { $0.sizeThatFits(ProposedViewSize(width: cell, height: nil)).height }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        let cell = cellWidth(in: bounds.width, count: subviews.count)
        for (index, subview) in subviews.enumerated() {
            subview.place(
                at: CGPoint(x: bounds.minX + CGFloat(index) * (cell + spacing), y: bounds.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: cell, height: bounds.height)
            )
        }
    }

    private func cellWidth(in width: CGFloat, count: Int) -> CGFloat {
        max(0, (width - spacing * CGFloat(count - 1)) / CGFloat(count))
    }

    private func naturalWidth(of subviews: Subviews) -> CGFloat {
        let widest = subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        return widest * CGFloat(subviews.count) + spacing * CGFloat(subviews.count - 1)
    }
}

/// An option drawn as a rounded chip. Selected is the user's accent colour with white content, drawn here
/// rather than left to the system so it looks the same in the menu, whose window is never key, as in settings.
struct OptionChip<Label: View>: View {
    let isSelected: Bool
    let accessibilityLabel: String
    /// The chip switches something on and off, rather than choosing one of several.
    var isToggle = false
    /// The chip does nothing now. It keeps its look (a selected chip stays fully selected) and simply does not respond.
    var isInert = false
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button(
            action: {
                guard !isInert else { return }
                action()
            },
            label: label
        )
        .buttonStyle(OptionChipStyle(isSelected: isSelected))
        .allowsHitTesting(!isInert)
            .accessibilityLabel(Text(accessibilityLabel))
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityAddTraits(isToggle ? .isToggle : [])
    }
}

private struct OptionChipStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        OptionChipBody(configuration: configuration, isSelected: isSelected)
    }
}

private struct OptionChipBody: View {
    let configuration: ButtonStyleConfiguration
    let isSelected: Bool
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        configuration.label
            .foregroundStyle(isSelected ? Color(nsColor: .alternateSelectedControlTextColor) : Color.primary)
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity)
            .background(shape.fill(fill))
            .overlay {
                if contrast == .increased, !isSelected {
                    shape.strokeBorder(Color.primary.opacity(0.6), lineWidth: 1)
                }
            }
            .contentShape(shape)
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
    }

    private var fill: Color {
        if isSelected { return Color(nsColor: .controlAccentColor) }
        return Color.primary.opacity(contrast == .increased ? 0.16 : 0.08)
    }
}

/// A rounded rectangle split into `parts` equal columns.
struct DivisionIcon: View {
    let parts: Int

    var body: some View {
        Canvas { context, size in
            let lineWidth: CGFloat = 1.2
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: lineWidth / 2, dy: lineWidth / 2)
            context.stroke(Path(roundedRect: rect, cornerRadius: 3), with: .foreground, lineWidth: lineWidth)
            var dividers = Path()
            for index in 1 ..< parts {
                let x = rect.minX + rect.width * CGFloat(index) / CGFloat(parts)
                dividers.move(to: CGPoint(x: x, y: rect.minY))
                dividers.addLine(to: CGPoint(x: x, y: rect.maxY))
            }
            context.stroke(dividers, with: .foreground, lineWidth: lineWidth)
        }
        .frame(width: 30, height: 18)
        .accessibilityHidden(true)
    }
}

/// Halves, Thirds and Quarters as three chips. At least one stays on.
struct DivisionToggles: View {
    let profile: ScreenProfile
    let onChange: (ScreenProfile) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let options: [(parts: Int, title: String)] = [
        (2, String(localized: "Halves")),
        (3, String(localized: "Thirds")),
        (4, String(localized: "Quarters"))
    ]

    var body: some View {
        EqualWidthRow {
            ForEach(Self.options, id: \.parts) { option in
                OptionChip(
                    isSelected: profile.divisions.values.contains(option.parts),
                    accessibilityLabel: option.title,
                    isToggle: true,
                    // The last division on stays on: its chip keeps the selected look and ignores clicks.
                    isInert: profile.divisions.values == [option.parts],
                    action: {
                        withAnimation(ScreenOptionMotion.animation(reduceMotion: reduceMotion)) {
                            onChange(profile.toggling(option.parts))
                        }
                    }
                ) {
                    VStack(spacing: 4) {
                        DivisionIcon(parts: option.parts)
                        Text(option.title)
                            .font(.caption)
                            .lineLimit(1)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }
}

/// The screen's widths as one chip each; the selected one is where new windows open. The chips share the row
/// equally, so adding or removing one reflows the rest instead of resizing the row.
struct OpeningWidthChips: View {
    let profile: ScreenProfile
    let onChange: (ScreenProfile) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        EqualWidthRow {
            ForEach(WidthChip.chips(for: profile)) { chip in
                OptionChip(
                    isSelected: chip.isSelected,
                    accessibilityLabel: chip.accessibilityLabel,
                    action: {
                        withAnimation(ScreenOptionMotion.animation(reduceMotion: reduceMotion)) {
                            onChange(profile.opening(at: chip.width))
                        }
                    }
                ) {
                    Text(verbatim: chip.label)
                        .font(.callout)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.8)))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(ScreenOptionText.newWindowWidth))
    }
}

/// Rows per column, 1 or 2, as two chips after the caption.
struct RowsChips: View {
    let profile: ScreenProfile
    let onChange: (ScreenProfile) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 6) {
            Text(ScreenOptionText.rows)
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Spacer(minLength: 12)
            ForEach(ScreenProfile.allowedRows, id: \.self) { rows in
                OptionChip(
                    isSelected: profile.rows == rows,
                    accessibilityLabel: String(localized: "Rows \(rows)"),
                    action: {
                        withAnimation(ScreenOptionMotion.animation(reduceMotion: reduceMotion)) {
                            onChange(profile.withRows(rows))
                        }
                    }
                ) {
                    Text(verbatim: "\(rows)")
                        .font(.callout)
                        .monospacedDigit()
                        .padding(.horizontal, 8)
                }
                .fixedSize()
            }
        }
    }
}
