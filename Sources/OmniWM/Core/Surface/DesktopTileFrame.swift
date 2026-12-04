// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import QuartzCore

/// One frame panel per display, created and removed as the displays that show a desktop tile come and go.
@MainActor
final class DesktopTileFrameManager {
    private var panels: [Monitor.ID: DesktopTileFramePanel] = [:]
    /// A press on the tile's empty area of the display's frame: the tile is to be selected.
    var onTileClicked: (@MainActor (Monitor.ID) -> Void)?
    /// A drag on the left or right edge of the display's frame (`DesktopTileFrameEdgeDrag`).
    var onEdgeDrag: (@MainActor (Monitor.ID, DesktopTileFrameEdgeDrag) -> Void)?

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
                panel.onClick = { [weak self] monitorId in self?.onTileClicked?(monitorId) }
                panel.onEdgeDrag = { [weak self] monitorId, drag in self?.onEdgeDrag?(monitorId, drag) }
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

/// A panel that draws only the tile's frame: two rounded lines and a transparent inside. It sits just above the
/// desktop icons and below every app window, so the wallpaper and the icons show through and no window is ever
/// covered by it.
///
/// It catches presses on the tile's empty area, and only those: every app window, the tile's floating windows
/// included, is above it and takes its own presses first. A caught press selects the tile and goes no further, so it
/// never reaches the wallpaper (where macOS would sweep every window aside to show the desktop) or Finder. The panel is
/// non-activating and never key, so the press does not activate this app and the app the user was in stays active;
/// it cannot be moved, so a drag on it moves nothing.
@MainActor
final class DesktopTileFramePanel: NSPanel {
    /// Above the desktop icons, below the level every ordinary window uses.
    static let windowLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)

    private let surfaceId: String
    private let monitorId: Monitor.ID
    private let clickView = DesktopTileFrameClickView(frame: .zero)
    private let lineLayer = CAShapeLayer()
    private let outerLineLayer = CAShapeLayer()
    private var applied: DesiredDesktopTileFrame?
    private var style: DesktopTileFrameStyle?
    private var accessibilityObserver: NSObjectProtocol?
    private var accentObserver: NSObjectProtocol?
    var onClick: (@MainActor (Monitor.ID) -> Void)?
    var onEdgeDrag: (@MainActor (Monitor.ID, DesktopTileFrameEdgeDrag) -> Void)?

    init(monitorId: Monitor.ID) {
        self.monitorId = monitorId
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
        // Set explicitly: a transparent window left at the default lets presses on its clear pixels through.
        ignoresMouseEvents = false
        isMovable = false
        isMovableByWindowBackground = false
        becomesKeyOnlyIfNeeded = true
        hasShadow = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        isReleasedWhenClosed = false
        animationBehavior = .none

        let root = clickView
        root.wantsLayer = true
        root.setAccessibilityElement(false)
        root.onClick = { [weak self] in
            guard let self else { return }
            onClick?(self.monitorId)
        }
        root.onEdgeDrag = { [weak self] drag in
            guard let self else { return }
            onEdgeDrag?(self.monitorId, drag)
        }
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
        accentObserver = NotificationCenter.default.addObserver(
            forName: NSColor.systemColorsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshStyle(force: true) }
        }

