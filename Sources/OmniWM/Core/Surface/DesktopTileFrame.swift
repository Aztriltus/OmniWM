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
    /// The hovered or dragged edge, drawn thicker in the accent colour (`DesktopTileFrameEdgeHighlightStyle`).
    private let edgeHighlightLayer = CAShapeLayer()
    /// The edge the highlight is drawn on; kept after it fades out so the fade happens in place.
    private var highlightEdge: DesktopTileFrameEdge?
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
        root.onHighlightChange = { [weak self] edge in
            self?.showEdgeHighlight(edge)
        }
        for layer in [outerLineLayer, lineLayer] {
            layer.fillColor = nil
            layer.lineWidth = DesktopTileFrameGeometry.borderWidth
            root.layer?.addSublayer(layer)
        }
        edgeHighlightLayer.fillColor = nil
        edgeHighlightLayer.lineWidth = DesktopTileFrameEdgeHighlightStyle.lineWidth
        edgeHighlightLayer.lineCap = .round
        edgeHighlightLayer.opacity = 0
        root.layer?.addSublayer(edgeHighlightLayer)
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
            clickView.isShown = false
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
        clickView.screenTileFrame = desired.frame
        layoutLines()
        CATransaction.commit()
        // A frame shown again after hiding takes its look at once; a frame on screen switches quickly.
        if (style?.lineColor == .accent) != desired.isSelected { refreshStyle(animated: isVisible) }
        if !isVisible { orderFrontRegardless() }
        clickView.isShown = true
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
        if let highlightEdge {
            edgeHighlightLayer.path = DesktopTileFrameEdgeHighlightStyle.path(edge: highlightEdge, frame: local)
        }
    }

    /// Draws the hovered or dragged edge at 3 pt in the accent colour, or fades it out (nil). A quick fade, none
    /// under Reduce Motion.
    private func showEdgeHighlight(_ edge: DesktopTileFrameEdge?) {
        let target: Float = edge == nil ? 0 : 1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let edge, edge != highlightEdge || edgeHighlightLayer.opacity == 0 {
            highlightEdge = edge
            layoutLines()
        }
        if edgeHighlightLayer.opacity != target {
            if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                let shown = edgeHighlightLayer.presentation() ?? edgeHighlightLayer
                let animation = CABasicAnimation(keyPath: "opacity")
                animation.fromValue = shown.opacity
                animation.duration = DesktopTileFrameEdgeHighlightStyle.transition
                animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
                edgeHighlightLayer.add(animation, forKey: "opacity")
            }
            edgeHighlightLayer.opacity = target
        }
        CATransaction.commit()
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
        edgeHighlightLayer.strokeColor = NSColor.controlAccentColor.cgColor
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
        // Hiding first stops the pointer monitors and puts the arrow back if this panel had set the resize cursor.
        clickView.isShown = false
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
/// tile; a press on the left or right edge zone starts a drag that resizes it. While the pointer is over an edge zone
/// with nothing above the frame there, or a drag is on, the horizontal resize cursor shows and that edge is drawn
/// highlighted. The window server gives the panel only presses no window above it took, so a floating window lying
/// over an edge keeps its own presses.
@MainActor
final class DesktopTileFrameClickView: NSView {
    /// The tile's frame in this view's coordinates.
    var tileFrame: CGRect = .null {
        didSet {
            if tileFrame != oldValue { updateEdgeTracking() }
        }
    }

    /// The tile's frame in screen coordinates (AppKit, y up), for pointer positions that arrive from outside AppKit's
    /// delivery to this view.
    var screenTileFrame: CGRect = .null

    var onClick: (@MainActor () -> Void)?
    var onEdgeDrag: (@MainActor (DesktopTileFrameEdgeDrag) -> Void)?
    /// The edge to draw highlighted, or nil.
    var onHighlightChange: (@MainActor (DesktopTileFrameEdge?) -> Void)?
    private var edgeTrackingAreas: [NSTrackingArea] = []
    /// The drag on an edge, if one is on: its edge and press point, fixed at the press (`DesktopTileEdgeDragSession`).
    private var dragSession = DesktopTileEdgeDragSession()
    private var draggingEdge: DesktopTileFrameEdge? {
        dragSession.edge
    }
    private var escapeMonitors: [Any] = []
    private var pointerMonitors: [Any] = []
    private var cursorOwnership = DesktopTileResizeCursorOwnership()
    private var safetyTimer: Timer?
    private var highlightedEdge: DesktopTileFrameEdge?

