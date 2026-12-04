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
    /// Whole percent, rounded down: 1/3 is 33%, 2/3 is 66%.
    var percentLabel: String {
        "\(numerator * 100 / denominator)%"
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
        return ScreenProfile(kind: kind, divisions: next, openingWidth: openingWidth)
    }

    func opening(at width: ScreenFraction) -> ScreenProfile {
        ScreenProfile(kind: kind, divisions: divisions, openingWidth: width)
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

/// The caption over the width toggles and the label of the opening-width control.
enum ScreenOptionText {
    static let columnWidths = String(localized: "Column widths")
    static let newWindowWidth = String(localized: "New window width")
}

/// Halves, Thirds and Quarters as three toggle buttons. At least one stays on.
struct DivisionToggles: View {
    let profile: ScreenProfile
    let onChange: (ScreenProfile) -> Void

    private static let options: [(parts: Int, title: String)] = [
        (2, String(localized: "Halves")),
        (3, String(localized: "Thirds")),
        (4, String(localized: "Quarters"))
    ]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Self.options, id: \.parts) { option in
                Toggle(isOn: Binding(
                    get: { profile.divisions.values.contains(option.parts) },
                    set: { _ in onChange(profile.toggling(option.parts)) }
                )) {
                    VStack(spacing: 4) {
                        DivisionIcon(parts: option.parts)
                        Text(option.title)
                            .font(.caption)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }
                .toggleStyle(.button)
                .accessibilityLabel(option.title)
            }
        }
    }
}

/// The screen's widths as a segmented control; the selected one is where new windows open.
struct OpeningWidthPicker: View {
    let profile: ScreenProfile
    let onChange: (ScreenProfile) -> Void

    var body: some View {
        Picker(
            ScreenOptionText.newWindowWidth,
            selection: Binding(
                get: { profile.openingWidth },
                set: { onChange(profile.opening(at: $0)) }
            )
        ) {
            ForEach(profile.widths, id: \.self) { width in
                Text(width.percentLabel).tag(width)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }
}
