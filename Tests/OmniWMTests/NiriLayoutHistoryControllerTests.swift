// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import QuartzCore
import XCTest

@MainActor
final class NiriLayoutHistoryControllerTests: XCTestCase {
    @MainActor private struct Fixture {
        let controller: WMController
        let workspaceId: WorkspaceDescriptor.ID
        let monitor: Monitor
        let tokens: [WindowToken]

        var engine: NiriLayoutEngine {
            controller.niriEngine!
        }

        func window(_ index: Int) -> NiriWindow {
            engine.findNode(for: tokens[index], in: workspaceId)!
        }

        func column(_ index: Int) -> NiriContainer {
            engine.findColumn(containing: window(index), in: workspaceId)!
        }

        func stack(_ index: Int, onto target: Int) {
            let source = column(index)
            let destination = column(target)
            destination.insertChild(window(index), at: destination.windowNodes.count)
            if source.windowNodes.isEmpty { source.remove() }
        }

        func frames(at time: TimeInterval) -> [WindowToken: CGRect] {
            let state = controller.workspaceManager.niriViewportState(for: workspaceId)
            let frames = NiriOperationContext(
                controller: controller,
                engine: engine,
                motion: controller.motionPolicy.snapshot(),
                wsId: workspaceId,
                windowNode: window(0),
                monitor: monitor,
                orientation: .horizontal,
                workingFrame: controller.niriWorkingFrame(for: monitor),
                gaps: controller.innerGap(for: monitor)
            ).predictedFrames(state: state, at: time)
            return frames.filter { token, _ in !window(tokens.firstIndex(of: token)!).isHiddenInTabbedMode }
        }

        func settle() -> [WindowToken: CGRect] {
            let now = CACurrentMediaTime()
            let drawn = frames(at: now)
            for token in tokens {
                window(tokens.firstIndex(of: token)!).renderedFrame = drawn[token] ?? window(
                    tokens.firstIndex(of: token)!
                ).frame
            }
            return drawn
        }

        func mutate(_ body: () -> Void) {
            controller.workspaceManager.withEngineMutationScope(in: workspaceId) { body() }
        }

        func change(_ body: () -> Void) {
            let start = controller.niriLayoutHandler.layoutChangeStart(in: workspaceId)
            body()
            controller.niriLayoutHandler.recordLayoutChange(since: start)
        }

        func changeAcrossWorkspaces(_ body: () -> Void) {
            let start = controller.niriLayoutHandler.layoutChangeStartCoveringEveryNiriWorkspace(in: workspaceId)
            body()
            controller.niriLayoutHandler.recordLayoutChange(since: start)
        }

        func focus(_ index: Int) {
            _ = controller.workspaceManager.commitWorkspaceSelection(
                nodeId: window(index).id,
                focusedToken: tokens[index],
                in: workspaceId,
                onMonitor: monitor.id
            )
            _ = controller.workspaceManager.confirmManagedFocus(
                tokens[index],
                in: workspaceId,
                onMonitor: monitor.id,
                activateWorkspaceOnMonitor: true
            )
        }
    }

    private func makeFixture(
        pid: pid_t
    ) throws -> Fixture {
        let controller = WindowAdmissionTestSupport.controller(prefix: "NiriLayoutHistoryControllerTests")
        addTeardownBlock { @MainActor [controller] in
            controller.hasStartedServices = false
            controller.layoutRefreshController.resetState()
            controller.mouseEventHandler.cleanup()
            controller.surfaceReconciler.cleanup()
            controller.axManager.cleanup()
        }
        let frame = CGRect(x: 0, y: 0, width: 1_600, height: 1_000)
        let monitor = Monitor(
            id: .init(displayId: 83_411),
            displayId: 83_411,
            frame: frame,
            visibleFrame: frame,
            hasNotch: false,
            name: "Undo animation"
        )
        controller.workspaceManager.applyMonitorConfigurationChange([monitor])
        controller.workspaceManager.applySettings()
        let workspaceId = try XCTUnwrap(controller.workspaceManager.workspaceId(named: "1"))
        _ = controller.workspaceManager.focusWorkspace(named: "1")
        let tokens = (0 ..< 3).map { WindowToken(pid: pid, windowId: Int(pid) + 100 + $0) }
        for token in tokens {
            _ = WindowAdmissionTestSupport.track(token, in: workspaceId, controller: controller)
        }
        controller.enableNiriLayout()
        let engine = try XCTUnwrap(controller.niriEngine)
        var previous: NodeId?
        for token in tokens {
            previous = engine.addWindow(token: token, to: workspaceId, afterSelection: previous).id
        }
        for column in engine.columns(in: workspaceId) {
            column.width = .fixed(400)
            column.cachedWidth = 0
        }
        controller.motionPolicy.animationsEnabled = true
        controller.layoutRefreshController.resetState()
        controller.layoutRefreshController.displayLinkActivationForTests = { _ in true }
        controller.hasStartedServices = true
        let blocker = WindowAdmissionTestSupport.parkedTask()
        controller.layoutRefreshController.layoutState.activeRefreshTask = blocker
        controller.layoutRefreshController.layoutState.activeRefresh = .init(
            kind: .immediateRelayout,
            reason: .layoutCommand,
            affectedWorkspaceIds: [workspaceId]
        )
        addTeardownBlock { @MainActor [controller] in
            blocker.cancel()
            controller.layoutRefreshController.layoutState.activeRefreshTask = nil
            controller.layoutRefreshController.layoutState.activeRefresh = nil
        }
        return Fixture(controller: controller, workspaceId: workspaceId, monitor: monitor, tokens: tokens)
    }

