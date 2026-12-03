// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import ApplicationServices
import CoreGraphics
import Foundation
@testable import OmniWM
import OmniWMIPC
import QuartzCore
import XCTest

@MainActor
final class OverviewStructuralCommandTests: XCTestCase {

    func testOverviewGuardExemptsOnlyToggleOverview() {
        XCTAssertFalse(CommandHandler.shouldIgnoreCommand(.presentation(.overview), isOverviewOpen: true))
        XCTAssertTrue(CommandHandler.shouldIgnoreCommand(.column(.moveToFirst), isOverviewOpen: true))
        XCTAssertFalse(CommandHandler.shouldIgnoreCommand(.column(.moveToFirst), isOverviewOpen: false))
    }

    func testNativeFullscreenSnapshotIncludesCardWithFullScreenCaption() throws {
        let fixture = try makeFixture(layouts: [.niri])
        let fullscreen = try addManagedWindow(
            pid: 461_041, windowId: 42, to: fixture.workspaceIds[0], fixture: fixture
        )
        let manager = fixture.controller.workspaceManager
        XCTAssertTrue(manager.markNativeFullscreenSuspended(fullscreen.id, ownsNativeFocus: false))
        var environment = OverviewEnvironment()
        environment.windowTitle = { _ in "Fullscreen Document" }
        environment.windowFrame = { _ in CGRect(x: 100, y: 100, width: 600, height: 500) }
        let facts = OverviewWindowFacts(wmController: fixture.controller, environment: environment)
        let snapshot = OverviewSnapshot(wmController: fixture.controller, facts: facts)
        snapshot.build()
        let projection = OverviewViewportProjection(wmController: fixture.controller, snapshot: snapshot, scale: 1)
        projection.rebuildProjectedLayouts()
        let layout = try XCTUnwrap(projection.layoutsByMonitor[fixture.monitor.id])
        let card = try XCTUnwrap(layout.window(for: fullscreen))
        XCTAssertTrue(card.isNativeFullscreen)
        XCTAssertEqual(card.workspaceId, fixture.workspaceIds[0])
        let layer = OverviewWindowLayer()
        layer.updateContent(card, contentsScale: 2)
        let captions = (layer.root.sublayers ?? []).flatMap { $0.sublayers ?? [] }
            .compactMap { ($0 as? CATextLayer)?.string as? String }
        XCTAssertTrue(captions.contains("Full Screen"))
        XCTAssertTrue(captions.contains("Fullscreen Document"))
    }

    func testOverviewActivationUsesNativeFullscreenOwner() async throws {
        let fixture = try makeFixture(layouts: [.niri])
        let fullscreen = try addManagedWindow(
            pid: 461_042, windowId: 43, to: fixture.workspaceIds[0], fixture: fixture
        )
        let manager = fixture.controller.workspaceManager
        XCTAssertTrue(manager.markNativeFullscreenSuspended(fullscreen.id, ownsNativeFocus: false))
        let focused = expectation(description: "Overview fronts the native fullscreen window")
        fixture.focusRecorder.onFocus = { focused.fulfill() }
        fixture.controller.toggleOverview()
        XCTAssertTrue(fixture.controller.isOverviewOpen())

        fixture.controller.windowActionHandler.dismissOverview()

        XCTAssertFalse(fixture.controller.isOverviewOpen())
        await fulfillment(of: [focused], timeout: failureBound)
        XCTAssertEqual(fixture.focusRecorder.activatedPIDs, [])
        XCTAssertEqual(fixture.focusRecorder.focusedTokens, [fullscreen.id])
        XCTAssertEqual(fixture.focusRecorder.raisedCount, 1)
        XCTAssertEqual(manager.nativeFullscreenRecord(for: fullscreen.id)?.transition, .suspended)
        XCTAssertEqual(manager.layoutReason(for: fullscreen.id), .nativeFullscreen)
        XCTAssertEqual(manager.selectedManagedToken, fullscreen.id)
        while let task = fixture.controller.layoutRefreshController.layoutState.activeRefreshTask { await task.value }
    }

    private final class FocusRecorder {
        var activatedPIDs: [pid_t] = []
        var focusedTokens: [WindowToken] = []
        var raisedCount = 0
        var onFocus: (() -> Void)?

        var callCount: Int {
            activatedPIDs.count + focusedTokens.count + raisedCount
        }
    }

