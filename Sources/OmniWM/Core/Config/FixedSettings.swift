// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

/// Every behaviour the product decides for the user. These used to be settings; they are fixed now.
/// The user's own five settings live in `SettingsFile`.
enum FixedSettings {
    // MARK: Strip

    /// Gap between tiled windows, in points.
    static let innerGap: CGFloat = 6
    /// Gaps between the strip and the screen edges, in points.
    static let outerGaps = OuterGaps(left: 0, right: 0, top: 0, bottom: 0)
    /// A fullscreen window ignores the outer gaps.
    static let fullscreenUsesOuterGaps = false
    /// Gaps are kept at the two ends of the strip.
    static let edgeGaps = true
    static let centerFocusedColumn = CenterFocusedColumn.never
    static let alwaysCenterSingleColumn = false
    /// A lone window fills the screen.
    static let singleWindowFit = SingleWindowFit.fullScreen
    static let infiniteLoop = false
    static let edgeOverscroll = NiriEdgeOverscroll.disabled
    static let shrinkToFit = false
    /// No neighbouring column peeks in at the screen edges.
    static let edgePeekShare: CGFloat? = nil
    static let stripPolicies = NiriStripPolicies(keepsSizeOnUnstack: false, keepsStripEndsOnScreen: false)
    /// Moving a lone window sideways stacks it into the neighbouring column.
    static let moveWindowStacksIntoColumn = true
    /// Strips always run left to right.
    static let orientation = Monitor.Orientation.horizontal

    // MARK: Motion

    static let animationsEnabled = true
    static let animationSpeed = 1.0

    // MARK: Trackpad and mouse

    /// Some trackpad gesture is on, so raw touches are read.
    static let trackpadGesturesEnabled = true
    /// Three-finger sideways swipes scroll the strip.
    static let trackpadScrollEnabled = true
    static let trackpadScrollFingerCount = GestureFingerCount.three
    static let trackpadScrollInverted = true
    static let trackpadScrollStyle = TrackpadScrollStyle.snap
    static let trackpadScrollSensitivity = 5.0
    /// Option+Shift with the mouse wheel scrolls the strip.
    static let mouseWheelScrollModifier = ScrollModifierKey.optionShift
    static let mouseWheelSensitivity = 1.0
    /// Three-finger swipe up opens Overview, swipe down closes it.
    static let overviewGestureEnabled = true
    static let overviewGestureFingerCount = ThreeOrFourFingerCount.three

    // MARK: Overview

    static let overviewEnabled = true
    static let overviewZoom = 1.0
    static let overviewInvertScrollDirection = false
    static let overviewMouseScrollSpeed = 1.0
    static let overviewBackdrop = SettingsColor(red: 0.05, green: 0.05, blue: 0.08, alpha: 0)

    // MARK: Surfaces

    /// Masks cover windows parked at the screen edges; clicking one focuses that column.
    static let parkingEdgeMasksEnabled = true
    /// Shortest time between two edge navigations, in seconds.
    static let edgeNavigationInterval = 1.5
    /// Tab rails show titles, not app icons.
    static let tabRailAppIcons = false

    // MARK: The one internal workspace

    static let workspaceConfigurations: [WorkspaceConfiguration] = [
        WorkspaceConfiguration(
            id: uuid("AD36F001-C57E-41A5-AC1D-DF5249D007F0"),
            name: "1",
            monitorAssignment: .main
        )
    ]

    // MARK: Apps

    /// Known apps get a minimum tiled size so they are never squeezed below what they can draw.
    static let appMinimumSizeRules: [AppRule] = [
        AppRule(
            id: uuid("6A31F08A-4051-4354-B439-42F4C71894A3"),
            bundleId: "com.openai.codex",
            minWidth: 800,
            minHeight: 600
        ),
        AppRule(
            id: uuid("4BA546DA-2875-4BEF-B13F-1539E833B1A0"),
            bundleId: "com.eltima.cmd1.pro.mas",
            minWidth: 950,
            minHeight: 550
        ),
        AppRule(
            id: uuid("486CEFA6-69AA-4A3C-AF27-BCD38F4F138B"),
            bundleId: "com.google.Chrome",
            minWidth: 500,
            minHeight: 375
        ),
        AppRule(
            id: uuid("979F05F4-FFA2-4EDD-B23F-08A9944C759F"),
            bundleId: "dev.zed.Zed",
            minWidth: 360,
            minHeight: 240
        ),
        AppRule(
            id: uuid("81426D13-C1A5-475E-AFBC-00BBA05042D0"),
            bundleId: "com.apple.Safari",
            minWidth: 574,
            minHeight: 220
        ),
        AppRule(
            id: uuid("1CF39647-F30D-4E76-9686-79B551F1B094"),
            bundleId: "app.zen-browser.zen",
            minWidth: 500,
            minHeight: 495
        ),
        AppRule(
            id: uuid("005C00D3-F665-47F8-BDAE-D80790E9E46B"),
            bundleId: "org.mozilla.firefox",
            minWidth: 500,
            minHeight: 120
        ),
        AppRule(
            id: uuid("C21156B1-0224-4998-97E3-8F4FA65B9F3B"),
            bundleId: "company.thebrowser.dia",
            minWidth: 500,
            minHeight: 420
        ),
        AppRule(
            id: uuid("2DE9390B-0DB4-4D0C-9ABA-06F76F1D4EA9"),
            bundleId: "com.spotify.client",
            minWidth: 800,
            minHeight: 600
        ),
        AppRule(
            id: uuid("AF752D95-8497-4844-BE20-4C93E73BAEF2"),
            bundleId: "com.hnc.Discord",
            minWidth: 800,
            minHeight: 500
        ),
        AppRule(
            id: uuid("7876C9EF-437E-4D4F-9C27-B1B02F4AABCE"),
            bundleId: "com.mitchellh.ghostty",
            minWidth: 90,
            minHeight: 48
        ),
        AppRule(
            id: uuid("8ECAB78B-BCDD-4245-BC25-1609A49B1C86"),
            bundleId: "com.microsoft.Outlook",
            minWidth: 930,
            minHeight: 650
        ),
        AppRule(
            id: uuid("552FB77D-BF0E-4737-90A6-B5BC6986C579"),
            bundleId: "com.apple.MobileSMS",
            minWidth: 660,
            minHeight: 320
        )
    ]

    private static func uuid(_ value: String) -> UUID {
        guard let uuid = UUID(uuidString: value) else {
            fatalOffMain("Invalid built-in UUID: \(value)")
        }
        return uuid
    }
}

struct OuterGaps: Equatable, Sendable {
    var left: CGFloat
    var right: CGFloat
    var top: CGFloat
    var bottom: CGFloat
}

struct SettingsColor: Equatable, Sendable {
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double
}
