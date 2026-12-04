// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// A new window's column is exactly the opening width: the same width in points a column cycled to that width gets,
/// on every kind of screen, beside the desktop tile or not, and whether or not the strip's screen was known when the
/// window was added. Measured on the owner's MacBook display: 1,736 points wide, 6 points between windows.
@MainActor
final class NiriOpeningWidthTests: XCTestCase {
    private let frame = CGRect(x: 0, y: 0, width: 1_736, height: 1_133)
    private let gap: CGFloat = 6
    private let workspaceId = WorkspaceDescriptor.ID()
    private let monitor = Monitor(
        id: Monitor.ID(displayId: 71), displayId: 71,
        frame: CGRect(x: 0, y: 0, width: 1_736, height: 1_133),
        visibleFrame: CGRect(x: 0, y: 0, width: 1_736, height: 1_133),
        hasNotch: false, name: "Built-in Retina Display", isBuiltIn: true
    )

    private func token(_ id: Int) -> WindowToken {
        WindowToken(pid: 71, windowId: id)
    }

    private var context: NiriInteractionContext {
        NiriInteractionContext(workspaceId: workspaceId, motion: .disabled, workingFrame: frame, gaps: gap, orientation: .horizontal)
    }

    /// The share `share` in points on this screen: the formula every column width uses.
    private func points(_ share: Double) -> CGFloat {
        (frame.width - gap) * CGFloat(share) - gap
    }

    /// Two windows on a strip whose screen has `profile`. The engine's fallback profile is the screen's, as the app
    /// sets it (`refreshResolvedMonitorSettings`), so a window added before the screen is known opens the same way.
    private func strip(profile: ScreenProfile, screenKnownFirst: Bool, tile: Bool) -> NiriLayoutEngine {
        let engine = NiriLayoutEngine()
        engine.screenProfile = profile
        func assign() {
            _ = engine.ensureMonitor(for: monitor.id, monitor: monitor, orientation: .horizontal)
            var settings = engine.globalResolvedSettings()
            settings.screenProfile = profile
            engine.updateMonitorSettings(settings, for: monitor.id)
            engine.syncWorkspaceAssignments([(workspaceId: workspaceId, monitor: monitor)], orientations: [monitor.id: .horizontal])
        }
        if screenKnownFirst { assign() }
        if tile { engine.ensureDesktopTile(in: workspaceId) }
        let first = engine.addWindow(token: token(1), to: workspaceId, afterSelection: nil)
        _ = engine.addWindow(token: token(2), to: workspaceId, afterSelection: first.id)
        if !screenKnownFirst { assign() }
        return engine
    }

    private func layout(_ engine: NiriLayoutEngine, _ state: ViewportState = ViewportState()) -> [WindowToken: CGRect] {
        engine.calculateLayout(
            state: state, workspaceId: workspaceId, monitorFrame: frame, gaps: (horizontal: gap, vertical: gap),
            scale: 1, orientation: .horizontal
        )
    }

    private func column(of id: Int, in engine: NiriLayoutEngine) -> NiriContainer {
        engine.findNode(for: token(id), in: workspaceId)!.parent as! NiriContainer
    }

    /// Window 1's column cycled to `width`, starting from another opening width.
    private func cycledWidth(to width: ScreenFraction, kind: ScreenKind, divisions: [Int], tile: Bool) throws -> CGFloat {
        let profile = ScreenProfile(kind: kind, divisions: .normalized(divisions))
        let start = try XCTUnwrap(profile.widths.first { $0 != width })
        let engine = strip(
            profile: ScreenProfile(kind: kind, divisions: .normalized(divisions), openingWidth: start),
            screenKnownFirst: true, tile: tile
        )
        _ = layout(engine)
        var state = ViewportState()
        let column = column(of: 1, in: engine)
        let wider = width > start
        while case let .proportion(share) = column.width, abs(Double(share) - width.value) > 0.0005 {
            XCTAssertTrue(engine.stepContainerPrimarySpan(column, wider: wider, context: context, state: &state))
        }
        return try XCTUnwrap(layout(engine, state)[token(1)]).width
    }