    private struct PointerHover {
        static let none = PointerHover(edge: nil, frameUnderPointer: false)
        let edge: DesktopTileFrameEdge?
        let frameUnderPointer: Bool
    }
    /// The panel is on screen. It hides while Overview is open, while tiling is paused and when the tile leaves the
    /// display, so the resize cursor and the highlight are never shown then. Pointer moves are watched only while it
    /// is shown.
    var isShown = false {
        didSet {
            guard isShown != oldValue else { return }
            if isShown {
                watchPointer()
            } else {
                stopWatchingPointer()
                applyHover(edge: nil, frameUnderPointer: false)
            }
        }
    }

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

    // The edge is decided here, once, from the frame in screen coordinates (the same test the hover uses), and every
    // position reported during the drag is the event's own screen location: the panel moves and resizes with the tile
    // while the edge is dragged, so nothing about the drag may be measured against it.
    override func mouseDown(with event: NSEvent) {
        guard let began = dragSession.press(atScreenPoint: screenPoint(event), screenFrame: screenTileFrame),
              case let .began(edge, _) = began
        else {
            onClick?()
            return
        }
        applyHover(edge: edge, frameUnderPointer: true)
        watchEscape()
        onEdgeDrag?(began)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let step = dragSession.sample(atScreenPoint: screenPoint(event), buttonDown: true) else { return }
        // The active app resets a background app's cursor whenever it sets its own: assert again on every move.
        applyHover(edge: draggingEdge, frameUnderPointer: true)
        onEdgeDrag?(step)
    }

    override func mouseUp(with event: NSEvent) {
        guard let step = dragSession.sample(atScreenPoint: screenPoint(event), buttonDown: true) else { return }
        onEdgeDrag?(step)
        endEdgeDrag(cancelled: false)
    }

    override func rightMouseDown(with _: NSEvent) {}

    override func otherMouseDown(with _: NSEvent) {}

    /// Ends a drag on an edge, if one is on: released, or cancelled (Escape, the frame hidden or removed).
    func endEdgeDrag(cancelled: Bool) {
        guard let end = dragSession.end(cancelled: cancelled) else { return }
        finishEdgeDrag(end)
    }

    /// A pointer sample that arrived with the left button up while a drag is on: the mouse-up never reached the
    /// panel, so the drag ends as a release there.
    private func endEdgeDragIfButtonReleased(at point: CGPoint) {
        let buttonDown = NSEvent.pressedMouseButtons & 1 != 0
        guard !buttonDown, let end = dragSession.sample(atScreenPoint: point, buttonDown: false) else { return }
        finishEdgeDrag(end)
    }

    private func finishEdgeDrag(_ end: DesktopTileFrameEdgeDrag) {
        stopWatchingEscape()
        reevaluatePointer()
        onEdgeDrag?(end)
    }

    // MARK: Pointer, cursor and highlight

    // This app is an accessory that is essentially never active and the panel is never key, so AppKit's cursor rects
    // and `cursorUpdate` never apply, and the window server ignores `NSCursor.set()` from a background app unless the
    // connection has `SetsCursorInBackground` (set at start-up, `SkyLight.allowCursorChangesInBackground`). Even then
    // the active app takes the cursor back whenever it sets its own, so the resize cursor is asserted on every pointer
    // move over an edge zone. Moves arrive from the tracking areas when AppKit delivers them to this background
    // panel, and from global and local `mouseMoved` monitors installed while the frame is shown, which do not depend
    // on that delivery. The arrow is put back once on leaving, at the end of a drag and when the frame hides, and a
    // safety re-checks the pointer when no move has been seen for 2 s (`DesktopTileResizeCursorOwnership`).

    override func mouseEntered(with event: NSEvent) {
        pointerMoved(toScreenPoint: screenPoint(event), reportedWindow: Self.reportedWindow(event))
    }

    override func mouseMoved(with event: NSEvent) {
        pointerMoved(toScreenPoint: screenPoint(event), reportedWindow: Self.reportedWindow(event))
    }

    override func mouseExited(with _: NSEvent) {
        guard draggingEdge == nil else { return }
        applyHover(edge: nil, frameUnderPointer: false)
    }

    private func pointerMoved(toScreenPoint point: CGPoint, reportedWindow: Int?) {
        if draggingEdge != nil {
            // Plain moves arrive only with no button down: a drag still on here lost its mouse-up.
            endEdgeDragIfButtonReleased(at: point)
            if draggingEdge != nil {
                applyHover(edge: draggingEdge, frameUnderPointer: true)
                return
            }
        }
        let hover = hover(atScreenPoint: point, reportedWindow: reportedWindow)
        // Nothing to do far from the edges unless this app owns the cursor or draws a highlight: most moves anywhere
        // on screen end here.
        guard hover.edge != nil || cursorOwnership.ownsCursor || highlightedEdge != nil else { return }
        applyHover(edge: hover.edge, frameUnderPointer: hover.frameUnderPointer)
    }

