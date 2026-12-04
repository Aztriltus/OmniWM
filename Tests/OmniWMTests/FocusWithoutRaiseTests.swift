// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import ApplicationServices
@testable import OmniWM
import XCTest

@MainActor
final class FocusWithoutRaiseTests: XCTestCase {
    private enum FocusOperation: Equatable {
        case activate(pid_t)
        case focus(WindowToken)
        case submittedFocus(WindowToken)
        case deactivate(WindowToken)
        case activateSameApp(WindowToken)
        case raise
        case order(UInt32)
    }

    private final class FocusRecorder {
        var operations: [FocusOperation] = []
        var deactivateSucceeds = true
        var activateSameAppSucceeds = true
        var onActivateSameApp: ((WindowToken) -> Void)?
        var queuedRaises: [(job: RunLoopJob, completion: @MainActor @Sendable () -> Void)] = []
        var workerAvailable = true
        var coverage: Bool?
        var coverageQueries: [(windowId: UInt32, candidates: Set<UInt32>)] = []
        var heldFocusCompletions: [@MainActor () -> Void]?
    }

    func testDeferredRetryRaisesAfterImmediateFocusAndProbesOnlyAfterWorkerCompletion() throws {
        for sameApp in [false, true] {
            let fixture = try makeFixture()
            let source = addWindow(
                pid: 830_001,
                windowId: 830_101,
                to: fixture.workspaceId,
                controller: fixture.controller
            )
            let target = addWindow(
                pid: sameApp ? source.pid : source.pid + 1,
                windowId: 830_102, to: fixture.workspaceId, controller: fixture.controller
            )
            setFocused(source, in: fixture.workspaceId, controller: fixture.controller)
            let request = try XCTUnwrap(fixture.controller.focusWindow(
                target, raisesWindow: false, defersRetryRaise: true
            ))
            XCTAssertEqual(fixture.recorder.operations, [.submittedFocus(target)])
            XCTAssertEqual(fixture.recorder.queuedRaises.count, sameApp ? 1 : 0)
            fixture.recorder.operations.removeAll()
            var probes = 0
            fixture.controller.hasStartedServices = true
            fixture.controller.factResolver.factProvider = { _ in probes += 1
                return nil
            }

            fixture.controller.axEventHandler.handleIntentExpired(request.requestId)
            fixture.controller.axEventHandler.handleIntentExpired(request.requestId)

            XCTAssertEqual(fixture.recorder.operations, sameApp ? [] : [.submittedFocus(target)])
            XCTAssertEqual(fixture.recorder.queuedRaises.count, 1)
            XCTAssertEqual(probes, 0)
            XCTAssertEqual(fixture.controller.workspaceManager.nativeManagedFocusToken, source)
            let queued = try XCTUnwrap(fixture.recorder.queuedRaises.first)
            queued.completion()
            queued.completion()
            XCTAssertEqual(probes, 1)
            XCTAssertFalse(fixture.recorder.operations.contains(.raise))
            fixture.recorder.operations.removeAll()

            fixture.controller.axEventHandler.handleIntentExpired(request.requestId)

            XCTAssertEqual(fixture.recorder.operations, [.submittedFocus(target)])
            XCTAssertEqual(fixture.recorder.queuedRaises.count, 2)
            XCTAssertEqual(probes, 1)
        }
    }

    func testDeferredRetrySupersededOrReissuedRequestRejectsOldWorkerCompletion() throws {
        for immediate in [false, true] {
            for sameWindow in [false, true] {
                try assertSupersededOrReissuedRequestRejectsOldWorkerCompletion(
                    immediate: immediate,
                    sameWindow: sameWindow
                )
            }
        }
    }

