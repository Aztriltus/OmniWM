// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

struct ParkingEdgeMaskKey: Hashable {
    enum Side: String, Hashable {
        case left
        case right
        case top
        case bottom

        var step: Int {
            switch self {
            case .left,
                 .bottom: -1
            case .right,
                 .top: 1
            }
        }

        func frame(in bounds: CGRect) -> CGRect {
            switch self {
            case .left: CGRect(x: bounds.minX, y: bounds.minY, width: 1, height: bounds.height)
            case .right: CGRect(x: bounds.maxX - 1, y: bounds.minY, width: 1, height: bounds.height)
            case .top: CGRect(x: bounds.minX, y: bounds.maxY - 1, width: bounds.width, height: 1)
            case .bottom: CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: 1)
            }
        }
    }

    let monitorId: Monitor.ID
    let side: Side
}

struct DesiredParkingEdgeMask: Equatable {
    let key: ParkingEdgeMaskKey
    let frame: CGRect
    var navigation: ParkingEdgeNavigation?
    var drawsMask = true
}

struct ParkingEdgeNavigation: Equatable {
    let workspaceId: WorkspaceDescriptor.ID
    let target: WindowToken
    let hoverEnabled: Bool
}

/// The frame drawn around the desktop tile on one display. `frame` is the rectangle the frame's line sits on
/// (`DesktopTileFrameGeometry.frameRect`), `displayFrame` where it is clipped to, `isVisible` whether it is shown, and
/// `isSelected` whether the tile itself is the strip's selection (`DesktopTileSelection`).
struct DesiredDesktopTileFrame: Equatable {
    let monitorId: Monitor.ID
    var frame: CGRect
    var displayFrame: CGRect
    var isVisible: Bool
    var isSelected = false
}

struct DesiredSurfaceScene: Equatable {
    var tabRails: [TabRailInfo] = []
    var tabRailStyle: TabRailStyle = .compact
    var placeholders: [NativeFullscreenPlaceholderUpdate] = []
    var parkingEdgeMasks: [DesiredParkingEdgeMask] = []
    var desktopTileFrames: [DesiredDesktopTileFrame] = []

    static let empty = DesiredSurfaceScene()
}
