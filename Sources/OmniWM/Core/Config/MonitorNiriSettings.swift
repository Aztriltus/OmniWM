// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

struct MonitorNiriSettings: MonitorSettingsType {
    let id: UUID
    var monitorName: String
    var monitorDisplayUUID: String?
    var monitorDisplayId: CGDirectDisplayID?

    var centerFocusedColumn: CenterFocusedColumn?
    var alwaysCenterSingleColumn: Bool?
    var singleWindowFit: SingleWindowFit?
    var infiniteLoop: Bool?
    var allowOverscroll: Bool?
    var overscrollVisibleStripPercent: Int?
    var edgePeekPercent: Double?

    var hasOverrides: Bool {
        var identity = Self(id: id, monitorName: monitorName)
        identity.monitorDisplayUUID = monitorDisplayUUID
        identity.monitorDisplayId = monitorDisplayId
        return self != identity
    }

    init(
        id: UUID = UUID(),
        monitorName: String,
        monitorDisplayUUID: String? = nil,
        monitorDisplayId: CGDirectDisplayID? = nil,
        centerFocusedColumn: CenterFocusedColumn? = nil,
        alwaysCenterSingleColumn: Bool? = nil,
        singleWindowFit: SingleWindowFit? = nil,
        infiniteLoop: Bool? = nil,
        allowOverscroll: Bool? = nil,
        overscrollVisibleStripPercent: Int? = nil,
        edgePeekPercent: Double? = nil
    ) {
        self.id = id
        self.monitorName = monitorName
        self.monitorDisplayUUID = DisplayUUID.canonical(monitorDisplayUUID)
        self.monitorDisplayId = monitorDisplayId
        self.centerFocusedColumn = centerFocusedColumn
        self.alwaysCenterSingleColumn = alwaysCenterSingleColumn
        self.singleWindowFit = singleWindowFit
        self.infiniteLoop = infiniteLoop
        self.allowOverscroll = allowOverscroll
        self.overscrollVisibleStripPercent = overscrollVisibleStripPercent
            .map(NiriSettings.validatedOverscrollVisibleStripPercent)
        self.edgePeekPercent = edgePeekPercent.map(NiriSettings.validatedEdgePeekPercent)
    }

    private enum CodingKeys: String, CodingKey {
        case id, monitorName, monitorDisplayUUID, monitorDisplayId
        case centerFocusedColumn, alwaysCenterSingleColumn
        case singleWindowFit
        case infiniteLoop, allowOverscroll, overscrollVisibleStripPercent
        case edgePeekPercent
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        monitorName = try container.decode(String.self, forKey: .monitorName)
        monitorDisplayUUID = try DisplayUUID.decode(from: container, forKey: .monitorDisplayUUID)
        monitorDisplayId = try container.decodeIfPresent(CGDirectDisplayID.self, forKey: .monitorDisplayId)
        centerFocusedColumn = try container.decodeIfPresent(CenterFocusedColumn.self, forKey: .centerFocusedColumn)
        alwaysCenterSingleColumn = try container.decodeIfPresent(Bool.self, forKey: .alwaysCenterSingleColumn)
        singleWindowFit = try container.decodeIfPresent(SingleWindowFit.self, forKey: .singleWindowFit)
        infiniteLoop = try container.decodeIfPresent(Bool.self, forKey: .infiniteLoop)
        allowOverscroll = try container.decodeIfPresent(Bool.self, forKey: .allowOverscroll)
        overscrollVisibleStripPercent = try container.decodeIfPresent(Int.self, forKey: .overscrollVisibleStripPercent)
            .map(NiriSettings.validatedOverscrollVisibleStripPercent)
        edgePeekPercent = try container.decodeIfPresent(Double.self, forKey: .edgePeekPercent)
            .map(NiriSettings.validatedEdgePeekPercent)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(monitorName, forKey: .monitorName)
        try DisplayUUID.encode(
            monitorDisplayUUID,
            displayId: monitorDisplayId,
            to: &container,
            uuidKey: .monitorDisplayUUID,
            displayIdKey: .monitorDisplayId
        )
        try container.encodeIfPresent(centerFocusedColumn, forKey: .centerFocusedColumn)
        try container.encodeIfPresent(alwaysCenterSingleColumn, forKey: .alwaysCenterSingleColumn)
        try container.encodeIfPresent(singleWindowFit, forKey: .singleWindowFit)
        try container.encodeIfPresent(infiniteLoop, forKey: .infiniteLoop)
        try container.encodeIfPresent(allowOverscroll, forKey: .allowOverscroll)
        try container.encodeIfPresent(overscrollVisibleStripPercent, forKey: .overscrollVisibleStripPercent)
        try container.encodeIfPresent(edgePeekPercent, forKey: .edgePeekPercent)
    }
}

struct ResolvedNiriSettings: Equatable {
    let centerFocusedColumn: CenterFocusedColumn
    let alwaysCenterSingleColumn: Bool
    let singleWindowFit: SingleWindowFit
    let infiniteLoop: Bool
    var edgeOverscroll: NiriEdgeOverscroll = .disabled
    var edgePeekShare: CGFloat?
    /// The profile of the screen this strip is on.
    var screenProfile = ScreenProfile.defaults(for: .desktop)
}