    func testOpeningAtEachWidthGivesTheSamePointsAsCyclingToIt() throws {
        for kind in ScreenKind.allCases {
            for divisions in [[2, 3], [2, 3, 4]] {
                let widths = ScreenProfile(kind: kind, divisions: .normalized(divisions)).widths
                for width in widths {
                    let cycled = try cycledWidth(to: width, kind: kind, divisions: divisions, tile: true)
                    // Frames land on the pixel grid (scale 1 here), so within a point of the formula.
                    XCTAssertEqual(cycled, points(width.value), accuracy: 1, "\(kind) \(width) cycled")
                    for tile in [false, true] {
                        for screenKnownFirst in [true, false] {
                            let engine = strip(
                                profile: ScreenProfile(kind: kind, divisions: .normalized(divisions), openingWidth: width),
                                screenKnownFirst: screenKnownFirst,
                                tile: tile
                            )
                            let opened = try XCTUnwrap(layout(engine)[token(2)]).width
                            XCTAssertEqual(
                                opened, cycled, accuracy: 0.01,
                                "\(kind) \(divisions) \(width) tile=\(tile) screenKnownFirst=\(screenKnownFirst)"
                            )
                        }
                    }
                }
            }
        }
    }

    func testHalfOnTheOwnersLaptopIs859Points() throws {
        let engine = strip(
            profile: ScreenProfile(kind: .laptop, divisions: .normalized([2, 3]), openingWidth: ScreenFraction(1, 2)),
            screenKnownFirst: true, tile: true
        )

        XCTAssertEqual(try XCTUnwrap(layout(engine)[token(2)]).width, 859, accuracy: 0.01)
    }

    /// The window read as fixed-size while it was opening (the app had not given it its resize controls yet), which
    /// caps a column at the window's own width. Once the window reads as resizable its column is the opening width
    /// again; before, the capped width was kept.
    func testAColumnCappedByAWindowThatReadAsFixedWhileOpeningGetsItsWidthBackWhenTheCapGoes() throws {
        let engine = strip(
            profile: ScreenProfile(kind: .laptop, divisions: .normalized([2, 3]), openingWidth: ScreenFraction(1, 2)),
            screenKnownFirst: true, tile: true
        )
        engine.updateWindowConstraints(
            for: token(2), constraints: .fixed(size: CGSize(width: 720, height: 600)), in: workspaceId, motion: .disabled
        )
        XCTAssertEqual(try XCTUnwrap(layout(engine)[token(2)]).width, 720, accuracy: 0.01)

        engine.updateWindowConstraints(
            for: token(2),
            constraints: WindowSizeConstraints(minSize: CGSize(width: 100, height: 100), maxSize: .zero, isFixed: false),
            in: workspaceId,
            motion: .disabled
        )

        XCTAssertEqual(try XCTUnwrap(layout(engine)[token(2)]).width, 859, accuracy: 0.01)
        XCTAssertEqual(column(of: 2, in: engine).width, .proportion(0.5))
    }

    func testAColumnLaidOutBeforeTheCapAppearedGetsItsWidthBackToo() throws {
        let engine = strip(
            profile: ScreenProfile(kind: .laptop, divisions: .normalized([2, 3]), openingWidth: ScreenFraction(1, 2)),
            screenKnownFirst: true, tile: false
        )
        XCTAssertEqual(try XCTUnwrap(layout(engine)[token(2)]).width, 859, accuracy: 0.01)
        engine.updateWindowConstraints(
            for: token(2), constraints: .fixed(size: CGSize(width: 720, height: 600)), in: workspaceId, motion: .disabled
        )
        XCTAssertEqual(try XCTUnwrap(layout(engine)[token(2)]).width, 720, accuracy: 0.01)

        engine.updateWindowConstraints(
            for: token(2), constraints: .unconstrained, in: workspaceId, motion: .disabled
        )

        XCTAssertEqual(try XCTUnwrap(layout(engine)[token(2)]).width, 859, accuracy: 0.01)
    }
}
