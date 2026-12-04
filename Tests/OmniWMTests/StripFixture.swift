// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM

/// A strip of one-window columns on one screen, driven the way the shortcut handlers drive it, with no windows,
/// panels or controller behind it. Windows are numbered from 1, in the order they were opened.
@MainActor
final class StripFixture {
    let engine = NiriLayoutEngine()
    let workspaceId = WorkspaceDescriptor.ID()
    let frame: CGRect
    private(set) var windows: [NiriWindow] = []
    var state = ViewportState()

    /// - Parameters:
    ///   - shares: the share of the screen each column takes; one window per column.
    init(
        shares: [CGFloat],
        frame: CGRect = CGRect(x: 0, y: 0, width: 1_500, height: 900),
        profile: ScreenProfile = .testing([2, 3])
    ) {
        self.frame = frame
        engine.screenProfile = profile
        for (index, share) in shares.enumerated() {
            let window = engine.addWindow(
                token: WindowToken(pid: 620, windowId: index + 1),
                to: workspaceId,
                afterSelection: windows.last?.id
            )
            engine.findColumn(containing: window, in: workspaceId)?.width = .proportion(share)
            windows.append(window)
        }
        state.selectedNodeId = windows.first?.id
        settle()
    }

    var context: NiriInteractionContext {
        NiriInteractionContext(
            workspaceId: workspaceId,
            motion: .disabled,
            workingFrame: frame,
            gaps: FixedSettings.innerGap,
            orientation: .horizontal
        )
    }

    func window(_ number: Int) -> NiriWindow {
        windows[number - 1]
    }

    func column(of number: Int) -> NiriContainer {
        engine.findColumn(containing: window(number), in: workspaceId)!
    }

    /// Each column's windows by number, bottom row first.
    var arrangement: [[Int]] {
        engine.columns(in: workspaceId).map { column in
            column.windowNodes.map { node in windows.firstIndex { $0 === node }! + 1 }
        }
    }

    /// Selects `number` and scrolls the strip so its column is on screen.
    func focus(_ number: Int) {
        state.selectedNodeId = window(number).id
        engine.ensureSelectionVisible(node: window(number), context: context, state: &state)
    }

    func settle() {
        engine.ensureSelectionVisible(
            node: state.selectedNodeId.flatMap { engine.findNode(by: $0, in: workspaceId) } ?? windows[0],
            context: context,
            state: &state
        )
    }

    /// Where every window is drawn once everything has settled.
    func frames() -> [Int: CGRect] {
        let layout = engine.calculateLayout(
            state: state,
            workspaceId: workspaceId,
            monitorFrame: frame,
            gaps: (horizontal: FixedSettings.innerGap, vertical: FixedSettings.innerGap),
            scale: 2,
            orientation: .horizontal
        )
        return Dictionary(uniqueKeysWithValues: windows.enumerated().compactMap { index, window in
            layout[window.token].map { (index + 1, $0) }
        })
    }

    func snapshot() -> NiriLayoutSnapshot {
        engine.layoutSnapshot(in: workspaceId, focused: nil)!
    }
}