        if windowNumber > 0 {
            SkyLight.shared.excludeFromScreencaptureWindowSelection(UInt32(windowNumber))
        }
        // Passthrough for the pointer handling, which hit-tests surfaces by rectangle and not by window order: the
        // tile's floating windows lie inside this rectangle, above the panel, and their presses and drags must stay
        // the windows' own. The window server already gives the panel only the presses nothing above it took.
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
            // A frame that hides (Overview opens, tiling pauses, the tile leaves the display) ends a drag on its edge.
            clickView.endEdgeDrag(cancelled: true)
            if isVisible { orderOut(nil) }
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if frame != shown { setFrame(shown, display: false) }
        contentView?.frame = CGRect(origin: .zero, size: shown.size)
        // The lines are drawn for the whole frame, so a frame that runs past the display is clipped by the panel.
        let local = desired.frame.offsetBy(dx: -shown.minX, dy: -shown.minY)
        clickView.tileFrame = local
        layoutLines()
        CATransaction.commit()
        // A frame shown again after hiding takes its look at once; a frame on screen switches quickly.
        if (style?.lineColor == .accent) != desired.isSelected { refreshStyle(animated: isVisible) }
        if !isVisible { orderFrontRegardless() }
    }

    /// The frame's line lies inside the tile's rectangle, whatever its width; the darker line lies just outside.
    private func layoutLines() {
        let local = clickView.tileFrame
        guard !local.isNull else { return }
        let radius = DesktopTileFrameGeometry.cornerRadius
        let half = (style?.lineWidth ?? DesktopTileFrameGeometry.borderWidth) / 2
        let outerHalf = DesktopTileFrameGeometry.outerLineWidth / 2
        lineLayer.path = Self.path(local.insetBy(dx: half, dy: half), radius: radius - half)
        outerLineLayer.path = Self.path(
            local.insetBy(dx: -outerHalf, dy: -outerHalf), radius: radius + outerHalf
        )
    }

    private static func path(_ rect: CGRect, radius: CGFloat) -> CGPath {
        let radius = max(0, min(radius, min(rect.width, rect.height) / 2))
        return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    private func refreshStyle(animated: Bool = false, force: Bool = false) {
        let workspace = NSWorkspace.shared
        let resolved = DesktopTileFrameStyle.resolved(
            reduceTransparency: workspace.accessibilityDisplayShouldReduceTransparency,
            increaseContrast: workspace.accessibilityDisplayShouldIncreaseContrast,
            isSelected: applied?.isSelected == true
        )
        guard force || resolved != style else { return }
        style = resolved
        let lineColor: CGColor = switch resolved.lineColor {
        case .white: CGColor(gray: 1, alpha: resolved.lineOpacity)
        case .accent: NSColor.controlAccentColor.withAlphaComponent(resolved.lineOpacity).cgColor
        }
        let animates = animated && !workspace.accessibilityDisplayShouldReduceMotion
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if animates {
            let shown = lineLayer.presentation() ?? lineLayer
            Self.animate(lineLayer, key: "strokeColor", from: shown.strokeColor)
            Self.animate(lineLayer, key: "lineWidth", from: shown.lineWidth)
        }
        lineLayer.strokeColor = lineColor
        lineLayer.lineWidth = resolved.lineWidth
        outerLineLayer.strokeColor = CGColor(gray: 0, alpha: resolved.outerLineOpacity)
        layoutLines()
        CATransaction.commit()
    }

    private static func animate(_ layer: CALayer, key: String, from value: Any?) {
        let animation = CABasicAnimation(keyPath: key)
        animation.fromValue = value
        animation.duration = DesktopTileFrameStyle.selectionTransition
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(animation, forKey: key)
    }

    func destroy() {
        if let accessibilityObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(accessibilityObserver)
        }
        accessibilityObserver = nil
        if let accentObserver {
            NotificationCenter.default.removeObserver(accentObserver)
        }
        accentObserver = nil
        clickView.endEdgeDrag(cancelled: true)
        onClick = nil
        onEdgeDrag = nil
        applied = nil
        SurfaceCoordinator.shared.unregister(id: surfaceId)
        orderOut(nil)
        close()
    }
}

/// A drag on an edge of the tile's frame, as the frame panel reports it. Points are in screen coordinates; only the
/// horizontal distance from the press is used.
enum DesktopTileFrameEdgeDrag: Equatable {
    case began(DesktopTileFrameEdge, CGPoint)
    case moved(CGPoint)
    case ended
    /// Escape, or the frame hid while the drag was on.
    case cancelled
}

/// The frame panel's only view. It takes presses on the tile and the gap beside it
/// (`DesktopTileFrameGeometry.hitZone`) and passes nothing on: no menu, no activation. A press inside selects the
/// tile; a press on the left or right edge zone starts a drag that resizes it, shown by the horizontal resize cursor
/// while the pointer is over the zone. The window server gives the panel only presses no window above it took, so a
/// floating window lying over an edge keeps its own presses.
@MainActor
final class DesktopTileFrameClickView: NSView {
    /// The tile's frame in this view's coordinates.
    var tileFrame: CGRect = .null {
        didSet {
            if tileFrame != oldValue { updateEdgeTracking() }
        }
    }