    private struct Fixture {
        let controller: WMController
        let workspaceIds: [WorkspaceDescriptor.ID]
        let monitor: Monitor
        let focusRecorder: FocusRecorder
    }

    func testUnassignableConsumeOrExpelCommandsHaveNoOverviewRouting() throws {
        let fixture = try makeFixture(layouts: [.niri])
        let selected = try addManagedWindow(
            pid: 461_020,
            windowId: 22,
            to: fixture.workspaceIds[0],
            fixture: fixture
        )
        let overview = OverviewController(
            wmController: fixture.controller,
            motionPolicy: fixture.controller.motionPolicy
        )
        let cases = [
            ("consumeOrExpelWindowLeft", HotkeyCommand.windowMovement(.consumeOrExpelLeft)),
            ("consumeOrExpelWindowRight", .windowMovement(.consumeOrExpelRight))
        ]

        for (id, command) in cases {
            XCTAssertNil(HotkeyBindingRegistry.command(for: id))
            XCTAssertNil(
                overview.performStructuralHotkey(command, selectedHandle: selected)
            )
        }
    }

    func testSelectedOverviewHandleMovesInsteadOfLiveFocusedHandle() throws {
        let fixture = try makeFixture(layouts: [.niri])
        let workspaceId = fixture.workspaceIds[0]
        let selected = try addManagedWindow(pid: 461_001, windowId: 1, to: workspaceId, fixture: fixture)
        let liveFocused = try addManagedWindow(pid: 461_001, windowId: 2, to: workspaceId, fixture: fixture)
        let trailing = try addManagedWindow(pid: 461_001, windowId: 3, to: workspaceId, fixture: fixture)
        let engine = try XCTUnwrap(fixture.controller.niriEngine)
        XCTAssertTrue(fixture.controller.workspaceManager.setManagedFocus(liveFocused.id, in: workspaceId))

        let overview = OverviewController(
            wmController: fixture.controller,
            motionPolicy: fixture.controller.motionPolicy
        )
        let outcome = overview.performStructuralHotkey(.column(.moveToLast), selectedHandle: selected)
        let mutation = try XCTUnwrap(outcome?.mutation)

        XCTAssertEqual(
            engine.columns(in: workspaceId).flatMap { $0.windowNodes.map(\.token) },
            [liveFocused.id, trailing.id, selected.id]
        )
        XCTAssertEqual(mutation.selectedHandle, selected)
        XCTAssertEqual(fixture.controller.workspaceManager.selectedManagedToken, liveFocused.id)
        XCTAssertEqual(fixture.controller.workspaceManager.lastFocusedToken(in: workspaceId), selected.id)
        XCTAssertEqual(fixture.focusRecorder.callCount, 0)
    }

    func testNiriStructuralNoOpPreservesOrderingAndRememberedFocus() throws {
        let fixture = try makeFixture(layouts: [.niri])
        let workspaceId = fixture.workspaceIds[0]
        let first = try addManagedWindow(pid: 461_004, windowId: 1, to: workspaceId, fixture: fixture)
        let second = try addManagedWindow(pid: 461_004, windowId: 2, to: workspaceId, fixture: fixture)
        let engine = try XCTUnwrap(fixture.controller.niriEngine)
        XCTAssertTrue(fixture.controller.workspaceManager.setManagedFocus(second.id, in: workspaceId))
        let originalOrder = engine.columns(in: workspaceId).flatMap { $0.windowNodes.map(\.token) }

        let overview = OverviewController(
            wmController: fixture.controller,
            motionPolicy: fixture.controller.motionPolicy
        )
        let outcome = overview.performStructuralHotkey(.column(.moveToFirst), selectedHandle: first)

        XCTAssertEqual(outcome, StructuralMutationOutcome.unchanged)
        XCTAssertEqual(engine.columns(in: workspaceId).flatMap { $0.windowNodes.map(\.token) }, originalOrder)
        XCTAssertEqual(fixture.controller.workspaceManager.lastFocusedToken(in: workspaceId), second.id)
        XCTAssertEqual(fixture.controller.workspaceManager.selectedManagedToken, second.id)
        XCTAssertEqual(fixture.focusRecorder.callCount, 0)
    }

