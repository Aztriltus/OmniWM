// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import CoreVideo
import IOSurface

final class OverviewPreviewFrame: @unchecked Sendable {
    private let pixelBuffer: CVPixelBuffer
    let surface: IOSurface
    let contentsRect: CGRect
    /// A window's rectangle of the shared display picture. It is pixel-identical to the window on screen, so it
    /// replaces nothing with a fade.
    let isDisplayCrop: Bool

    /// A window's rectangle of a display picture: the same surface, no copy.
    init(cropping picture: OverviewPreviewFrame, to contentsRect: CGRect) {
        pixelBuffer = picture.pixelBuffer
        surface = picture.surface
        self.contentsRect = contentsRect
        isDisplayCrop = true
        surface.incrementUseCount()
    }

    init?(pixelBuffer: CVPixelBuffer, contentRect: CGRect? = nil, scaleFactor: CGFloat = 1) {
        isDisplayCrop = false
        guard let surface = CVPixelBufferGetIOSurface(pixelBuffer)?.takeUnretainedValue() else { return nil }
        let width = CGFloat(CVPixelBufferGetWidth(pixelBuffer))
        let height = CGFloat(CVPixelBufferGetHeight(pixelBuffer))
        guard width > 0, height > 0, scaleFactor.isFinite, scaleFactor > 0 else { return nil }
        guard let rect = Self.contentsRect(
            contentRect: contentRect, scaleFactor: scaleFactor, pixelWidth: width, pixelHeight: height
        ) else { return nil }
        contentsRect = rect
        self.surface = surface
        self.pixelBuffer = pixelBuffer
        self.surface.incrementUseCount()
    }

    deinit {
        surface.decrementUseCount()
    }
}

extension OverviewPreviewFrame {
    /// The part of a captured buffer that holds the window, as a layer's `contentsRect`. ScreenCaptureKit reports it
    /// (`contentRect`, in points from the buffer's top-left, times `scaleFactor` for pixels); the unit space of
    /// `contentsRect` on macOS has its origin at the bottom of the picture, so the rows are flipped, as for the display
    /// crop (`OverviewDisplayCrop.contentsRect`). Unflipped, a picture letterboxed at the top showed the bottom rows:
    /// an empty strip under the window and the window shifted up. Nil when nothing of the buffer is content.
    static func contentsRect(
        contentRect: CGRect?,
        scaleFactor: CGFloat,
        pixelWidth width: CGFloat,
        pixelHeight height: CGFloat
    ) -> CGRect? {
        let full = CGRect(x: 0, y: 0, width: 1, height: 1)
        guard let contentRect else { return full }
        guard width > 0, height > 0, scaleFactor.isFinite, scaleFactor > 0 else { return nil }
        let pixels = CGRect(
            x: contentRect.minX * scaleFactor,
            y: contentRect.minY * scaleFactor,
            width: contentRect.width * scaleFactor,
            height: contentRect.height * scaleFactor
        )
        let unit = CGRect(
            x: pixels.minX / width,
            y: (height - pixels.maxY) / height,
            width: pixels.width / width,
            height: pixels.height / height
        ).intersection(full)
        guard !unit.isNull, !unit.isEmpty else { return nil }
        // Within a pixel of the whole buffer: the whole buffer, so rounding never leaves a sliver.
        if unit.width * width >= width - 1, unit.height * height >= height - 1 { return full }
        return unit
    }

    /// Pixels of picture actually shown: a display crop counts only its window's rectangle, not the whole surface.
    var contentPixelCount: CGFloat {
        CGFloat(surface.width) * contentsRect.width * CGFloat(surface.height) * contentsRect.height
    }

    func covers(_ request: OverviewPreviewRequest) -> Bool {
        CGFloat(surface.width) * contentsRect.width + 1 >= CGFloat(request.pixelWidth)
            && CGFloat(surface.height) * contentsRect.height + 1 >= CGFloat(request.pixelHeight)
    }
}