    var onClick: (@MainActor () -> Void)?
    var onEdgeDrag: (@MainActor (DesktopTileFrameEdgeDrag) -> Void)?
    private var edgeTrackingAreas: [NSTrackingArea] = []
    private var isDraggingEdge = false
    private var escapeMonitors: [Any] = []
    private var showsResizeCursor = false

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = superview.map { convert(point, from: $0) } ?? point
        return DesktopTileFrameGeometry.catchesClick(at: local, frame: tileFrame) ? self : nil
    }

    override func acceptsFirstMouse(for _: NSEvent?) -> Bool {
        true
    }

    override var mouseDownCanMoveWindow: Bool {
        false
    }

    override func mouseDown(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        guard let edge = DesktopTileFrameGeometry.hitZone(at: local, frame: tileFrame).edge else {
            onClick?()
            return
        }
        isDraggingEdge = true
        setResizeCursor(true)
        watchEscape()
        onEdgeDrag?(.began(edge, screenPoint(event)))
    }

    override func mouseDragged(with event: NSEvent) {
        guard isDraggingEdge else { return }
        onEdgeDrag?(.moved(screenPoint(event)))
    }

    override func mouseUp(with event: NSEvent) {
        guard isDraggingEdge else { return }
        onEdgeDrag?(.moved(screenPoint(event)))
        endEdgeDrag(cancelled: false)
    }

    override func rightMouseDown(with _: NSEvent) {}

    override func otherMouseDown(with _: NSEvent) {}

    /// Ends a drag on an edge, if one is on: released, or cancelled (Escape, the frame hidden or removed).
    func endEdgeDrag(cancelled: Bool) {
        guard isDraggingEdge else { return }
        isDraggingEdge = false
        stopWatchingEscape()
        if !isPointerOverEdge() { setResizeCursor(false) }
        onEdgeDrag?(cancelled ? .cancelled : .ended)
    }

    // MARK: Cursor

    override func mouseEntered(with _: NSEvent) {
        setResizeCursor(true)
    }

    override func mouseExited(with _: NSEvent) {
        if !isDraggingEdge { setResizeCursor(false) }
    }

    override func cursorUpdate(with _: NSEvent) {
        if showsResizeCursor { NSCursor.resizeLeftRight.set() }
    }

    private func updateEdgeTracking() {
        for area in edgeTrackingAreas { removeTrackingArea(area) }
        edgeTrackingAreas.removeAll()
        guard !tileFrame.isNull, tileFrame.width > 0 else { return }
        let grab = DesktopTileFrameGeometry.edgeGrabWidth
        let panel = DesktopTileFrameGeometry.panelRect(frame: tileFrame)
        for x in [tileFrame.minX, tileFrame.maxX] {
            let zone = CGRect(x: x - grab, y: panel.minY, width: 2 * grab, height: panel.height)
            let area = NSTrackingArea(
                rect: zone,
                options: [.mouseEnteredAndExited, .cursorUpdate, .activeAlways],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
            edgeTrackingAreas.append(area)
        }
    }

    private func isPointerOverEdge() -> Bool {
        guard let window else { return false }
        let local = convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        return DesktopTileFrameGeometry.hitZone(at: local, frame: tileFrame).edge != nil
    }

    private func setResizeCursor(_ shown: Bool) {
        guard shown != showsResizeCursor else { return }
        showsResizeCursor = shown
        if shown {
            NSCursor.resizeLeftRight.push()
        } else {
            NSCursor.pop()
        }
    }

    // MARK: Escape

    /// The panel never becomes key and this app is usually not active, so Escape is watched for globally (and
    /// locally, for when one of this app's windows is key) while the drag lasts.
    private func watchEscape() {
        stopWatchingEscape()
        let isEscape: (NSEvent) -> Bool = { $0.keyCode == 53 }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard isEscape(event) else { return }
            MainActor.assumeIsolated { self?.endEdgeDrag(cancelled: true) }
        }) {
            escapeMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard isEscape(event) else { return event }
            MainActor.assumeIsolated { self?.endEdgeDrag(cancelled: true) }
            return nil
        }) {
            escapeMonitors.append(local)
        }
    }

    private func stopWatchingEscape() {
        for monitor in escapeMonitors { NSEvent.removeMonitor(monitor) }
        escapeMonitors.removeAll()
    }

    private func screenPoint(_ event: NSEvent) -> CGPoint {
        window?.convertPoint(toScreen: event.locationInWindow) ?? event.locationInWindow
    }
}