    func testHiddenWindowCannotExecuteOverviewStructuralHotkey() throws {
        let fixture = try makeFixture(layouts: [.niri])
        let workspaceId = fixture.workspaceIds[0]
        _ = try addManagedWindow(pid: 461_030, windowId: 40, to: workspaceId, fixture: fixture)
        let selected = try addManagedWindow(
            pid: 461_031,
            windowId: 41,
            to: workspaceId,
            fixture: fixture
        )
        let engine = try XCTUnwrap(fixture.controller.niriEngine)
        let originalColumns = engine.columns(in: workspaceId).map { $0.windowNodes.map(\.token) }
        fixture.controller.workspaceManager.setAppHidden(
            true,
            pid: selected.pid,
            source: .service
        )
        let overview = OverviewController(
            wmController: fixture.controller,
            motionPolicy: fixture.controller.motionPolicy
        )

        let outcome = overview.performStructuralHotkey(
            .column(.moveToFirst),
            selectedHandle: selected
        )

        XCTAssertEqual(outcome, .unchanged)
        XCTAssertEqual(
            engine.columns(in: workspaceId).map { $0.windowNodes.map(\.token) },
            originalColumns
        )
        XCTAssertEqual(fixture.focusRecorder.callCount, 0)
    }

    func testRemovalCallbackObservesAuthoritativeWindowRemoval() throws {
        let fixture = try makeFixture(layouts: [.niri])
        let workspaceId = fixture.workspaceIds[0]
        let handle = try addManagedWindow(pid: 461_008, windowId: 1, to: workspaceId, fixture: fixture)
        let manager = fixture.controller.workspaceManager
        var callbackTokens: [WindowToken] = []
        var callbackEntryWasPresent = true
        var callbackWorkspaceWasPresent = true
        manager.onWindowRemoved = { entry in
            callbackTokens.append(entry.token)
            callbackEntryWasPresent = manager.entry(for: entry.token) != nil
            callbackWorkspaceWasPresent = manager.workspace(for: entry.token) != nil
        }
        defer { manager.onWindowRemoved = nil }

        let removed = manager.removeWindow(pid: handle.id.pid, windowId: handle.id.windowId)

        XCTAssertEqual(removed?.token, handle.id)
        XCTAssertEqual(callbackTokens, [handle.id])
        XCTAssertFalse(callbackEntryWasPresent)
        XCTAssertFalse(callbackWorkspaceWasPresent)
        XCTAssertNil(manager.entry(for: handle.id))
        XCTAssertNil(manager.workspace(for: handle.id))
    }

    func testHiddenWindowCannotBeginOverviewDrag() throws {
        let fixture = try makeFixture(layouts: [.niri])
        let workspaceId = fixture.workspaceIds[0]
        let handle = try addManagedWindow(
            pid: 461_032,
            windowId: 42,
            to: workspaceId,
            fixture: fixture
        )
        let prepared = try prepareDragOverview(fixture)
        fixture.controller.workspaceManager.setAppHidden(
            true,
            pid: handle.pid,
            source: .service
        )

        prepared.overview.drag.beginDrag(
            on: fixture.monitor.id,
            handle: handle,
            startPoint: .zero
        )

        XCTAssertFalse(prepared.overview.hasActiveDragSession)
    }

    func testDragDoesNotMutateAfterDraggedApplicationBecomesHidden() throws {
        let fixture = try makeFixture(layouts: [.niri])
        let workspaceId = fixture.workspaceIds[0]
        let target = try addManagedWindow(
            pid: 461_033,
            windowId: 43,
            to: workspaceId,
            fixture: fixture
        )
        let dragged = try addManagedWindow(
            pid: 461_034,
            windowId: 44,
            to: workspaceId,
            fixture: fixture
        )
        let prepared = try prepareDragOverview(fixture)
        let targetFrame = try XCTUnwrap(prepared.layout.window(for: target)?.overviewFrame)
        let dropPoint = CGPoint(
            x: targetFrame.midX,
            y: targetFrame.maxY - targetFrame.height * 0.1
        )
        let engine = try XCTUnwrap(fixture.controller.niriEngine)
        let originalColumns = engine.columns(in: workspaceId).map { $0.windowNodes.map(\.token) }

        prepared.overview.drag.beginDrag(on: fixture.monitor.id, handle: dragged, startPoint: .zero)
        prepared.overview.drag.updateDrag(on: fixture.monitor.id, at: dropPoint)
        XCTAssertTrue(prepared.overview.hasActiveDragSession)
        fixture.controller.workspaceManager.setAppHidden(
            true,
            pid: dragged.pid,
            source: .service
        )
        prepared.overview.drag.endDrag(on: fixture.monitor.id, at: dropPoint)

        XCTAssertFalse(prepared.overview.hasActiveDragSession)
        XCTAssertEqual(
            engine.columns(in: workspaceId).map { $0.windowNodes.map(\.token) },
            originalColumns
        )
        XCTAssertEqual(fixture.controller.workspaceManager.workspace(for: dragged.id), workspaceId)
        XCTAssertEqual(fixture.focusRecorder.callCount, 0)
    }

