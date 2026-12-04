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
        // A resting card is captured at one pixel per point even on a 2× display: 101 × 81, rounded up to the step on
        // the side that needs more, in the window's own shape (1200 × 900).
        XCTAssertEqual(requests.first?.pixelWidth, 171)
        XCTAssertEqual(requests.first?.pixelHeight, 128)
        XCTAssertEqual(requests.first?.framesPerSecond, OverviewCapturePolicy.restingFramesPerSecond)
        // Under the pointer (or selected, or dragged) the same card gets full card resolution at the display's rate.
        var hot = second
        hot.hotHandles = [handle]
        hot.refreshRate = 120
        let sharp = OverviewThumbnailSizing.captureRequests(projections: [hot]).first
        // 100.25 × 80.25 points at 2× is 201 × 161 pixels, rounded up to the 64-pixel step.
        XCTAssertEqual(sharp?.pixelWidth, 256)
        XCTAssertEqual(sharp?.pixelHeight, 192)
        XCTAssertEqual(sharp?.framesPerSecond, 120)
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

        XCTAssertEqual(requests.first?.pixelWidth, 171)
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
        XCTAssertEqual(OverviewThumbnailSizing.captureRequests(projections: [resting]).first?.framesPerSecond, 10)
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

    func testStreamsStartSelectedThenHotThenLargestFirst() {
        let handles = (1 ... 5).map { WindowHandle(id: WindowToken(pid: 1, windowId: $0)) }
        let requests = [
            OverviewPreviewRequest(handle: handles[0], pixelWidth: 128, pixelHeight: 128, framesPerSecond: 20),
            OverviewPreviewRequest(handle: handles[1], pixelWidth: 512, pixelHeight: 256, framesPerSecond: 20),
            OverviewPreviewRequest(handle: handles[2], pixelWidth: 128, pixelHeight: 128, framesPerSecond: 120),
            OverviewPreviewRequest(handle: handles[3], pixelWidth: 64, pixelHeight: 64, framesPerSecond: 20),
            OverviewPreviewRequest(handle: handles[4], pixelWidth: 128, pixelHeight: 128, framesPerSecond: 20)
        ]

        let order = OverviewThumbnailSizing.startOrder(requests, selectedHandle: handles[3]).map(\.handle)

        XCTAssertEqual(order, [handles[3], handles[2], handles[1], handles[0], handles[4]])
        XCTAssertEqual(
            OverviewThumbnailSizing.startOrder(requests, selectedHandle: nil).map(\.handle),
            [handles[2], handles[1], handles[0], handles[4], handles[3]]
        )
    }

    func testCollectRequestsQueuesInStartOrder() {
        let handles = (1 ... 3).map { WindowHandle(id: WindowToken(pid: 1, windowId: $0)) }
        let visible = [
            OverviewPreviewRequest(handle: handles[0], pixelWidth: 64, pixelHeight: 64),
            OverviewPreviewRequest(handle: handles[1], pixelWidth: 256, pixelHeight: 256),
            OverviewPreviewRequest(handle: handles[2], pixelWidth: 128, pixelHeight: 128)
        ]
        var order: [ObjectIdentifier] = []
        _ = OverviewThumbnailSizing.collectRequests(
            represented: Set(handles), visible: visible, selectedHandle: handles[2], sourceOrder: &order
        )
        XCTAssertEqual(order, [handles[2], handles[1], handles[0]].map(ObjectIdentifier.init))
    }

    func testTheZoomBackGrowsOnlyLandingWindowsToTheirFullSize() throws {
        let landing = WindowHandle(id: WindowToken(pid: 1, windowId: 1))
        let parked = WindowHandle(id: WindowToken(pid: 1, windowId: 2))
        var closing = projection(handle: landing, frame: CGRect(x: 20, y: 20, width: 100, height: 80), scale: 2)
        closing.refreshRate = 120
        var layout = closing.layout
        var sections = layout.workspaceSections
        var away = try XCTUnwrap(sections.first?.windows.first)
        away = OverviewWindowItem(
            handle: parked, windowId: parked.windowId, workspaceId: away.workspaceId, title: "Parked", appName: "App",
            appIcon: nil, originalFrame: CGRect(x: 2_000, y: 0, width: 600, height: 600),
            overviewFrame: CGRect(x: 140, y: 20, width: 50, height: 50), matchesSearch: true
        )
        sections[0].windows.append(away)
        layout.replaceWorkspaceSections(sections)
        closing = OverviewPreviewProjection(
            layout: layout, viewportFrame: closing.viewportFrame, backingScaleFactor: 2, refreshRate: 120
        )

        let requests = OverviewThumbnailSizing.closeRequests(projections: [closing])

        XCTAssertEqual(requests.map(\.handle), [landing])
        // The window lands at 1200 × 900 points on a 2× display.
        XCTAssertEqual(requests.first?.pixelWidth, 2_400)
        XCTAssertEqual(requests.first?.pixelHeight, 1_800)
        XCTAssertEqual(requests.first?.framesPerSecond, 120)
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
