// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

/// Everything the user can set, as stored in `settings.json`. Start at login is the system's
/// login item and is not stored here.
struct SettingsFile: Equatable, Sendable {
    var shortcutModifier = ShortcutModifier.default
    var screens = Screens.defaults()
    /// Bundle identifiers of apps whose windows always float.
    var floatingApps: [String] = []

    static let fileName = "settings.json"

    struct Screens: Equatable, Sendable {
        var laptop: ScreenProfile
        var external: ScreenProfile
        var large: ScreenProfile

        static func defaults() -> Self {
            Self(
                laptop: .defaults(for: .laptop),
                external: .defaults(for: .external),
                large: .defaults(for: .large)
            )
        }

        func profile(for kind: ScreenKind) -> ScreenProfile {
            switch kind {
            case .laptop: laptop
            case .external: external
            case .large: large
            }
        }

        mutating func setProfile(_ profile: ScreenProfile) {
            switch profile.kind {
            case .laptop: laptop = profile
            case .external: external = profile
            case .large: large = profile
            }
        }
    }
}

extension SettingsFile: Codable {
    private enum CodingKeys: String, CodingKey {
        case shortcutModifier, screens, floatingApps
    }

    private struct LossyString: Decodable {
        let value: String?

        init(from decoder: Decoder) throws {
            value = try? decoder.singleValueContainer().decode(String.self)
        }
    }

    /// Each key falls back to its default on its own when missing or unreadable; unknown keys are ignored.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = SettingsFile()
        shortcutModifier = (try? container.decodeIfPresent(ShortcutModifier.self, forKey: .shortcutModifier))
            .flatMap(\.self) ?? defaults.shortcutModifier
        screens = (try? container.decodeIfPresent(Screens.self, forKey: .screens))
            ?? defaults.screens
        // One bad item must not cost the rest of the list.
        let apps = (try? container.decodeIfPresent([LossyString].self, forKey: .floatingApps)) ?? []
        floatingApps = Self.normalizedApps(apps.compactMap(\.value))
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(shortcutModifier, forKey: .shortcutModifier)
        try container.encode(screens, forKey: .screens)
        try container.encode(floatingApps, forKey: .floatingApps)
    }

    /// Trimmed, non-empty and without repeats, keeping the first occurrence.
    static func normalizedApps(_ apps: [String]) -> [String] {
        var seen: Set<String> = []
        return apps.compactMap { app in
            let trimmed = app.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { return nil }
            return trimmed
        }
    }
}

extension SettingsFile.Screens: Codable {
    private enum CodingKeys: String, CodingKey {
        case laptop, external, large
    }

    /// One screen kind's options. Each key is read on its own, so one unreadable value costs only itself.
    private struct Screen: Codable {
        var divisions: [Int]?
        var openingWidth: String?
        var rows: Int?

        init(divisions: [Int]?, openingWidth: String?, rows: Int?) {
            self.divisions = divisions
            self.openingWidth = openingWidth
            self.rows = rows
        }

        private enum CodingKeys: String, CodingKey {
            case divisions, openingWidth, rows
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            divisions = (try? container.decodeIfPresent([Int].self, forKey: .divisions)).flatMap(\.self)
            openingWidth = (try? container.decodeIfPresent(String.self, forKey: .openingWidth)).flatMap(\.self)
            rows = (try? container.decodeIfPresent(Int.self, forKey: .rows)).flatMap(\.self)
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func profile(_ key: CodingKeys, _ kind: ScreenKind) -> ScreenProfile {
            guard let screen = (try? container.decodeIfPresent(Screen.self, forKey: key)) else {
                return .defaults(for: kind)
            }
            let divisions = screen.divisions.flatMap(ScreenDivisions.init) ?? .default
            return ScreenProfile(
                kind: kind,
                divisions: divisions,
                openingWidth: screen.openingWidth.flatMap(ScreenFraction.init(parsing:)),
                rows: screen.rows
            )
        }
        laptop = profile(.laptop, .laptop)
        external = profile(.external, .external)
        large = profile(.large, .large)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        for (key, profile) in [(CodingKeys.laptop, laptop), (.external, external), (.large, large)] {
            try container.encode(
                Screen(
                    divisions: profile.divisions.values,
                    openingWidth: profile.requestedOpeningWidth.description,
                    rows: profile.rows
                ),
                forKey: key
            )
        }
    }
}

/// Reads and writes `settings.json`. A missing or unreadable file gives the defaults and is left
/// untouched; the file is only written when the user changes something. A file that exists but cannot be read
/// as settings is copied to `settings.json.bad` before it is first overwritten.
struct SettingsFileStore: Sendable {
    let fileURL: URL

    var backupURL: URL {
        fileURL.appendingPathExtension("bad")
    }

    init(directory: URL) {
        fileURL = directory.appendingPathComponent(SettingsFile.fileName, isDirectory: false)
    }

    func load() -> SettingsFile {
        guard let data = try? Data(contentsOf: fileURL) else { return SettingsFile() }
        return Self.decode(data)
    }

    static func decode(_ data: Data) -> SettingsFile {
        (try? JSONDecoder().decode(SettingsFile.self, from: data)) ?? SettingsFile()
    }

    static func encode(_ settings: SettingsFile) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(settings)
    }

    func save(_ settings: SettingsFile) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try keepUnreadableFile()
        try Self.encode(settings).write(to: fileURL, options: .atomic)
    }

    /// Copies the file aside, over any earlier copy, when it exists but does not decode as settings.
    private func keepUnreadableFile() throws {
        guard let data = try? Data(contentsOf: fileURL),
              (try? JSONDecoder().decode(SettingsFile.self, from: data)) == nil
        else { return }
        try data.write(to: backupURL, options: .atomic)
    }
}