    func testMouseDragInsertsNiriCardAtTargetRegion() throws {
        let cases: [(Bool, pid_t, Int)] = [(true, 461_020, 20), (false, 461_021, 23)]
        for (upperRegion, pid, firstWindowId) in cases {
            let fixture = try makeFixture(layouts: [.niri])
            let workspaceId = fixture.workspaceIds[0]
            let target = try addManagedWindow(pid: pid, windowId: firstWindowId, to: workspaceId, fixture: fixture)
            _ = try addManagedWindow(pid: pid, windowId: firstWindowId + 1, to: workspaceId, fixture: fixture)
            let dragged = try addManagedWindow(pid: pid, windowId: firstWindowId + 2, to: workspaceId, fixture: fixture)
            let prepared = try prepareDragOverview(fixture)
            let targetFrame = try XCTUnwrap(prepared.layout.window(for: target)?.overviewFrame)
            let dropPoint = CGPoint(
                x: targetFrame.midX,
                y: upperRegion ? targetFrame.maxY - targetFrame.height * 0.1 : targetFrame.minY + targetFrame
                    .height * 0.1
            )

            withBlockedLayoutRefreshes(fixture) {
                prepared.overview.drag.beginDrag(on: fixture.monitor.id, handle: dragged, startPoint: .zero)
                prepared.overview.drag.updateDrag(on: fixture.monitor.id, at: dropPoint)
                prepared.overview.drag.endDrag(on: fixture.monitor.id, at: dropPoint)
            }

            let engine = try XCTUnwrap(fixture.controller.niriEngine)
            let targetNode = try XCTUnwrap(engine.findNode(for: target, in: workspaceId))
            let targetColumn = try XCTUnwrap(engine.findColumn(containing: targetNode, in: workspaceId))
            XCTAssertEqual(
                targetColumn.windowNodes.map(\.token),
                upperRegion ? [target.id, dragged.id] : [dragged.id, target.id]
            )
            XCTAssertEqual(fixture.controller.workspaceManager.workspace(for: dragged.id), workspaceId)
            XCTAssertEqual(prepared.overview.selectedWindowHandle, dragged)
            XCTAssertEqual(fixture.focusRecorder.callCount, 0)
        }
    }

    func testMouseDragInsertsNiriWindowAtExactColumnGap() throws {
        let fixture = try makeFixture(layouts: [.niri])
        let workspaceId = fixture.workspaceIds[0]
        let first = try addManagedWindow(pid: 461_022, windowId: 26, to: workspaceId, fixture: fixture)
        let second = try addManagedWindow(pid: 461_022, windowId: 27, to: workspaceId, fixture: fixture)
        let dragged = try addManagedWindow(pid: 461_022, windowId: 28, to: workspaceId, fixture: fixture)
        let prepared = try prepareDragOverview(fixture)
        let gap = try XCTUnwrap(
            prepared.layout.niriColumnDropZonesByWorkspace[workspaceId]?
                .first(where: { $0.insertIndex == 1 })
        )
        let dropPoint = CGPoint(x: gap.frame.midX, y: gap.frame.midY)

        withBlockedLayoutRefreshes(fixture) {
            prepared.overview.drag.beginDrag(on: fixture.monitor.id, handle: dragged, startPoint: .zero)
            prepared.overview.drag.updateDrag(on: fixture.monitor.id, at: dropPoint)
            prepared.overview.drag.endDrag(on: fixture.monitor.id, at: dropPoint)
        }

        let engine = try XCTUnwrap(fixture.controller.niriEngine)
        XCTAssertEqual(
            engine.columns(in: workspaceId).map { $0.windowNodes.map(\.token) },
            [[first.id], [dragged.id], [second.id]]
        )
        XCTAssertEqual(prepared.overview.selectedWindowHandle, dragged)
        XCTAssertEqual(fixture.focusRecorder.callCount, 0)
    }

