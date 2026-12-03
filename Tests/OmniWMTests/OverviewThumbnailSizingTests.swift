// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

final class OverviewThumbnailSizingTests: XCTestCase {
    func testVisibleCardsShareOneCaptureAtLargestDisplaySize() {
        let handle = WindowHandle(id: WindowToken(pid: 1, windowId: 1))
        let first = projection(handle: handle, frame: CGRect(x: 20, y: 20, width: 100.25, height: 80.25), scale: 1)
        let second = projection(handle: handle, frame: CGRect(x: 20, y: 20, width: 100.25, height: 80.25), scale: 2)

        let requests = OverviewThumbnailSizing.captureRequests(projections: [first, second])

        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(requests.first?.handle, handle)
        // 100.25 × 80.25 points at 2× is 201 × 161 pixels, rounded up to the 64-pixel step.
        XCTAssertEqual(requests.first?.pixelWidth, 256)
        XCTAssertEqual(requests.first?.pixelHeight, 192)
    }

    func testScrollingStartsOnlyCardsIntersectingTheViewport() {
        let handle = WindowHandle(id: WindowToken(pid: 1, windowId: 1))
        let hidden = projection(handle: handle, frame: CGRect(x: 20, y: -300, width: 100, height: 80))
        var scrolledLayout = hidden.layout
        scrolledLayout.scrollOffset = -350
        let scrolled = OverviewPreviewProjection(
            layout: scrolledLayout,
            viewportFrame: hidden.viewportFrame,
            backingScaleFactor: 1
        )

        XCTAssertTrue(OverviewThumbnailSizing.captureRequests(projections: [hidden]).isEmpty)
        XCTAssertEqual(OverviewThumbnailSizing.captureRequests(projections: [scrolled]).first?.handle, handle)
    }

    func testCaptureSizeUsesSettledCardGeometryDuringAnimation() {
        let handle = WindowHandle(id: WindowToken(pid: 1, windowId: 1))
        let projection = projection(handle: handle, frame: CGRect(x: 20, y: 20, width: 100, height: 80))

        let requests = OverviewThumbnailSizing.captureRequests(projections: [projection])

        XCTAssertEqual(requests.first?.pixelWidth, 128)
        XCTAssertEqual(requests.first?.pixelHeight, 128)
        XCTAssertEqual(projection.layout.window(for: handle)?.originalFrame.width, 1200)
    }

    func testDuringTheZoomStreamsRunHotAtCardSizeAndTheStillCoversTheFullSize() throws {
        let handle = WindowHandle(id: WindowToken(pid: 1, windowId: 1))
        let resting = projection(handle: handle, frame: CGRect(x: 20, y: 20, width: 100, height: 80), scale: 2)
        var zooming = resting
        zooming.transitioning = true

        let request = OverviewThumbnailSizing.captureRequests(projections: [zooming]).first
        let window = try XCTUnwrap(zooming.layout.window(for: handle))

        XCTAssertEqual(request?.pixelWidth, 256)
        XCTAssertEqual(request?.pixelHeight, 192)
        XCTAssertEqual(request?.framesPerSecond, 60)
        // The window starts on screen at 1200 × 900 points, so its still is taken at that size.
        XCTAssertEqual(
            OverviewThumbnailSizing.drawnSize(for: window, viewportFrame: zooming.viewportFrame, transitioning: true),
            CGSize(width: 1_200, height: 900)
        )
        var parked = window
        parked.restFrame = CGRect(x: 2_000, y: 0, width: 1_200, height: 900)
        XCTAssertEqual(
            OverviewThumbnailSizing.drawnSize(for: parked, viewportFrame: zooming.viewportFrame, transitioning: true),
            CGSize(width: 200, height: 160)
        )
        XCTAssertEqual(OverviewThumbnailSizing.captureRequests(projections: [resting]).first?.framesPerSecond, 20)
    }

    func testTheHoveredWindowRunsHotAtRest() {
        let handle = WindowHandle(id: WindowToken(pid: 1, windowId: 1))
        var hovered = projection(handle: handle, frame: CGRect(x: 20, y: 20, width: 100, height: 80), scale: 2)
        hovered.hotHandles = [handle]
        hovered.refreshRate = 120

        let request = OverviewThumbnailSizing.captureRequests(projections: [hovered]).first

        XCTAssertEqual(request?.framesPerSecond, 120)
        XCTAssertEqual(request?.pixelWidth, 256)
    }

    private func projection(handle: WindowHandle, frame: CGRect, scale: CGFloat = 1) -> OverviewPreviewProjection {
        let workspaceId = UUID()
        let window = OverviewWindowItem(
            handle: handle,
            windowId: handle.windowId,
            workspaceId: workspaceId,
            title: "Window",
            appName: "App",
            appIcon: nil,
            originalFrame: CGRect(x: 0, y: 0, width: 1200, height: 900),
            overviewFrame: frame,
            matchesSearch: true
        )
        var layout = OverviewLayout()
        layout.replaceWorkspaceSections([OverviewWorkspaceSection(
            workspaceId: workspaceId,
            name: "Workspace",
            windows: [window],
            sectionFrame: frame,
            labelFrame: .zero,
            gridFrame: frame,
            isActive: true
        )])
        return OverviewPreviewProjection(
            layout: layout,
            viewportFrame: CGRect(x: 0, y: 0, width: 800, height: 600),
            backingScaleFactor: scale
        )
    }
}
