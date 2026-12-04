// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import ApplicationServices
@testable import OmniWM
import XCTest

@MainActor
final class OverviewDragCaptureIntegrationTests: XCTestCase {
    func testReopenSeedsCardsFromPreviousSessionFramesUntilLiveFramesArrive() async throws {
        let fixture = try makeFixture()
        defer { fixture.overview.dismiss(animated: false) }
        fixture.overview.open()
        try await fixture.driver.waitForStarts(1)
        fixture.driver.completeAllStarts()
        let handle = try XCTUnwrap(fixture.overview.selectedWindowHandle)
        let previous = try makeOverviewPreviewFrame()
        try await publish(previous, in: fixture)
        fixture.overview.dismiss(animated: false)
        try await fixture.driver.waitForStops(1)
        XCTAssertTrue(fixture.capture.preview(for: handle) === previous)

        fixture.overview.open()

        let card = try XCTUnwrap(overviewCard(for: handle, in: fixture))
        XCTAssertTrue(card.preview === previous, "Reopened card must show the previous frame before any stream starts")
        try await fixture.driver.waitForStarts(2)
        fixture.driver.completeAllStarts()
        let live = try makeOverviewPreviewFrame()
        let published = expectation(description: "live frame reached the card")
        let onPreview = fixture.capture.onPreview
        fixture.capture.onPreview = { handle, preview in
            onPreview(handle, preview)
            if preview === live { published.fulfill() }
        }
        fixture.driver.streams[1].output.offer(live)
        guard await XCTWaiter.fulfillment(of: [published], timeout: failureBound) == .completed else {
            XCTFail("Expected preview publication")
            throw OverviewPreviewTestWaitError.publication
        }
        XCTAssertTrue(card.preview === live)
        fixture.driver.streams[0].output.offer(try makeOverviewPreviewFrame())
        XCTAssertNil(fixture.driver.streams[0].output.take())
        XCTAssertTrue(card.preview === live)
    }

    private func overviewCard(for handle: WindowHandle, in fixture: Fixture) -> OverviewWindowLayer? {
        fixture.registry.visibleWindows(kind: .overview)
            .compactMap { ($0 as? OverviewWindow)?.contentView?.subviews.compactMap { $0 as? OverviewView }.first }
            .compactMap { $0.layerRenderer.windowLayers[handle] }
            .first
    }

    private func publish(_ frame: OverviewPreviewFrame, in fixture: Fixture) async throws {
        let published = expectation(description: "Shared source frame reached its consumers")
        let previous = fixture.capture.onPreview
        fixture.capture.onPreview = { handle, preview in
            previous(handle, preview)
            if preview === frame { published.fulfill() }
        }
        defer { fixture.capture.onPreview = previous }
        fixture.driver.streams[0].output.offer(frame)
        guard await XCTWaiter.fulfillment(of: [published], timeout: failureBound) == .completed else {
            XCTFail("Expected preview publication")
            throw OverviewPreviewTestWaitError.publication
        }
    }

    private final class CaptureStarts {
        var count = 0
    }

    private struct Fixture {
        let controller: WMController
        let overview: OverviewController
        let driver: OverviewPreviewTestDriver
        let capture: OverviewThumbnailCapture
        let registry: OwnedWindowRegistry
        let monitorId: Monitor.ID
        let captureStarts: CaptureStarts
    }

    private func makeFixture() throws -> Fixture {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniWMOverviewDragCaptureTests-\(UUID().uuidString)", isDirectory: true)
        let settings = SettingsStore(runtimeState: RuntimeStateStore(directory: directory.appendingPathComponent("state"), deferSaves: false))
        let controller = WMController(
            settings: settings,
            windowFocusOperations: WindowFocusOperations(
                activateApp: { _ in }, focusSpecificWindow: { _, _, _ in }, raiseWindow: { _ in }
            )
        )
        controller.motionPolicy.animationsEnabled = false
        let frame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let monitor = Monitor(
            id: .init(displayId: 91_031), displayId: 91_031, frame: frame, visibleFrame: frame,
            hasNotch: false, name: "Overview drag capture"
        )
        controller.workspaceManager.applyMonitorConfigurationChange([monitor])
        let workspaceId = try XCTUnwrap(controller.workspaceManager.workspaceId(for: "1", createIfMissing: true))
        XCTAssertTrue(controller.workspaceManager.setActiveWorkspace(workspaceId, on: monitor.id))
        _ = controller.workspaceManager.addWindow(
            AXWindowRef(element: AXUIElementCreateApplication(91_131), windowId: 91_231),
            pid: 91_131, windowId: 91_231, to: workspaceId
        )
        let captureStarts = CaptureStarts()
        var environment = OverviewEnvironment()
        environment.windowTitle = { _ in "Shared preview" }
        environment.windowFrame = { _ in CGRect(x: 10, y: 10, width: 600, height: 400) }
        environment.frontmostApplicationPID = { nil }
        environment.willTakeKeyboardFocus = {}
        environment.activateApplication = { _ in }
        environment.addLocalEventMonitor = { _, _ in NSObject() }
        environment.removeEventMonitor = { _ in }
        environment.notificationCenter = NotificationCenter()
        environment.onThumbnailCaptureStarted = { captureStarts.count += 1 }
        let registry = OwnedWindowRegistry(surfaceCoordinator: SurfaceCoordinator())
        let driver = OverviewPreviewTestDriver()
        let capture = driver.makeCapture()
        let overview = OverviewController(
            wmController: controller,
            motionPolicy: controller.motionPolicy,
            environment: environment,
            ownedWindowRegistry: registry,
            previewCapture: capture
        )
        addTeardownBlock { @MainActor in
            overview.dismiss(animated: false)
            capture.clear()
            driver.finish()
        }
        return Fixture(
            controller: controller, overview: overview, driver: driver, capture: capture,
            registry: registry, monitorId: monitor.id, captureStarts: captureStarts
        )
    }
}