    func testOverviewSelectionSettlesExistingReorderAndViewportMotion() async throws {
        let fixture = try makeFixture(layouts: [.niri])
        let controller = fixture.controller
        let workspaceId = fixture.workspaceIds[0]
        var handles: [WindowHandle] = []
        for index in 0 ..< 4 {
            handles.append(try addManagedWindow(pid: 461_060, windowId: 60 + index, to: workspaceId, fixture: fixture))
        }
        let refresh = controller.layoutRefreshController
        refresh.requestImmediateRelayout(reason: .overviewMutation, affectedWorkspaceIds: [workspaceId])
        while let task = refresh.layoutState.activeRefreshTask { await task.value }
        let target = try XCTUnwrap(handles.last)
        let prepared = try prepareDragOverview(fixture)
        let overview = prepared.overview
        controller.motionPolicy.animationsEnabled = true
        let engine = try XCTUnwrap(controller.niriEngine)
        overview.onPrepareActivation = controller.windowActionHandler.prepareOverviewSelection
        refresh.displayLinkActivationForTests = { _ in true }

        XCTAssertTrue(overview.executeStructuralHotkey(.column(.moveToFirst), selectedHandle: target)?
            .didMutate == true)
        XCTAssertTrue(engine.hasAnyColumnAnimationsRunning(in: workspaceId))
        let state = controller.workspaceManager.niriViewportState(for: workspaceId)
        var previous = state
        previous.viewOffset -= 200
        var spring = state
        spring.springOffset(to: state.viewOffset)
        controller.workspaceManager.animationDriver.reconcileViewportCommit(
            workspaceId: workspaceId, previous: previous, next: state, transition: spring.offsetTransition
        )
        XCTAssertTrue(controller.workspaceManager.animationDriver.hasMotion(in: workspaceId))

        overview.dismiss(reason: .selection, targetWindow: target, animated: false)

        XCTAssertFalse(engine.hasAnyColumnAnimationsRunning(in: workspaceId))
        XCTAssertFalse(engine.hasAnyWindowAnimationsRunning(in: workspaceId))
        XCTAssertFalse(controller.workspaceManager.animationDriver.hasMotion(in: workspaceId))
        XCTAssertFalse(controller.workspaceManager.niriViewportState(for: workspaceId).hasPendingOffsetAnimation)
        let settled = try XCTUnwrap(controller.niriLayoutHandler.settledFrames(in: workspaceId)?[target.id])
        while let task = refresh.layoutState.activeRefreshTask { await task.value }
        XCTAssertEqual(engine.captureWindowFrames(in: workspaceId)[target.id], settled)
    }

