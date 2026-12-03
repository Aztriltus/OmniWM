// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import ApplicationServices
import Foundation
@testable import OmniWM
import XCTest

@MainActor
final class ManagedFocusAdmissionTests: XCTestCase {
    func testExternalNiriTabActivationImmediatelyReconcilesHiddenFlags() throws {
        let controller = WindowAdmissionTestSupport.controller()
        defer { controller.layoutRefreshController.resetState() }
        let manager = controller.workspaceManager
        let workspaceId = try XCTUnwrap(manager.workspaceId(for: "1", createIfMissing: true))
        _ = try XCTUnwrap(manager.focusWorkspace(named: "1"))
        controller.motionPolicy.animationsEnabled = false
        controller.niriLayoutHandler.enableNiriLayout()
        let engine = try XCTUnwrap(controller.niriEngine)
        let firstToken = WindowToken(pid: 468_260, windowId: 468_261)
        let secondToken = WindowToken(pid: 468_260, windowId: 468_262)
        _ = WindowAdmissionTestSupport.track(firstToken, in: workspaceId, controller: controller)
        _ = WindowAdmissionTestSupport.track(secondToken, in: workspaceId, controller: controller)
        let (first, second) = manager.withEngineMutationScope {
            let first = engine.addWindow(token: firstToken, to: workspaceId, afterSelection: nil)
            let second = engine.addWindow(token: secondToken, to: workspaceId, afterSelection: first.id)
            return (first, second)
        }
        let column = try XCTUnwrap(engine.findColumn(containing: first, in: workspaceId))
        let secondColumn = try XCTUnwrap(engine.findColumn(containing: second, in: workspaceId))
        manager.withEngineMutationScope {
            second.detach()
            secondColumn.remove()
            column.appendChild(second)
            column.displayMode = .tabbed
            column.setActiveTileIdx(0)
            engine.updateTabbedColumnVisibility(column: column)
        }
        XCTAssertTrue(manager.confirmManagedFocus(firstToken, in: workspaceId, activateWorkspaceOnMonitor: false))
        XCTAssertFalse(first.isHiddenInTabbedMode)
        XCTAssertTrue(second.isHiddenInTabbedMode)
        let entry = try XCTUnwrap(manager.entry(for: secondToken))

        controller.axEventHandler.handleManagedAppActivation(
            entry: entry,
            isWorkspaceActive: true,
            appFullscreen: false,
            source: .focusedWindowChanged,
            origin: .external
        )

        XCTAssertEqual(manager.nativeManagedFocusToken, secondToken)
        XCTAssertEqual(manager.niriViewportState(for: workspaceId).selectedNodeId, second.id)
        XCTAssertEqual(column.activeTileIdx, 1)
        XCTAssertTrue(first.isHiddenInTabbedMode)
        XCTAssertFalse(second.isHiddenInTabbedMode)
    }

    func testUnexpectedActivationPreservesManagedSelectionBeforeFactResolution() throws {
        let controller = WindowAdmissionTestSupport.controller()
        let workspaceId = try XCTUnwrap(
            controller.workspaceManager.workspaceId(for: "1", createIfMissing: true)
        )
        let token = controller.workspaceManager.addWindow(
            AXWindowRef(element: AXUIElementCreateApplication(467_211), windowId: 467_221),
            pid: 467_211,
            windowId: 467_221,
            to: workspaceId
        )
        XCTAssertTrue(
            controller.workspaceManager.confirmManagedFocus(
                token,
                in: workspaceId,
                activateWorkspaceOnMonitor: false
            )
        )
        controller.factResolver.factProvider = { _ in nil }
        controller.hasStartedServices = true

        controller.axEventHandler.handleAppActivation(pid: 467_212, source: .cgsFrontAppChanged)

        XCTAssertTrue(controller.workspaceManager.nativeFocusOwner.isExternal)
        XCTAssertEqual(controller.workspaceManager.selectedManagedToken, token)
        XCTAssertNil(controller.workspaceManager.renderableFocusToken)
    }

