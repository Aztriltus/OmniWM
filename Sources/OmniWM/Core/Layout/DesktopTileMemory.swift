// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

/// What the desktop tile looked like the last time the user shaped it, per kind of screen: its width as an exact
/// share, whether it was at full width, and whether it led or closed the strip. It is app state kept in the runtime
/// state file, not a setting, and it holds no window and no arrangement: it only says where a new tile starts.
///
/// Reading is tolerant: anything missing, malformed or unknown is left out, never an error.
struct DesktopTileMemory: Codable, Equatable, Sendable {
    /// Where the tile sat in the strip. Anywhere but the end counts as `first`: a column index means nothing once the
    /// windows around it are gone.
    enum Position: String, Sendable {
        case first
        case last
    }

    struct Entry: Codable, Equatable, Sendable {
        /// The tile's own width, kept even while it is at full width (it is what full width returns to).
        var width: ScreenFraction
        var isFullWidth: Bool
        var position: Position

        init(width: ScreenFraction, isFullWidth: Bool = false, position: Position = .first) {
            self.width = width
            self.isFullWidth = isFullWidth
            self.position = position
        }

        private enum CodingKeys: String, CodingKey {
            case width
            case fullWidth
            case position
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let text = try container.decode(String.self, forKey: .width)
            guard let width = ScreenFraction(parsing: text) else {
                throw DecodingError.dataCorruptedError(
                    forKey: .width, in: container, debugDescription: "not a share of the screen: \(text)"
                )
            }
            self.width = width
            isFullWidth = (try? container.decodeIfPresent(Bool.self, forKey: .fullWidth)) ?? false
            let position = (try? container.decodeIfPresent(String.self, forKey: .position)) ?? nil
            self.position = position.flatMap(Position.init(rawValue:)) ?? .first
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(width.description, forKey: .width)
            try container.encode(isFullWidth, forKey: .fullWidth)
            try container.encode(position.rawValue, forKey: .position)
        }
    }

    /// Where a tile starts on a screen: the stored entry's width moved onto one the screen offers, or the screen's
    /// opening width when nothing is stored.
    struct Start: Equatable {
        var width: ScreenFraction
        var isFullWidth: Bool
        var position: Position
    }

    private(set) var entries: [ScreenKind: Entry] = [:]

    init() {}

    var isEmpty: Bool {
        entries.isEmpty
    }

    subscript(kind: ScreenKind) -> Entry? {
        get { entries[kind] }
        set { entries[kind] = newValue }
    }

    func start(for profile: ScreenProfile) -> Start {
        guard let stored = entries[profile.kind] else {
            return Start(width: profile.openingWidth, isFullWidth: false, position: .first)
        }
        let width = profile.widths.contains(stored.width) ? stored.width : profile.nearestWidth(to: stored.width.value)
        return Start(width: width, isFullWidth: stored.isFullWidth, position: stored.position)
    }

    private struct DynamicKey: CodingKey {
        let stringValue: String
        let intValue: Int? = nil

        init(stringValue: String) {
            self.stringValue = stringValue
        }

        init?(intValue _: Int) {
            nil
        }
    }

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: DynamicKey.self) else { return }
        for kind in ScreenKind.allCases {
            let entry = (try? container.decodeIfPresent(Entry.self, forKey: DynamicKey(stringValue: kind.rawValue))) ?? nil
            if let entry { entries[kind] = entry }
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: DynamicKey.self)
        for kind in ScreenKind.allCases {
            if let entry = entries[kind] {
                try container.encode(entry, forKey: DynamicKey(stringValue: kind.rawValue))
            }
        }
    }
}