    func testOverviewMoveOfInactiveColumnKeepsColumnsOutsideMovedRangeInPlace() async throws {
        let fixture = try makeFixture(layouts: [.niri])
        let controller = fixture.controller
        let workspaceId = fixture.workspaceIds[0]
        let engine = try XCTUnwrap(controller.niriEngine)
        let widths: [CGFloat] = [250, 400, 300, 450, 200, 600, 300, 300]
        var handles: [WindowHandle] = []
        for index in widths.indices {
            handles.append(try addManagedWindow(pid: 461_090, windowId: 90 + index, to: workspaceId, fixture: fixture))
        }
        let columns = engine.columns(in: workspaceId)
        XCTAssertEqual(columns.flatMap { $0.windowNodes.map(\.token) }, handles.map(\.id))
        for (column, width) in zip(columns, widths) {
            column.width = .fixed(width)
        }
        let refresh = controller.layoutRefreshController
        refresh.requestImmediateRelayout(reason: .overviewMutation, affectedWorkspaceIds: [workspaceId])
        while let task = refresh.layoutState.activeRefreshTask { await task.value }

        let active = handles[3]
        let activeNode = try XCTUnwrap(engine.findNode(for: active, in: workspaceId))
        XCTAssertTrue(controller.workspaceManager.setManagedFocus(active.id, in: workspaceId))
        controller.workspaceManager.withNiriViewportState(for: workspaceId) { state in
            state.selectedNodeId = activeNode.id
            state.activeColumnIndex = 3
            state.jumpOffset(to: -700)
        }
        refresh.requestImmediateRelayout(reason: .overviewMutation, affectedWorkspaceIds: [workspaceId])
        while let task = refresh.layoutState.activeRefreshTask { await task.value }

        let gap = controller.innerGap(for: fixture.monitor)
        let stateBefore = controller.workspaceManager.niriViewportState(for: workspaceId)
        XCTAssertEqual(stateBefore.activeColumnIndex, 3)
        let cameraBefore = stateBefore.viewPosPixels(columns: engine.columns(in: workspaceId), gap: gap)
        let stationary = handles[1]
        let stationaryBefore = try XCTUnwrap(engine.captureWindowFrames(in: workspaceId)[stationary.id])

        let overview = try prepareDragOverview(fixture).overview
        let moved = handles[5]
        XCTAssertTrue(overview.executeStructuralHotkey(.column(.moveToIndex(3)), selectedHandle: moved)?
            .didMutate == true)

        let reordered = engine.columns(in: workspaceId)
        XCTAssertEqual(
            reordered.flatMap { $0.windowNodes.map(\.token) },
            [0, 1, 5, 2, 3, 4, 6, 7].map { handles[$0].id }
        )
        let stateAfterCommand = controller.workspaceManager.niriViewportState(for: workspaceId)
        let cameraPreservingOffset = cameraBefore - stateAfterCommand.columnX(at: 2, columns: reordered, gap: gap)
        XCTAssertEqual(stateAfterCommand.activeColumnIndex, 2)
        XCTAssertEqual(stateAfterCommand.viewOffset, cameraPreservingOffset)

        while let task = refresh.layoutState.activeRefreshTask { await task.value }

        let stateAfterRelayout = controller.workspaceManager.niriViewportState(for: workspaceId)
        XCTAssertEqual(stateAfterRelayout.activeColumnIndex, 2)
        XCTAssertEqual(stateAfterRelayout.viewOffset, cameraPreservingOffset)
        let stationaryAfter = try XCTUnwrap(engine.captureWindowFrames(in: workspaceId)[stationary.id])
        XCTAssertEqual(stationaryAfter.minX, stationaryBefore.minX)
    }

    private func makeFixture(layouts: [LayoutType] = [.niri]) throws -> Fixture {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniWMOverviewStructuralCommandTests-\(UUID().uuidString)", isDirectory: true)
        let settings = SettingsStore(
            persistence: SettingsFilePersistence(
                directory: root.appendingPathComponent("config", isDirectory: true),
                startWatching: false,
                deferSaves: false
            ),
            runtimeState: RuntimeStateStore(
                directory: root.appendingPathComponent("state", isDirectory: true),
                deferSaves: false
            ),
            autosaveEnabled: false
        )
        settings.animationsEnabled = false
        let focusRecorder = FocusRecorder()
        let controller = WMController(
            settings: settings,
            windowFocusOperations: WindowFocusOperations(
                activateApp: { focusRecorder.activatedPIDs.append($0) },
                focusSpecificWindow: { pid, windowId, _ in
                    focusRecorder.focusedTokens.append(WindowToken(pid: pid, windowId: Int(windowId)))
                    focusRecorder.onFocus?()
                },
                raiseWindow: { _ in focusRecorder.raisedCount += 1 }
            )
        )
        let frame = CGRect(x: 0, y: 0, width: 1600, height: 900)
        let monitor = Monitor(
            id: .init(displayId: 46_100),
            displayId: 46_100,
            frame: frame,
            visibleFrame: frame,
            hasNotch: false,
            name: "Overview Structural Tests"
        )
        controller.workspaceManager.applyMonitorConfigurationChange([monitor])
        controller.workspaceManager.applySettings()

        let niriEngine = NiriLayoutEngine()
        niriEngine.animationClock = controller.animationClock
        controller.niriEngine = niriEngine
        controller.niriLayoutHandler.syncMonitorsToNiriEngine()

        let dwindleEngine = DwindleLayoutEngine()
        dwindleEngine.animationClock = controller.animationClock
        controller.dwindleEngine = dwindleEngine

        let workspaceIds = try layouts.indices.map { index in
            try XCTUnwrap(
                controller.workspaceManager.workspaceId(for: String(index + 1), createIfMissing: false)
            )
        }
        XCTAssertTrue(controller.workspaceManager.setActiveWorkspace(workspaceIds[0], on: monitor.id))

        return Fixture(
            controller: controller,
            workspaceIds: workspaceIds,
            monitor: monitor,
            focusRecorder: focusRecorder
        )
    }