    func testKnownAXPidAliasPreservesPendingCommandTargetBeforeFactResolution() throws {
        let controller = WindowAdmissionTestSupport.controller()
        let workspaceId = try XCTUnwrap(
            controller.workspaceManager.workspaceId(for: "1", createIfMissing: true)
        )
        let logicalPID: pid_t = 467_903
        let axPID: pid_t = 467_904
        let token = controller.workspaceManager.addWindow(
            AXWindowRef(element: AXUIElementCreateApplication(axPID), windowId: 467_905),
            pid: logicalPID,
            windowId: 467_905,
            to: workspaceId
        )
        XCTAssertTrue(
            controller.workspaceManager.confirmManagedFocus(
                token,
                in: workspaceId,
                activateWorkspaceOnMonitor: false
            )
        )
        let request = controller.intentLedger.beginManagedRequest(token: token, workspaceId: workspaceId)
        _ = controller.workspaceManager.beginManagedFocusRequest(
            token,
            in: workspaceId,
            requestId: request.requestId
        )
        controller.factResolver.factProvider = { _ in nil }
        controller.hasStartedServices = true

        controller.axEventHandler.handleAppActivation(pid: axPID, source: .cgsFrontAppChanged)

        XCTAssertEqual(controller.intentLedger.activeManagedRequest?.token, token)
        XCTAssertEqual(controller.workspaceManager.pendingFocusedToken, token)
        XCTAssertFalse(controller.workspaceManager.nativeFocusOwner.isExternal)
    }

    func testSupersededActivationFactsCannotRestoreStaleCommandTarget() throws {
        let controller = WindowAdmissionTestSupport.controller()
        let workspaceId = try XCTUnwrap(
            controller.workspaceManager.workspaceId(for: "1", createIfMissing: true)
        )
        let managedPID: pid_t = 467_911
        let externalPID: pid_t = 467_912
        let windowId = 467_913
        let axRef = AXWindowRef(element: AXUIElementCreateApplication(managedPID), windowId: windowId)
        let token = controller.workspaceManager.addWindow(
            axRef,
            pid: managedPID,
            windowId: windowId,
            to: workspaceId
        )
        XCTAssertTrue(
            controller.workspaceManager.confirmManagedFocus(
                token,
                in: workspaceId,
                activateWorkspaceOnMonitor: false
            )
        )
        controller.factResolver.factProvider = { _ in nil }
        controller.hasStartedServices = true
        controller.axEventHandler.handleAppActivation(pid: managedPID, source: .cgsFrontAppChanged)
        controller.axEventHandler.handleAppActivation(pid: externalPID, source: .cgsFrontAppChanged)

        controller.axEventHandler.handleActivationFactsResolved(
            ActivationFacts(
                pid: managedPID,
                source: .cgsFrontAppChanged,
                origin: .external,
                observationGeneration: 1,
                requestedAtSeq: 0,
                focusedWindow: FocusedWindowFact(
                    axRef: axRef,
                    isFullscreen: false,
                    isSystemModalSurface: false
                )
            )
        )

        XCTAssertTrue(controller.workspaceManager.nativeFocusOwner.isExternal)
        XCTAssertEqual(controller.workspaceManager.selectedManagedToken, token)
        XCTAssertNil(controller.workspaceManager.renderableFocusToken)
    }