    private func assertSupersededOrReissuedRequestRejectsOldWorkerCompletion(
        immediate: Bool,
        sameWindow: Bool
    ) throws {
        let fixture = try makeFixture()
        let target = addWindow(
            pid: 830_004,
            windowId: 830_104,
            to: fixture.workspaceId,
            controller: fixture.controller
        )
        let other = addWindow(
            pid: immediate ? target.pid : 830_005,
            windowId: 830_105,
            to: fixture.workspaceId,
            controller: fixture.controller
        )
        if immediate {
            let source = addWindow(
                pid: target.pid,
                windowId: 830_114,
                to: fixture.workspaceId,
                controller: fixture.controller
            )
            setFocused(source, in: fixture.workspaceId, controller: fixture.controller)
        }
        let first = try XCTUnwrap(fixture.controller.focusWindow(
            target, raisesWindow: false, defersRetryRaise: true
        ))
        if !immediate {
            fixture.controller.axEventHandler.handleIntentExpired(first.requestId)
        }
        let old = try XCTUnwrap(fixture.recorder.queuedRaises.first)
        let current = try XCTUnwrap(fixture.controller.focusWindow(
            sameWindow ? target : other, raisesWindow: false, defersRetryRaise: true
        ))
        XCTAssertTrue(old.job.isCancelled)
        if !immediate {
            fixture.controller.axEventHandler.handleIntentExpired(current.requestId)
        }
        XCTAssertEqual(fixture.recorder.queuedRaises.count, 2)
        var probes = 0
        fixture.controller.hasStartedServices = true
        fixture.controller.factResolver.factProvider = { _ in probes += 1
            return nil
        }
        old.completion()
        XCTAssertEqual(probes, 0)
        XCTAssertEqual(fixture.controller.intentLedger.activeManagedRequest?.requestId, current.requestId)
        fixture.recorder.queuedRaises[1].completion()
        XCTAssertEqual(probes, 1)
    }

    func testDeferredRetryUnavailableWorkerStillProbesWithoutMainThreadRaise() throws {
        for immediate in [false, true] {
            let fixture = try makeFixture()
            fixture.recorder.workerAvailable = false
            let target = addWindow(
                pid: 830_006,
                windowId: 830_106,
                to: fixture.workspaceId,
                controller: fixture.controller
            )
            if immediate {
                let source = addWindow(
                    pid: target.pid,
                    windowId: 830_116,
                    to: fixture.workspaceId,
                    controller: fixture.controller
                )
                setFocused(source, in: fixture.workspaceId, controller: fixture.controller)
            }
            var probes = 0
            fixture.controller.hasStartedServices = true
            fixture.controller.factResolver.factProvider = { _ in probes += 1
                return nil
            }
            let request = try XCTUnwrap(fixture.controller.focusWindow(
                target, raisesWindow: false, defersRetryRaise: true
            ))
            if !immediate {
                XCTAssertEqual(probes, 0)
                fixture.recorder.operations.removeAll()
                fixture.controller.axEventHandler.handleIntentExpired(request.requestId)
            }
            XCTAssertEqual(fixture.recorder.operations, [.submittedFocus(target)])
            XCTAssertEqual(probes, 1)
            XCTAssertEqual(fixture.controller.intentLedger.activeManagedRequest?.requestId, request.requestId)
            XCTAssertTrue(fixture.recorder.queuedRaises.isEmpty)
        }
    }

    func testSkippingInitialRaiseCannotReviveStaleSupersededOrCancelledRetry() throws {
        let fixture = try makeFixture()
        let first = addWindow(
            pid: 820_053,
            windowId: 820_153,
            to: fixture.workspaceId,
            controller: fixture.controller
        )
        let replacement = addWindow(
            pid: 820_054,
            windowId: 820_154,
            to: fixture.workspaceId,
            controller: fixture.controller
        )
        let firstRequest = try XCTUnwrap(fixture.controller.focusWindow(first, raisesWindow: false))
        let staleGeneration = fixture.controller.deadlineWheel.schedule(
            intentId: firstRequest.requestId,
            after: .seconds(10)
        )
        _ = fixture.controller.deadlineWheel.schedule(intentId: firstRequest.requestId, after: .seconds(10))
        fixture.recorder.operations.removeAll()

        fixture.controller.axEventHandler.handleIntentExpired(
            firstRequest.requestId,
            deadlineGeneration: staleGeneration
        )

        XCTAssertTrue(fixture.recorder.operations.isEmpty)
        XCTAssertEqual(fixture.controller.intentLedger.activeManagedRequest?.requestId, firstRequest.requestId)
        let replacementRequest = try XCTUnwrap(fixture.controller.focusWindow(replacement, raisesWindow: false))
        fixture.recorder.operations.removeAll()

        fixture.controller.axEventHandler.handleIntentExpired(firstRequest.requestId)
        fixture.controller.retryManagedFocusFronting(firstRequest)

        XCTAssertTrue(fixture.recorder.operations.isEmpty)
        XCTAssertEqual(fixture.controller.intentLedger.activeManagedRequest?.requestId, replacementRequest.requestId)
        _ = fixture.controller.cancelManagedFocusRequest(replacementRequest)
        fixture.controller.axEventHandler.handleIntentExpired(replacementRequest.requestId)
        fixture.controller.retryManagedFocusFronting(replacementRequest)
        XCTAssertTrue(fixture.recorder.operations.isEmpty)
        XCTAssertNil(fixture.controller.intentLedger.activeManagedRequest)
    }