    private func assertFrames(
        _ actual: [WindowToken: CGRect],
        match expected: [WindowToken: CGRect],
        _ message: String,
        widthAllowance: CGFloat = 0,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for (token, frame) in expected {
            guard let other = actual[token] else {
                XCTFail("\(message): no frame for window \(token.windowId)", file: file, line: line)
                continue
            }
            for (a, b, allowance) in [
                (frame.minX, other.minX, 0), (frame.minY, other.minY, 0),
                (frame.width, other.width, widthAllowance), (frame.height, other.height, 0)
            ] {
                XCTAssertEqual(
                    a, b, accuracy: 1.5 + allowance,
                    "\(message): \(token.windowId) \(frame) vs \(other)", file: file, line: line
                )
            }
        }
    }

    private func checkUndo(
        _ name: String,
        pid: pid_t,
        tabRailAppears: Bool = false,
        setup: (Fixture) -> Void = { _ in },
        change: (Fixture) -> Void
    ) throws {
        let fixture = try makeFixture(pid: pid)
        fixture.mutate { setup(fixture) }
        let original = fixture.settle()
        fixture.change { fixture.mutate { change(fixture) } }
        let drawn = fixture.settle()
        XCTAssertNotEqual(drawn, original, "\(name): the change moved nothing")

        let start = CACurrentMediaTime()
        XCTAssertTrue(fixture.controller.niriLayoutHandler.stepLayoutHistory(.undo), name)

        assertFrames(
            fixture.frames(at: start),
            match: drawn,
            "\(name): jumped at the first frame",
            widthAllowance: tabRailAppears ? fixture.engine.renderStyle.tabIndicatorWidth : 0
        )
        let end = TimeInterval.infinity
        _ = fixture.engine.tickAllColumnAnimations(in: fixture.workspaceId, at: end)
        _ = fixture.engine.tickAllWindowAnimations(in: fixture.workspaceId, at: end)
        assertFrames(fixture.frames(at: end), match: original, "\(name): landed in the wrong place")
    }

    private func order(_ fixture: Fixture, in workspaceId: WorkspaceDescriptor.ID) -> [[WindowToken]] {
        fixture.engine.columns(in: workspaceId).map { $0.windowNodes.map(\.token) }
    }

    func testSettledFramesAreWhereEveryAnimationEndsHoweverLongItRuns() throws {
        let fixture = try makeFixture(pid: 834_232)
        let window = fixture.window(1)
        let token = fixture.tokens[1]
        let now = CACurrentMediaTime()
        let resting = try XCTUnwrap(fixture.frames(at: now)[token])
        let slow = SpringConfig(dampingRatio: 1, stiffness: 1, epsilon: 0.0001)
        window.animateHeightFrom(delta: 200, clock: nil, config: slow, animated: true)
        let state = fixture.controller.workspaceManager.niriViewportState(for: fixture.workspaceId)
        let operation = NiriOperationContext(
            controller: fixture.controller,
            engine: fixture.engine,
            motion: fixture.controller.motionPolicy.snapshot(),
            wsId: fixture.workspaceId,
            windowNode: fixture.window(0),
            monitor: fixture.monitor,
            orientation: .horizontal,
            workingFrame: fixture.controller.niriWorkingFrame(for: fixture.monitor),
            gaps: fixture.controller.innerGap(for: fixture.monitor)
        )

        XCTAssertNotEqual(try XCTUnwrap(fixture.frames(at: now)[token]), resting)
        XCTAssertEqual(try XCTUnwrap(operation.settledFrames(state: state)[token]), resting)
    }

    func testEveryKindOfUndoStartsWhereTheWindowsAreDrawnAndLandsWhereTheyWere() throws {
        try checkUndo("move", pid: 834_211) { fixture in
            fixture.engine.root(for: fixture.workspaceId)!.insertChild(fixture.column(2), at: 0)
        }
        try checkUndo("width", pid: 834_212) { fixture in
            fixture.column(0).width = .fixed(640)
            fixture.column(0).cachedWidth = 0
        }
        try checkUndo("stack", pid: 834_213) { fixture in
            fixture.stack(2, onto: 1)
        }
        try checkUndo("unstack", pid: 834_214, setup: { $0.stack(2, onto: 1) }) { fixture in
            let column = NiriContainer()
            fixture.engine.initializeNewContainerSizing(column, in: fixture.workspaceId)
            column.width = .fixed(400)
            fixture.engine.root(for: fixture.workspaceId)!.insertChild(column, at: 2)
            column.insertChild(fixture.window(2), at: 0)
        }
        try checkUndo("heights", pid: 834_215, setup: { $0.stack(2, onto: 1) }) { fixture in
            fixture.window(1).height = .fixed(300)
        }
        try checkUndo("tabbed", pid: 834_216, tabRailAppears: true, setup: { $0.stack(2, onto: 1) }) { fixture in
            let column = fixture.column(1)
            column.displayMode = .tabbed
            fixture.engine.updateTabbedColumnVisibility(column: column)
        }
        try checkUndo("move and width", pid: 834_217) { fixture in
            fixture.engine.root(for: fixture.workspaceId)!.insertChild(fixture.column(2), at: 0)
            fixture.column(1).width = .fixed(600)
            fixture.column(1).cachedWidth = 0
        }
    }
}