    func testStaleFocusedRetryCannotSupersedeNewerExternalActivation() throws {
        let controller = WindowAdmissionTestSupport.controller()
        let workspaceId = try XCTUnwrap(
            controller.workspaceManager.workspaceId(for: "1", createIfMissing: true)
        )
        let firstPID: pid_t = 467_914
        let secondPID: pid_t = 467_915
        let firstToken = WindowToken(pid: firstPID, windowId: 467_916)
        let secondToken = WindowToken(pid: secondPID, windowId: 467_917)
        _ = WindowAdmissionTestSupport.track(firstToken, in: workspaceId, controller: controller)
        let secondAXRef = WindowAdmissionTestSupport.track(secondToken, in: workspaceId, controller: controller)
        XCTAssertTrue(
            controller.workspaceManager.confirmManagedFocus(
                firstToken,
                in: workspaceId,
                activateWorkspaceOnMonitor: false
            )
        )
        controller.factResolver.factProvider = { _ in nil }
        controller.hasStartedServices = true
        controller.axEventHandler.handleAppActivation(pid: firstPID, source: .cgsFrontAppChanged)
        controller.axEventHandler.handleAppActivation(pid: secondPID, source: .cgsFrontAppChanged)

        controller.axEventHandler.handleAppActivation(
            pid: firstPID,
            source: .focusedWindowChanged,
            origin: .retry,
            causalObservationGeneration: 1
        )
        controller.axEventHandler.handleActivationFactsResolved(
            ActivationFacts(
                pid: secondPID,
                source: .cgsFrontAppChanged,
                origin: .external,
                observationGeneration: 2,
                requestedAtSeq: 0,
                focusedWindow: FocusedWindowFact(
                    axRef: secondAXRef,
                    isFullscreen: false,
                    isSystemModalSurface: false
                )
            )
        )

        XCTAssertEqual(controller.workspaceManager.selectedManagedToken, secondToken)
        XCTAssertFalse(controller.workspaceManager.nativeFocusOwner.isExternal)
    }

    func testStaleFocusedRetryRetiresBeforeFocusPolicySuppression() {
        let controller = WindowAdmissionTestSupport.controller()
        let stalePID: pid_t = 467_920
        let currentPID: pid_t = 467_921
        let windowId: UInt32 = 467_922
        let token = WindowToken(pid: stalePID, windowId: Int(windowId))
        let axRef = AXWindowRef(element: AXUIElementCreateApplication(stalePID), windowId: token.windowId)
        controller.factResolver.factProvider = { _ in nil }
        controller.hasStartedServices = true
        controller.axEventHandler.handleAppActivation(pid: stalePID, source: .focusedWindowChanged)
        controller.axEventHandler.handleAppActivation(pid: currentPID, source: .focusedWindowChanged)
        XCTAssertTrue(
            controller.axEventHandler.scheduleAdmissionRetry(
                windowId: windowId,
                expectedToken: token,
                axRef: axRef,
                reason: .factsDeferred,
                trigger: .focused(
                    token: token,
                    source: .workspaceDidActivateApplication,
                    observationGeneration: 1,
                    callbackGeneration: nil
                )
            )
        )
        controller.focusPolicyEngine.beginLease(
            owner: .nativeMenu,
            reason: "test",
            duration: nil
        )

        controller.axEventHandler.handleAppActivation(
            pid: stalePID,
            source: .workspaceDidActivateApplication,
            origin: .retry,
            causalObservationGeneration: 1
        )

        XCTAssertNil(controller.axEventHandler.admissionRetryStateByWindowId[windowId])
    }