    private func makeFixture() throws -> (
        controller: WMController,
        workspaceId: WorkspaceDescriptor.ID,
        recorder: FocusRecorder
    ) {
        let recorder = FocusRecorder()
        let controller = WindowAdmissionTestSupport.controller(
            prefix: "OmniWMFocusWithoutRaiseTests",
            windowFocusOperations: WindowFocusOperations(
                activateApp: { recorder.operations.append(.activate($0)) },
                focusSpecificWindow: { pid, windowId, _ in
                    recorder.operations.append(.focus(WindowToken(pid: pid, windowId: Int(windowId))))
                },
                submitFocusSpecificWindow: { pid, windowId, _ in
                    recorder.operations.append(.submittedFocus(WindowToken(pid: pid, windowId: Int(windowId))))
                },
                afterSubmittedFocus: { work in
                    if recorder.heldFocusCompletions != nil {
                        recorder.heldFocusCompletions?.append(work)
                    } else {
                        work()
                    }
                },
                deactivateSameAppWindow: { pid, windowId in
                    recorder.operations.append(.deactivate(WindowToken(pid: pid, windowId: Int(windowId))))
                    return recorder.deactivateSucceeds
                },
                activateAndFocusSameAppWindow: { pid, windowId, _ in
                    let token = WindowToken(pid: pid, windowId: Int(windowId))
                    recorder.operations.append(.activateSameApp(token))
                    recorder.onActivateSameApp?(token)
                    return recorder.activateSameAppSucceeds
                },
                raiseWindow: { _ in recorder.operations.append(.raise) },
                orderWindow: { recorder.operations.append(.order($0)) },
                hasOverlappingWindowsAbove: { windowId, candidates in
                    recorder.coverageQueries.append((windowId, candidates))
                    return recorder.coverage
                },
                enqueueRetryRaise: { _, _, job, _, completion in
                    guard recorder.workerAvailable else { return false }
                    recorder.queuedRaises.append((job, completion))
                    return true
                }
            )
        )
        let workspaceId = try XCTUnwrap(
            controller.workspaceManager.workspaceId(for: "1", createIfMissing: true)
        )
        _ = controller.workspaceManager.focusWorkspace(named: "1")
        return (controller, workspaceId, recorder)
    }

    private func addWindow(
        pid: pid_t,
        windowId: Int,
        to workspaceId: WorkspaceDescriptor.ID,
        controller: WMController,
        mode: TrackedWindowMode = .tiling
    ) -> WindowToken {
        controller.workspaceManager.addWindow(
            AXWindowRef(element: AXUIElementCreateApplication(pid), windowId: windowId),
            pid: pid,
            windowId: windowId,
            to: workspaceId,
            mode: mode
        )
    }

    private func hoverFloatingTarget(
        _ target: WindowToken,
        in workspaceId: WorkspaceDescriptor.ID,
        controller: WMController
    ) throws -> ManagedFocusRequest {
        let monitor = try XCTUnwrap(controller.workspaceManager.monitor(for: workspaceId))
        let targetFrame = CGRect(
            x: monitor.visibleFrame.minX + 40,
            y: monitor.visibleFrame.minY + 40,
            width: 240,
            height: 160
        )
        controller.workspaceManager.updateFloatingGeometry(frame: targetFrame, for: target)
        controller.focusPolicyEngine.screenshotSelectionActiveProvider = { false }
        controller.mouseEventHandler.dispatchMouseMoved(
            at: targetFrame.center,
            windowIdUnderPointer: target.windowId
        )
        return try XCTUnwrap(controller.intentLedger.activeManagedRequest)
    }

    private func setFocused(
        _ token: WindowToken,
        in workspaceId: WorkspaceDescriptor.ID,
        controller: WMController,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(
            controller.workspaceManager.confirmManagedFocus(
                token,
                in: workspaceId,
                activateWorkspaceOnMonitor: false
            ),
            file: file,
            line: line
        )
    }
}