    private func prepareDragOverview(
        _ fixture: Fixture
    ) throws -> (overview: OverviewController, layout: OverviewLayout) {
        let workspaceManager = fixture.controller.workspaceManager
        var workspaces: [OverviewWorkspaceLayoutItem] = []
        var windowData: [WindowHandle: OverviewWindowLayoutData] = [:]
        var framesByToken: [WindowToken: CGRect] = [:]

        for monitor in workspaceManager.monitors {
            let activeWorkspaceId = workspaceManager.activeWorkspace(on: monitor.id)?.id
            for workspace in workspaceManager.workspaces(on: monitor.id) {
                workspaces.append(OverviewWorkspaceLayoutItem(
                    id: workspace.id,
                    name: workspace.name,
                    isActive: workspace.id == activeWorkspaceId
                ))
                for entry in workspaceManager.entries(in: workspace.id) {
                    guard let handle = workspaceManager.handle(for: entry.token) else { continue }
                    let ordinal = CGFloat(entry.windowId % 10)
                    let frame = CGRect(
                        x: 50 + ordinal * 20,
                        y: 80 + ordinal * 15,
                        width: 520,
                        height: 360
                    )
                    framesByToken[entry.token] = frame
                    windowData[handle] = OverviewWindowLayoutData(
                        token: entry.token,
                        workspaceId: entry.workspaceId,
                        title: "Window \(entry.windowId)",
                        appName: "Test",
                        appIcon: nil,
                        frame: frame
                    )
                }
            }
        }

        var environment = OverviewEnvironment()
        environment.windowTitle = { "Window \($0.windowId)" }
        environment.windowFrame = { framesByToken[$0.token] }
        let overview = OverviewController(
            wmController: fixture.controller,
            motionPolicy: fixture.controller.motionPolicy,
            environment: environment
        )
        overview.prepareOpenState()
        overview.onAnimationComplete(state: .open)

        var niriSnapshots: [WorkspaceDescriptor.ID: NiriOverviewWorkspaceSnapshot] = [:]
        for workspaceId in fixture.workspaceIds
            where workspaceManager.activeLayoutKind(for: workspaceId) == .niri
        {
            niriSnapshots[workspaceId] = fixture.controller.niriLayoutHandler.overviewSnapshot(for: workspaceId)
        }
        let layout = OverviewLayoutCalculator(
            screenFrame: OverviewLayoutCalculator.viewportFrame(for: fixture.monitor.frame),
            scale: OverviewLayoutCalculator.clampedScale(
                CGFloat(fixture.controller.settings.overview.zoom)
            )
        ).calculateLayout(
            workspaces: workspaces,
            windows: windowData,
            niriSnapshotsByWorkspace: niriSnapshots,
            searchQuery: ""
        )
        return (overview, layout)
    }

    private func addManagedWindow(
        pid: pid_t,
        windowId: Int,
        to workspaceId: WorkspaceDescriptor.ID,
        fixture: Fixture
    ) throws -> WindowHandle {
        let controller = fixture.controller
        let token = controller.workspaceManager.addWindow(
            AXWindowRef(element: AXUIElementCreateApplication(pid), windowId: windowId),
            pid: pid,
            windowId: windowId,
            to: workspaceId
        )
        controller.workspaceManager.withEngineMutationScope(in: workspaceId) {
            switch controller.workspaceManager.activeLayoutKind(for: workspaceId) {
            case .niri:
                _ = controller.niriEngine?.addWindow(token: token, to: workspaceId, afterSelection: nil)
            case .dwindle:
                _ = controller.dwindleEngine?.addWindow(
                    token: token,
                    to: workspaceId,
                    activeWindowFrame: nil
                )
            }
        }
        return try XCTUnwrap(controller.workspaceManager.handle(for: token))
    }

    private func withBlockedLayoutRefreshes<T>(
        _ fixture: Fixture,
        _ body: () throws -> T
    ) rethrows -> T {
        let blocker = WindowAdmissionTestSupport.parkedTask()
        let refreshController = fixture.controller.layoutRefreshController
        refreshController.layoutState.activeRefreshTask = blocker
        refreshController.layoutState.activeRefresh = .init(
            kind: .immediateRelayout,
            reason: .overviewMutation,
            affectedWorkspaceIds: [fixture.workspaceIds[0]]
        )
        defer {
            blocker.cancel()
            refreshController.layoutState.activeRefreshTask = nil
            refreshController.layoutState.activeRefresh = nil
            refreshController.layoutState.pendingRefresh = nil
        }
        return try body()
    }
}