    func testFrontmostRetriedAuthoritativeSystemModalUsesFocusNeutralOrdering() throws {
        var operations: [String] = []
        let controller = WindowAdmissionTestSupport.controller(
            prefix: "OmniWMRetriedSystemModalOrderingTests",
            windowFocusOperations: WindowFocusOperations(
                activateApp: { _ in operations.append("activate") },
                focusSpecificWindow: { _, _, _ in operations.append("focus") },
                raiseWindow: { _ in operations.append("raise") },
                orderWindow: { operations.append("order:\($0)") }
            )
        )
        let workspaceId = try XCTUnwrap(
            controller.workspaceManager.workspaceId(for: "1", createIfMissing: true)
        )
        let previousToken = WindowToken(pid: 467_923, windowId: 467_924)
        let modalToken = WindowToken(pid: previousToken.pid, windowId: 467_925)
        _ = WindowAdmissionTestSupport.track(previousToken, in: workspaceId, controller: controller)
        let modalRef = WindowAdmissionTestSupport.track(
            modalToken,
            in: workspaceId,
            controller: controller
        )
        XCTAssertTrue(
            controller.workspaceManager.confirmManagedFocus(
                previousToken,
                in: workspaceId,
                activateWorkspaceOnMonitor: false
            )
        )
        controller.axEventHandler.frontmostApplicationPIDProvider = { modalToken.pid }
        controller.hasStartedServices = true

        controller.axEventHandler.handleActivationFactsResolved(
            ActivationFacts(
                pid: modalToken.pid,
                source: .focusedWindowChanged,
                origin: .retry,
                observationGeneration: 0,
                requestedAtSeq: 0,
                focusedWindow: FocusedWindowFact(
                    axRef: modalRef,
                    isFullscreen: false,
                    isSystemModalSurface: true
                )
            )
        )

        XCTAssertEqual(controller.workspaceManager.selectedManagedToken, modalToken)
        XCTAssertEqual(controller.workspaceManager.systemModalFocusToken, modalToken)
        XCTAssertEqual(operations, ["order:\(modalToken.windowId)"])
        XCTAssertNil(controller.intentLedger.activeManagedRequest)
        XCTAssertNil(controller.workspaceManager.pendingFocusedToken)

        operations.removeAll()
        let entry = try XCTUnwrap(controller.workspaceManager.entry(for: modalToken))
        controller.axEventHandler.handleManagedAppActivation(
            entry: entry,
            isWorkspaceActive: true,
            appFullscreen: false,
            source: .focusedWindowChanged,
            origin: .external
        )
        controller.axEventHandler.handleManagedAppActivation(
            entry: entry,
            isWorkspaceActive: true,
            appFullscreen: false,
            source: .workspaceDidActivateApplication,
            origin: .retry
        )

        XCTAssertTrue(operations.isEmpty)
    }

    func testBackgroundRetriedAuthoritativeSystemModalDoesNotMutateFocusOrOrder() throws {
        var operations: [String] = []
        let controller = WindowAdmissionTestSupport.controller(
            prefix: "OmniWMBackgroundRetriedSystemModalTests",
            windowFocusOperations: WindowFocusOperations(
                activateApp: { _ in operations.append("activate") },
                focusSpecificWindow: { _, _, _ in operations.append("focus") },
                raiseWindow: { _ in operations.append("raise") },
                orderWindow: { _ in operations.append("order") }
            )
        )
        let workspaceId = try XCTUnwrap(
            controller.workspaceManager.workspaceId(for: "1", createIfMissing: true)
        )
        let frontmostToken = WindowToken(pid: 467_926, windowId: 467_927)
        let backgroundModalToken = WindowToken(pid: 467_928, windowId: 467_929)
        _ = WindowAdmissionTestSupport.track(frontmostToken, in: workspaceId, controller: controller)
        let backgroundModalRef = WindowAdmissionTestSupport.track(
            backgroundModalToken,
            in: workspaceId,
            controller: controller
        )
        XCTAssertTrue(
            controller.workspaceManager.confirmManagedFocus(
                frontmostToken,
                in: workspaceId,
                activateWorkspaceOnMonitor: false
            )
        )
        controller.axEventHandler.frontmostApplicationPIDProvider = { frontmostToken.pid }
        controller.hasStartedServices = true

        controller.axEventHandler.handleActivationFactsResolved(
            ActivationFacts(
                pid: backgroundModalToken.pid,
                source: .focusedWindowChanged,
                origin: .retry,
                observationGeneration: 0,
                requestedAtSeq: 0,
                focusedWindow: FocusedWindowFact(
                    axRef: backgroundModalRef,
                    isFullscreen: false,
                    isSystemModalSurface: true
                )
            )
        )

        XCTAssertEqual(controller.workspaceManager.selectedManagedToken, frontmostToken)
        XCTAssertNil(controller.workspaceManager.systemModalFocusToken)
        XCTAssertTrue(operations.isEmpty)
        XCTAssertNil(controller.intentLedger.activeManagedRequest)
        XCTAssertNil(controller.workspaceManager.pendingFocusedToken)
    }