    /// Which edge zone holds the point, and whether the frame is what lies under it there. The window under the
    /// pointer is read from the event when it says; the window server is asked only inside a zone.
    private func hover(
        atScreenPoint point: CGPoint,
        reportedWindow: Int?
    ) -> PointerHover {
        guard let edge = DesktopTileFrameGeometry.edge(atScreenPoint: point, screenFrame: screenTileFrame) else {
            return .none
        }
        let under = DesktopTileResizeCursor.frameUnderPointer(
            reported: reportedWindow,
            panelWindowNumber: window?.windowNumber ?? 0,
            query: { NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0) }
        )
        return PointerHover(edge: edge, frameUnderPointer: under)
    }

    /// Looks at the pointer afresh, where it is now (end of a drag).
    private func reevaluatePointer() {
        let hover = isShown ? hover(atScreenPoint: NSEvent.mouseLocation, reportedWindow: nil) : .none
        applyHover(edge: hover.edge, frameUnderPointer: hover.frameUnderPointer)
    }

    private func applyHover(edge: DesktopTileFrameEdge?, frameUnderPointer: Bool) {
        let highlighted = DesktopTileResizeCursor.highlightedEdge(
            hovered: edge,
            frameUnderPointer: frameUnderPointer,
            dragging: draggingEdge,
            frameShown: isShown
        )
        setHighlight(highlighted)
        perform(cursorOwnership.update(shows: highlighted != nil, at: Self.now()))
    }

    private func setHighlight(_ edge: DesktopTileFrameEdge?) {
        guard edge != highlightedEdge else { return }
        highlightedEdge = edge
        onHighlightChange?(edge)
    }

    private func perform(_ action: DesktopTileResizeCursorOwnership.Action) {
        switch action {
        case .assertResize:
            NSCursor.resizeLeftRight.set()
            startSafetyTimer()
        case .restoreArrow:
            NSCursor.arrow.set()
            stopSafetyTimer()
        case .none:
            break
        }
    }

    private func startSafetyTimer() {
        guard safetyTimer == nil else { return }
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.safetyTick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        safetyTimer = timer
    }

    private func stopSafetyTimer() {
        safetyTimer?.invalidate()
        safetyTimer = nil
    }

    /// No move seen for 2 s while the resize cursor is owned: look at the pointer afresh, and put the arrow back unless
    /// it is still over an edge with the frame under it, or still dragging with the button down.
    private func safetyTick() {
        let now = Self.now()
        if draggingEdge != nil { endEdgeDragIfButtonReleased(at: NSEvent.mouseLocation) }
        guard cursorOwnership.ownsCursor else { return stopSafetyTimer() }
        guard cursorOwnership.isSafetyCheckDue(at: now) else { return }
        let stillDragging = draggingEdge != nil && NSEvent.pressedMouseButtons & 1 != 0
        let hover = isShown ? hover(atScreenPoint: NSEvent.mouseLocation, reportedWindow: nil) : .none
        let showsNow = DesktopTileResizeCursor.shows(
            pointerInEdgeZone: hover.edge != nil,
            frameUnderPointer: hover.frameUnderPointer,
            dragging: stillDragging,
            frameShown: isShown
        )
        let action = cursorOwnership.checkSafety(at: now, showsNow: showsNow)
        if action == .restoreArrow { setHighlight(nil) }
        perform(action)
    }

    private func watchPointer() {
        stopWatchingPointer()
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.monitoredMove(event) }
        }) {
            pointerMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.monitoredMove(event) }
            return event
        }) {
            pointerMonitors.append(local)
        }
    }

    private func stopWatchingPointer() {
        for monitor in pointerMonitors { NSEvent.removeMonitor(monitor) }
        pointerMonitors.removeAll()
        stopSafetyTimer()
    }

    private func monitoredMove(_ event: NSEvent) {
        guard isShown else { return }
        pointerMoved(toScreenPoint: screenPoint(event), reportedWindow: Self.reportedWindow(event))
    }

    private static func reportedWindow(_ event: NSEvent) -> Int? {
        event.cgEvent.flatMap { MouseEventHandler.eventWindowIdUnderPointer($0) }
    }

    private static func now() -> TimeInterval {
        ProcessInfo.processInfo.systemUptime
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
                options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
            edgeTrackingAreas.append(area)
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

    /// The event's pointer in screen coordinates (AppKit, y up), from its own global location; never measured
    /// against this panel, which moves during a drag (`DesktopTileEdgeDragPointer`).
    private func screenPoint(_ event: NSEvent) -> CGPoint {
        DesktopTileEdgeDragPointer.screenPoint(
            windowServerLocation: event.cgEvent?.location,
            primaryScreenHeight: NSScreen.screens.first?.frame.height,
            locationInPanel: event.locationInWindow,
            panelOrigin: event.window?.frame.origin ?? window?.frame.origin ?? .zero
        )
    }
}
