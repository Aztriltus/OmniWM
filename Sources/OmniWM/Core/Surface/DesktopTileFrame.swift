// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import QuartzCore

/// One frame panel per display, created and removed as the displays that show a desktop tile come and go.
@MainActor
final class DesktopTileFrameManager {
    private var panels: [Monitor.ID: DesktopTileFramePanel] = [:]

    isolated deinit {
        for panel in panels.values { panel.destroy() }
    }

    func apply(_ frames: [DesiredDesktopTileFrame]) {
        var stale = Set(panels.keys)
        for frame in frames {
            stale.remove(frame.monitorId)
            if let panel = panels[frame.monitorId] {
                panel.apply(frame)
            } else if frame.isVisible {
                let panel = DesktopTileFramePanel(monitorId: frame.monitorId)
                panels[frame.monitorId] = panel
                panel.apply(frame)
            }
        }
        for key in stale {
            panels.removeValue(forKey: key)?.destroy()
        }
    }

    func removeAll() {
        for panel in panels.values { panel.destroy() }
        panels.removeAll()
    }
}

/// A click-through panel that draws only the tile's frame: two rounded lines and a transparent inside. It sits just
/// above the desktop icons and below every app window, so the wallpaper and the icons show through and no window
/// is ever covered by it.
@MainActor
final class DesktopTileFramePanel: NSPanel {
    /// Above the desktop icons, below the level every ordinary window uses.
    static let windowLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)

    private let surfaceId: String
    private let lineLayer = CAShapeLayer()
    private let outerLineLayer = CAShapeLayer()
    private var applied: DesiredDesktopTileFrame?
    private var style: DesktopTileFrameStyle?
    private var accessibilityObserver: NSObjectProtocol?

    init(monitorId: Monitor.ID) {
        surfaceId = "desktop-tile-frame-\(monitorId.displayId)"
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = false
        isOpaque = false
        backgroundColor = .clear
        level = Self.windowLevel
        ignoresMouseEvents = true
        hasShadow = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        isReleasedWhenClosed = false
        animationBehavior = .none

        let root = NSView(frame: .zero)
        root.wantsLayer = true
        root.setAccessibilityElement(false)
        for layer in [outerLineLayer, lineLayer] {
            layer.fillColor = nil
            layer.lineWidth = DesktopTileFrameGeometry.borderWidth
            root.layer?.addSublayer(layer)
        }
        contentView = root
        refreshStyle()
        accessibilityObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshStyle() }
        }

        if windowNumber > 0 {
            SkyLight.shared.excludeFromScreencaptureWindowSelection(UInt32(windowNumber))
        }
        SurfaceCoordinator.shared.register(
            window: self,
            id: surfaceId,
            policy: SurfacePolicy(
                kind: .desktopTileFrame,
                hitTestPolicy: .passthrough,
                capturePolicy: .excluded,
                suppressesManagedFocusRecovery: false
            )
        )
    }

    override var canBecomeKey: Bool {
        false
    }

    override var canBecomeMain: Bool {
        false
    }

    override func isAccessibilityElement() -> Bool {
        false
    }

    func apply(_ desired: DesiredDesktopTileFrame) {
        guard desired != applied || (desired.isVisible && !isVisible) else { return }
        applied = desired
        let panelRect = DesktopTileFrameGeometry.panelRect(frame: desired.frame)
        let shown = panelRect.intersection(desired.displayFrame)
        guard desired.isVisible, !shown.isNull, shown.width > 0, shown.height > 0 else {
            if isVisible { orderOut(nil) }
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if frame != shown { setFrame(shown, display: false) }
        contentView?.frame = CGRect(origin: .zero, size: shown.size)
        // The lines are drawn for the whole frame, so a frame that runs past the display is clipped by the panel.
        let local = desired.frame.offsetBy(dx: -shown.minX, dy: -shown.minY)
        let radius = DesktopTileFrameGeometry.cornerRadius
        let half = DesktopTileFrameGeometry.borderWidth / 2
        lineLayer.path = Self.path(local.insetBy(dx: half, dy: half), radius: radius - half)
        outerLineLayer.path = Self.path(
            local.insetBy(dx: -half, dy: -half), radius: radius + half
        )
        CATransaction.commit()
        if !isVisible { orderFrontRegardless() }
    }

    private static func path(_ rect: CGRect, radius: CGFloat) -> CGPath {
        let radius = max(0, min(radius, min(rect.width, rect.height) / 2))
        return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    private func refreshStyle() {
        let workspace = NSWorkspace.shared
        let resolved = DesktopTileFrameStyle.resolved(
            reduceTransparency: workspace.accessibilityDisplayShouldReduceTransparency,
            increaseContrast: workspace.accessibilityDisplayShouldIncreaseContrast
        )
        guard resolved != style else { return }
        style = resolved
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        lineLayer.strokeColor = CGColor(gray: 1, alpha: resolved.lineOpacity)
        outerLineLayer.strokeColor = CGColor(gray: 0, alpha: resolved.outerLineOpacity)
        CATransaction.commit()
    }

    func destroy() {
        if let accessibilityObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(accessibilityObserver)
        }
        accessibilityObserver = nil
        applied = nil
        SurfaceCoordinator.shared.unregister(id: surfaceId)
        orderOut(nil)
        close()
    }
}