    func testBackgroundFocusedWindowChangeRequiresMouseAuthorityBeforeMutation() throws {
        let controller = WindowAdmissionTestSupport.controller()
        let workspaceId = try XCTUnwrap(
            controller.workspaceManager.workspaceId(for: "1", createIfMissing: true)
        )
        let frontmostToken = WindowToken(pid: 468_001, windowId: 468_002)
        let backgroundToken = WindowToken(pid: 468_003, windowId: 468_004)
        _ = WindowAdmissionTestSupport.track(frontmostToken, in: workspaceId, controller: controller)
        let backgroundRef = WindowAdmissionTestSupport.track(
            backgroundToken,
            in: workspaceId,
            controller: controller
        )
        XCTAssertTrue(
            controller.workspaceManager.confirmManagedFocus(
                frontmostToken,
                in: workspaceId,
                activateWorkspaceOnMonitor: false
            )
        )
        var requestedPIDs: [pid_t] = []
        controller.factResolver.factProvider = { pid in
            requestedPIDs.append(pid)
            return nil
        }
        controller.axEventHandler.frontmostApplicationPIDProvider = { frontmostToken.pid }
        controller.hasStartedServices = true

        _ = controller.axEventHandler.handleAppActivation(
            pid: frontmostToken.pid,
            source: .workspaceDidActivateApplication
        )
        XCTAssertFalse(
            controller.axEventHandler.handleAppActivation(
                pid: backgroundToken.pid,
                source: .focusedWindowChanged
            )
        )

        XCTAssertEqual(requestedPIDs, [frontmostToken.pid])
        XCTAssertEqual(controller.workspaceManager.selectedManagedToken, frontmostToken)
        XCTAssertFalse(controller.workspaceManager.nativeFocusOwner.isExternal)

        controller.axEventHandler.noteMouseFocusIntent(token: backgroundToken)
        _ = controller.axEventHandler.handleAppActivation(
            pid: backgroundToken.pid,
            source: .focusedWindowChanged
        )
        XCTAssertEqual(requestedPIDs, [frontmostToken.pid, backgroundToken.pid])
        controller.axEventHandler.handleActivationFactsResolved(
            ActivationFacts(
                pid: backgroundToken.pid,
                source: .focusedWindowChanged,
                origin: .external,
                observationGeneration: 2,
                requestedAtSeq: 0,
                focusedWindow: FocusedWindowFact(
                    axRef: backgroundRef,
                    isFullscreen: false,
                    isSystemModalSurface: false
                )
            )
        )
        XCTAssertEqual(controller.workspaceManager.selectedManagedToken, backgroundToken)
    }

    func testFocusedWindowFactsAreRejectedIfNativeFrontmostEvidenceChangesDuringResolution() throws {
        let controller = WindowAdmissionTestSupport.controller()
        let workspaceId = try XCTUnwrap(
            controller.workspaceManager.workspaceId(for: "1", createIfMissing: true)
        )
        let pid: pid_t = 468_011
        let originalToken = WindowToken(pid: pid, windowId: 468_012)
        let staleToken = WindowToken(pid: pid, windowId: 468_013)
        _ = WindowAdmissionTestSupport.track(originalToken, in: workspaceId, controller: controller)
        let staleRef = WindowAdmissionTestSupport.track(staleToken, in: workspaceId, controller: controller)
        XCTAssertTrue(
            controller.workspaceManager.confirmManagedFocus(
                originalToken,
                in: workspaceId,
                activateWorkspaceOnMonitor: false
            )
        )
        var frontmostPID = pid
        controller.axEventHandler.frontmostApplicationPIDProvider = { frontmostPID }
        controller.factResolver.factProvider = { _ in nil }
        controller.hasStartedServices = true
        _ = controller.axEventHandler.handleAppActivation(
            pid: pid,
            source: .workspaceDidActivateApplication
        )
        _ = controller.axEventHandler.handleAppActivation(
            pid: pid,
            source: .focusedWindowChanged
        )

        frontmostPID = 468_014
        controller.axEventHandler.latestNativeActivationPID = frontmostPID
        controller.axEventHandler.handleActivationFactsResolved(
            ActivationFacts(
                pid: pid,
                source: .focusedWindowChanged,
                origin: .external,
                observationGeneration: 2,
                requestedAtSeq: 0,
                focusedWindow: FocusedWindowFact(
                    axRef: staleRef,
                    isFullscreen: false,
                    isSystemModalSurface: false
                )
            )
        )

        XCTAssertEqual(controller.workspaceManager.selectedManagedToken, originalToken)
    }

