// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation
import Observation

extension SettingsExport {
    /// `screens.<kind>.divisions` and `screens.<kind>.openingWidth`.
    struct Screens: Codable, Equatable {
        var laptop: Screen
        var desktop: Screen
        var large: Screen

        static func defaults() -> Self {
            Self(
                laptop: Screen(profile: .defaults(for: .laptop)),
                desktop: Screen(profile: .defaults(for: .desktop)),
                large: Screen(profile: .defaults(for: .large))
            )
        }

        init(laptop: Screen, desktop: Screen, large: Screen) {
            self.laptop = laptop
            self.desktop = desktop
            self.large = large
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let defaults = Self.defaults()
            laptop = try container.decodeIfPresent(Screen.self, forKey: .laptop) ?? defaults.laptop
            desktop = try container.decodeIfPresent(Screen.self, forKey: .desktop) ?? defaults.desktop
            large = try container.decodeIfPresent(Screen.self, forKey: .large) ?? defaults.large
        }

        func profile(for kind: ScreenKind) -> ScreenProfile {
            switch kind {
            case .laptop: laptop.profile(kind: .laptop)
            case .desktop: desktop.profile(kind: .desktop)
            case .large: large.profile(kind: .large)
            }
        }
    }

    struct Screen: Codable, Equatable {
        var divisions: [Int]
        var openingWidth: ScreenFraction?

        init(divisions: [Int], openingWidth: ScreenFraction?) {
            self.divisions = divisions
            self.openingWidth = openingWidth
        }

        init(profile: ScreenProfile) {
            self.init(divisions: profile.divisions.values, openingWidth: profile.openingWidth)
        }

        func profile(kind: ScreenKind) -> ScreenProfile {
            ScreenProfile(kind: kind, divisions: .normalized(divisions), openingWidth: openingWidth)
        }
    }
}

extension ScreenFraction: Codable, SettingsWireVariants {
    static let expectedValues = "Expected a share of the screen such as \"1/3\", \"1/2\" or \"1\"."

    static var settingsWireVariants: [SettingsWireVariant] {
        [.sample(.string("1/2")), .sample(.number(0.5))]
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let text = try? container.decode(String.self), let fraction = ScreenFraction(parsing: text) {
            self = fraction
            return
        }
        // A Luau file may say `1/3`, which arrives as a number: take the closest share any division offers.
        if let share = try? container.decode(Double.self), share.isFinite, share > 0, share <= 1 {
            self = ScreenProfile(kind: .desktop, divisions: ScreenDivisions.normalized(ScreenDivisions.allowed))
                .nearestWidth(to: share)
            return
        }
        throw DecodingError.dataCorruptedError(in: container, debugDescription: Self.expectedValues)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

@MainActor @Observable
final class ScreenSettings {
    @ObservationIgnored var onChange: (() -> Void)?

    var laptop = ScreenProfile.defaults(for: .laptop) {
        didSet { onChange?() }
    }

    var desktop = ScreenProfile.defaults(for: .desktop) {
        didSet { onChange?() }
    }

    var large = ScreenProfile.defaults(for: .large) {
        didSet { onChange?() }
    }

    func profile(for kind: ScreenKind) -> ScreenProfile {
        switch kind {
        case .laptop: laptop
        case .desktop: desktop
        case .large: large
        }
    }

    func profile(for monitor: Monitor) -> ScreenProfile {
        profile(for: monitor.screenKind)
    }

    func export() -> SettingsExport.Screens {
        SettingsExport.Screens(
            laptop: .init(profile: laptop),
            desktop: .init(profile: desktop),
            large: .init(profile: large)
        )
    }

    func apply(_ screens: SettingsExport.Screens) {
        let next = (
            screens.profile(for: .laptop),
            screens.profile(for: .desktop),
            screens.profile(for: .large)
        )
        if laptop != next.0 { laptop = next.0 }
        if desktop != next.1 { desktop = next.1 }
        if large != next.2 { large = next.2 }
    }
}

extension Monitor {
    var screenKind: ScreenKind {
        ScreenKind.classify(isBuiltIn: isBuiltIn, widthInPoints: Double(visibleFrame.width))
    }
}
