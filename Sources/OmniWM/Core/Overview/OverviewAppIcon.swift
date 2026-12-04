// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

/// The large app icon on a card, drawn once per app at 256 pixels and kept.
///
/// `NSRunningApplication.icon` is a 32-point image; asking it for a `CGImage` with no size hands back its smallest
/// representation, which the card then blows up to as much as 128 points. Drawing the app bundle's icon into a
/// 256-pixel bitmap makes NSImage choose its 256-pixel representation (or the closest larger one), enough for a
/// 128-point icon at 2x. One picture per bundle id, built on first use and kept for the life of the app.
@MainActor
enum OverviewAppIcon {
    static let pixelSide = 256
    private static let capacity = 128
    private static var keyByPID: [pid_t: String] = [:]
    private static var imageByKey: [String: CGImage] = [:]

    /// The icon for the app with `pid`, falling back to `icon` when the app cannot be looked up.
    static func image(pid: pid_t, icon: NSImage?) -> CGImage? {
        let key: String
        if let known = keyByPID[pid] {
            key = known
        } else {
            let app = NSRunningApplication(processIdentifier: pid)
            key = app?.bundleIdentifier ?? app?.bundleURL?.path ?? "pid:\(pid)"
            if keyByPID.count >= capacity { keyByPID.removeAll(keepingCapacity: true) }
            keyByPID[pid] = key
        }
        if let cached = imageByKey[key] { return cached }
        let app = NSRunningApplication(processIdentifier: pid)
        let source = app?.bundleURL.map { NSWorkspace.shared.icon(forFile: $0.path) } ?? app?.icon ?? icon
        guard let source, let image = render(source, side: pixelSide) else { return nil }
        if imageByKey.count >= capacity { imageByKey.removeAll(keepingCapacity: true) }
        imageByKey[key] = image
        return image
    }

    private static func render(_ image: NSImage, side: Int) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil,
                  width: side,
                  height: side,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
              )
        else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        image.draw(
            in: CGRect(x: 0, y: 0, width: side, height: side),
            from: .zero,
            operation: .copy,
            fraction: 1
        )
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }
}