    func testBackgroundFocusedWindowChangeRequiresExactManagedFocusRequestAtFactResolution() throws {
        let controller = WindowAdmissionTestSupport.controller()
        let workspaceId = try XCTUnwrap(
            controller.workspaceManager.workspaceId(for: "1", createIfMissing: true)
        )
        let frontmostToken = WindowToken(pid: 468_021, windowId: 468_022)
        let requestedToken = WindowToken(pid: 468_023, windowId: 468_024)
        let staleSiblingToken = WindowToken(pid: requestedToken.pid, windowId: 468_025)
        _ = WindowAdmissionTestSupport.track(frontmostToken, in: workspaceId, controller: controller)
        let requestedRef = WindowAdmissionTestSupport.track(
            requestedToken,
            in: workspaceId,
            controller: controller
        )
        let staleSiblingRef = WindowAdmissionTestSupport.track(
            staleSiblingToken,
            in: workspaceId,
            controller: controller
        )
        XCTAssertTrue(
            controller.workspaceManager.confirmManagedFocus(
                frontmostToken,
                in: workspaceId,
                activateWorkspaceOnMonitor: false
            )
        )
        controller.axEventHandler.frontmostApplicationPIDProvider = { frontmostToken.pid }
        var requestedPIDs: [pid_t] = []
        controller.factResolver.factProvider = { pid in
            requestedPIDs.append(pid)
            return nil
        }
        controller.hasStartedServices = true
        _ = controller.axEventHandler.handleAppActivation(
            pid: frontmostToken.pid,
            source: .workspaceDidActivateApplication
        )
        let request = controller.intentLedger.beginManagedRequest(
            token: requestedToken,
            workspaceId: workspaceId
        )
        XCTAssertTrue(
            controller.workspaceManager.beginManagedFocusRequest(
                requestedToken,
                in: workspaceId,
                requestId: request.requestId
            )
        )

        _ = controller.axEventHandler.handleAppActivation(
            pid: requestedToken.pid,
            source: .focusedWindowChanged
        )
        XCTAssertEqual(requestedPIDs, [frontmostToken.pid, requestedToken.pid])
        controller.axEventHandler.handleActivationFactsResolved(
            ActivationFacts(
                pid: requestedToken.pid,
                source: .focusedWindowChanged,
                origin: .external,
                observationGeneration: 2,
                requestedAtSeq: 0,
                focusedWindow: FocusedWindowFact(
                    axRef: staleSiblingRef,
                    isFullscreen: false,
                    isSystemModalSurface: false
                )
            )
        )

        XCTAssertEqual(controller.workspaceManager.selectedManagedToken, frontmostToken)
        XCTAssertEqual(controller.intentLedger.activeManagedRequest?.requestId, request.requestId)
        XCTAssertEqual(controller.workspaceManager.pendingFocusedToken, requestedToken)

        _ = controller.axEventHandler.handleAppActivation(
            pid: requestedToken.pid,
            source: .focusedWindowChanged
        )
        XCTAssertEqual(requestedPIDs, [frontmostToken.pid, requestedToken.pid, requestedToken.pid])
        controller.axEventHandler.handleActivationFactsResolved(
            ActivationFacts(
                pid: requestedToken.pid,
                source: .focusedWindowChanged,
                origin: .external,
                observationGeneration: 3,
                requestedAtSeq: 0,
                focusedWindow: FocusedWindowFact(
                    axRef: requestedRef,
                    isFullscreen: false,
                    isSystemModalSurface: false
                )
            )
        )

        XCTAssertEqual(controller.workspaceManager.selectedManagedToken, requestedToken)
        XCTAssertNil(controller.intentLedger.activeManagedRequest)
        XCTAssertNil(controller.workspaceManager.pendingFocusedToken)
    }

    private typealias ParentContinuityFixture = (
        controller: WMController,
        workspaceId: WorkspaceDescriptor.ID,
        parent: WindowToken,
        child: WindowToken,
        frame: CGRect
    )


}
