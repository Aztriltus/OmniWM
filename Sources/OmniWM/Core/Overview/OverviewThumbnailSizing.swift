// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

struct OverviewPreviewRequest: Equatable {
    let handle: WindowHandle
    let token: WindowToken
    let pixelWidth: Int
    let pixelHeight: Int
    let framesPerSecond: Int

    init(handle: WindowHandle, pixelWidth: Int, pixelHeight: Int, framesPerSecond: Int = 20) {
        self.handle = handle
        token = handle.token
        self.pixelWidth = max(1, pixelWidth)
        self.pixelHeight = max(1, pixelHeight)
        self.framesPerSecond = max(1, framesPerSecond)
    }

    var pixelSize: OverviewCapturePolicy.PixelSize {
        OverviewCapturePolicy.PixelSize(width: pixelWidth, height: pixelHeight)
    }

    func merged(with other: OverviewPreviewRequest) -> OverviewPreviewRequest {
        OverviewPreviewRequest(
            handle: handle,
            pixelWidth: max(pixelWidth, other.pixelWidth),
            pixelHeight: max(pixelHeight, other.pixelHeight),
            framesPerSecond: max(framesPerSecond, other.framesPerSecond)
        )
    }
}

struct OverviewPreviewProjection {
    let layout: OverviewLayout
    let viewportFrame: CGRect
    let backingScaleFactor: CGFloat
    var refreshRate = 60
    /// The open or close zoom is running: every picture is hot.
    var transitioning = false
    var hotHandles: Set<WindowHandle> = []
    var underMemoryPressure = false
}

enum OverviewThumbnailSizing {
    static func captureRequests(projections: [OverviewPreviewProjection]) -> [OverviewPreviewRequest] {
        var requests: [OverviewPreviewRequest] = []
        var positions: [WindowHandle: Int] = [:]

        for projection in projections {
            let visibleContent = OverviewRenderGeometry.visibleContentRect(
                bounds: projection.viewportFrame,
                scrollOffset: projection.layout.scrollOffset
            )
            let scale = max(projection.backingScaleFactor, 1)
            for section in projection.layout.workspaceSections {
                for window in section.windows {
                    guard window.isDisplayed,
                          window.overviewFrame.size.hasFinitePositiveDimensions(),
                          section.clipFrame(for: window).isEmpty || section.clipFrame(for: window)
                              .intersects(window.overviewFrame),
                          OverviewRenderGeometry.shouldRender(
                              frame: window.overviewFrame,
                              visibleContentRect: visibleContent
                          )
                    else { continue }
                    let request = request(for: window, in: projection, scale: scale)
                    if let position = positions[window.handle] {
                        requests[position] = requests[position].merged(with: request)
                    } else {
                        positions[window.handle] = requests.count
                        requests.append(request)
                    }
                }
            }
        }
        return requests
    }

    /// The drawn size the picture must serve: its resting card, or during the zoom the window's own size when the zoom
    /// starts from it on screen.
    static func drawnSize(for window: OverviewWindowItem, viewportFrame: CGRect, transitioning: Bool) -> CGSize {
        let rest = window.overviewFrame.size
        guard transitioning, window.originalFrame.size.hasFinitePositiveDimensions() else { return rest }
        let start = window.restFrame ?? window.originalFrame
        let startsOnScreen = start.intersects(viewportFrame)
        let largest = startsOnScreen ? start.size : CGSize(width: rest.width * 2, height: rest.height * 2)
        return CGSize(width: max(rest.width, largest.width), height: max(rest.height, largest.height))
    }

    private static func request(
        for window: OverviewWindowItem,
        in projection: OverviewPreviewProjection,
        scale: CGFloat
    ) -> OverviewPreviewRequest {
        // Streams run at the card's resting size; during the zoom the full-size stills carry the large end, so no
        // stream is ever started or grown to full size for a quarter of a second.
        let drawn = window.overviewFrame.size
        let windowSize = window.originalFrame.size.hasFinitePositiveDimensions()
            ? window.originalFrame.size
            : drawn
        let pixels = OverviewCapturePolicy.requestedPixels(drawnSize: drawn, backingScale: scale, windowSize: windowSize)
        let heat: OverviewCapturePolicy.Heat = projection.transitioning
            || projection.hotHandles.contains(window.handle) ? .hot : .resting
        return OverviewPreviewRequest(
            handle: window.handle,
            pixelWidth: pixels.width,
            pixelHeight: pixels.height,
            framesPerSecond: OverviewCapturePolicy.framesPerSecond(
                heat: heat,
                displayRefreshRate: projection.refreshRate,
                underMemoryPressure: projection.underMemoryPressure
            )
        )
    }

    static func collectRequests(
        represented: Set<WindowHandle>,
        visible: [OverviewPreviewRequest],
        selectedHandle: WindowHandle?,
        sourceOrder: inout [ObjectIdentifier]
    ) -> [ObjectIdentifier: OverviewPreviewRequest] {
        var requests: [ObjectIdentifier: OverviewPreviewRequest] = [:]
        sourceOrder.removeAll(keepingCapacity: true)
        for index in visible.indices {
            let request = visible[index]
            guard represented.contains(request.handle), request.token == request.handle.token else { continue }
            let key = ObjectIdentifier(request.handle)
            if let previous = requests[key] {
                requests[key] = previous.merged(with: request)
            } else {
                requests[key] = request
                sourceOrder.append(key)
            }
        }
        if let selectedHandle,
           let index = sourceOrder.firstIndex(of: ObjectIdentifier(selectedHandle)), index != 0
        {
            sourceOrder.insert(sourceOrder.remove(at: index), at: 0)
        }
        return requests
    }
}
