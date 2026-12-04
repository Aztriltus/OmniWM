// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

@MainActor
final class NiriMonitorTransitionSpanTests: XCTestCase {
    private struct Target {
        let monitor: Monitor
        let orientation: Monitor.Orientation
        let profile: ScreenProfile
    }

    private let workspaceId = WorkspaceDescriptor.ID()
    private let wide = Target(
        monitor: monitor(displayId: 1, width: 3_840, height: 1_440),
        orientation: .horizontal,
        profile: .testing([2, 3], opening: ScreenFraction(1, 2))
    )
    private let narrow = Target(
        monitor: monitor(displayId: 2, width: 1_800, height: 1_440),
        orientation: .horizontal,
        profile: .testing([4], opening: .whole)
    )
    private let tall = Target(
        monitor: monitor(displayId: 3, width: 1_440, height: 2_560),
        orientation: .vertical,
        profile: .testing([3], opening: ScreenFraction(1, 3))
    )

    func testMovingAWorkspaceKeepsEveryColumnsShareOfTheScreen() {
        let engine = makeEngine(startingOn: wide)
        let columns = engine.columns(in: workspaceId)
        XCTAssertEqual(columns.map(\.width), [.proportion(0.5), .proportion(0.5), .proportion(0.5)])
        columns[1].width = .proportion(1.0 / 3.0)

        assign(engine, to: narrow)
        XCTAssertEqual(
            engine.columns(in: workspaceId).map(\.width),
            [.proportion(0.5), .proportion(1.0 / 3.0), .proportion(0.5)]
        )

        engine.moveWorkspace(workspaceId, to: wide.monitor.id, monitor: wide.monitor)
        XCTAssertEqual(
            engine.columns(in: workspaceId).map(\.width),
            [.proportion(0.5), .proportion(1.0 / 3.0), .proportion(0.5)]
        )
    }

    func testMovingAWorkspaceForgetsPresetPositionsFromTheOldScreen() {
        let engine = makeEngine(startingOn: wide)
        XCTAssertEqual(engine.columns(in: workspaceId).map(\.presetWidthIdx), [1, 1, 1])

        assign(engine, to: narrow)

        XCTAssertEqual(engine.columns(in: workspaceId).map(\.presetWidthIdx), [nil, nil, nil])
    }

    func testAWindowOpenedAfterTheMoveUsesTheNewScreensOpeningWidth() {
        let engine = makeEngine(startingOn: wide)
        assign(engine, to: narrow)

        let window = engine.addWindow(token: WindowToken(pid: 1, windowId: 9), to: workspaceId, afterSelection: nil)

        XCTAssertEqual(engine.column(of: window)?.width, .proportion(1))
        XCTAssertEqual(engine.column(of: window)?.presetWidthIdx, 3)
    }

    func testMovingToAVerticalMonitorKeepsHeightsAndWidths() {
        let engine = makeEngine(startingOn: wide)
        let columns = engine.columns(in: workspaceId)
        columns[1].height = .proportion(0.3)

        assign(engine, to: tall)
        XCTAssertEqual(
            engine.columns(in: workspaceId).map(\.height),
            [.proportion(0.5), .proportion(0.3), .proportion(0.5)]
        )
        XCTAssertEqual(
            engine.columns(in: workspaceId).map(\.width),
            [.proportion(0.5), .proportion(0.5), .proportion(0.5)]
        )
    }

    func testChangingAScreensWidthsDropsPresetPositionsOnThatScreenOnly() {
        let engine = makeEngine(startingOn: wide)
        XCTAssertEqual(engine.columns(in: workspaceId).map(\.presetWidthIdx), [1, 1, 1])

        engine.updateMonitorSettings(settings(engine, profile: narrow.profile), for: narrow.monitor.id)
        XCTAssertEqual(engine.columns(in: workspaceId).map(\.presetWidthIdx), [1, 1, 1])

        engine.updateMonitorSettings(settings(engine, profile: .testing([2, 3, 4])), for: wide.monitor.id)
        XCTAssertEqual(engine.columns(in: workspaceId).map(\.presetWidthIdx), [nil, nil, nil])
    }

    func testAnUnchangedProfileKeepsPresetPositions() {
        let engine = makeEngine(startingOn: wide)

        engine.updateMonitorSettings(
            settings(engine, profile: .testing([2, 3], opening: ScreenFraction(2, 3))),
            for: wide.monitor.id
        )

        XCTAssertEqual(engine.columns(in: workspaceId).map(\.presetWidthIdx), [1, 1, 1])
    }

    private func makeEngine(startingOn start: Target) -> NiriLayoutEngine {
        let engine = NiriLayoutEngine()
        engine.isMutationSanctioned = true
        for target in [wide, narrow, tall] {
            _ = engine.ensureMonitor(for: target.monitor.id, monitor: target.monitor, orientation: target.orientation)
            engine.updateMonitorSettings(settings(engine, profile: target.profile), for: target.monitor.id)
        }
        assign(engine, to: start)
        for windowId in 1 ... 3 {
            _ = engine.addWindow(token: WindowToken(pid: 1, windowId: windowId), to: workspaceId, afterSelection: nil)
        }
        return engine
    }

    private func assign(_ engine: NiriLayoutEngine, to target: Target) {
        engine.syncWorkspaceAssignments(
            [(workspaceId: workspaceId, monitor: target.monitor)],
            orientations: [target.monitor.id: target.orientation]
        )
    }

    private func settings(_ engine: NiriLayoutEngine, profile: ScreenProfile) -> ResolvedNiriSettings {
        var settings = engine.globalResolvedSettings()
        settings.screenProfile = profile
        return settings
    }

    private nonisolated static func monitor(displayId: CGDirectDisplayID, width: CGFloat, height: CGFloat) -> Monitor {
        let frame = CGRect(x: 0, y: 0, width: width, height: height)
        return Monitor(
            id: Monitor.ID(displayId: displayId),
            displayId: displayId,
            frame: frame,
            visibleFrame: frame,
            hasNotch: false,
            name: "Display \(displayId)"
        )
    }
}
