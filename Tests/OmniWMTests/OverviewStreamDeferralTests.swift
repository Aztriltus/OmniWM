// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// Streams wait for the zoom, and a display crop competes with other pictures by the pixels it shows.
final class OverviewStreamDeferralTests: XCTestCase {
    @MainActor
    func testNoStreamStartsWhileTheZoomRunsAndTheSelectedOneStartsFirstAfter() async throws {
        let driver = OverviewPreviewTestDriver()
        let capture = driver.makeCapture()
        defer {
            capture.clear()
            driver.finish()
        }
        var started = 0
        capture.onStreamStarted = { started += 1 }
        let handles = (1 ... 3).map { WindowHandle(id: WindowToken(pid: 123, windowId: $0)) }
        let requests = handles.map { OverviewPreviewRequest(handle: $0, pixelWidth: 80, pixelHeight: 60) }

        capture.startsDeferred = true
        capture.reconcile(represented: Set(handles), visible: requests, prioritizing: handles[2])
        await Task.yield()
        XCTAssertEqual(started, 0)
        XCTAssertTrue(driver.streams.isEmpty)
        XCTAssertFalse(capture.hasRunningSource(for: handles[0]))

        capture.startsDeferred = false
        capture.reconcile(represented: Set(handles), visible: requests, prioritizing: handles[2])
        XCTAssertEqual(started, 3)
        try await driver.waitForStarts(3)
        XCTAssertEqual(driver.streams.first?.request.handle, handles[2])
        XCTAssertFalse(capture.hasRunningSource(for: handles[2]), "Starting is not running yet")
    }

    @MainActor
    func testAWindowsOwnStillReplacesACropThatShowsFewerPixelsOfASharedSurface() throws {
        let driver = OverviewPreviewTestDriver()
        let capture = driver.makeCapture(hasCaptureAccess: { false })
        defer {
            capture.clear()
            driver.finish()
        }
        let handle = WindowHandle(id: WindowToken(pid: 123, windowId: 1))
        capture.reconcile(represented: [handle], visible: [])
        let picture = try makeOverviewPreviewFrame(width: 1_000, height: 1_000)
        let crop = OverviewPreviewFrame(cropping: picture, to: CGRect(x: 0, y: 0, width: 0.1, height: 0.1))
        capture.offerStill(crop, for: handle)
        XCTAssertTrue(capture.preview(for: handle) === crop)

        let still = try makeOverviewPreviewFrame(width: 200, height: 200)
        capture.offerStill(still, for: handle)
        XCTAssertTrue(capture.preview(for: handle) === still)

        let smaller = try makeOverviewPreviewFrame(width: 150, height: 150)
        capture.offerStill(smaller, for: handle)
        XCTAssertTrue(capture.preview(for: handle) === still)

        capture.dropPreview(for: handle)
        XCTAssertNil(capture.previewCache[handle])
    }
}
