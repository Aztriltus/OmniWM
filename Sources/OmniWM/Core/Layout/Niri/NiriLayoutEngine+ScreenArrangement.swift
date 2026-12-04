// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

/// The strip as it was on the screen being left, captured before the display change touches anything.
struct ScreenDeparture {
    let workspaceId: WorkspaceDescriptor.ID
    let screen: ScreenIdentity?
    /// Nil while the strip holds a live drop or home spot (an Overview drag); nothing is saved then.
    let arrangement: NiriLayoutSnapshot?
    /// The display the strip was on, so an identity that only reads differently is not taken for a screen switch.
    var displayId: CGDirectDisplayID?
}

/// Gives each screen back the arrangement last used on it. Arrangements live in memory only.
struct ScreenArrangementMemory {
    private(set) var store = ScreenArrangementStore()

    @MainActor
    func depart(
        from screen: ScreenIdentity?,
        engine: NiriLayoutEngine,
        workspaceId: WorkspaceDescriptor.ID,
        focused: WindowToken?,
        displayId: CGDirectDisplayID? = nil
    ) -> ScreenDeparture {
        ScreenDeparture(
            workspaceId: workspaceId,
            screen: screen,
            arrangement: engine.layoutSnapshot(in: workspaceId, focused: focused),
            displayId: displayId
        )
    }

    /// Rearranges the strip for `screen`, which the strip is now on and whose profile the engine already has.
    /// Must run inside a sanctioned engine mutation scope. Returns what it did, or nil when the strip is unchanged.
    @MainActor
    mutating func arrive(
        _ departure: ScreenDeparture,
        on screen: ScreenIdentity?,
        displayId: CGDirectDisplayID? = nil,
        engine: NiriLayoutEngine
    ) -> ScreenChange? {
        let workspaceId = departure.workspaceId
        guard let root = engine.root(for: workspaceId) else { return nil }
        let open = Set(root.allWindows.map(\.token))
        store.forgetScreens(holdingNoneOf: open)
        let sameDisplay = displayId != nil && displayId == departure.displayId
        let change = ScreenChange.decide(
            previous: departure.screen, current: screen, known: store.screens, sameDisplay: sameDisplay
        )
        let profile = engine.screenProfile(in: workspaceId)
        switch change {
        case .ignore:
            return nil
        case .revalidate:
            return revalidateWidths(engine: engine, workspaceId: workspaceId, profile: profile) ? change : nil
        case let .switchScreens(outgoing, incoming, arrival):
            // A live drag held the strip when the display changed, so there is nothing to save or carry over; the
            // widths still have to fit the new screen.
            guard let leaving = departure.arrangement else {
                return revalidateWidths(engine: engine, workspaceId: workspaceId, profile: profile)
                    ? .revalidate : nil
            }
            let current = ScreenArrangement.droppingClosedWindows(leaving, keeping: open)
            store.save(current, for: outgoing)
            let target: NiriLayoutSnapshot = switch arrival {
            case .restore:
                store.arrangement(for: incoming).map {
                    ScreenArrangement.restored($0, current: current, profile: profile)
                } ?? ScreenArrangement.derived(from: current, for: profile)
            case .derive:
                // A screen last left with no window but the empty tile still remembers the tile's width.
                ScreenArrangement.derived(
                    from: current,
                    for: profile,
                    savedTile: store.arrangement(for: incoming)?.columns.first(where: \.isDesktopTile),
                    rememberedTile: engine.desktopTileMemory[profile.kind]
                )
            }
            engine.restoreLayoutSnapshot(target, in: workspaceId)
            // Undo steps hold the other screen's arrangement.
            engine.clearLayoutHistory(in: workspaceId)
        }
        return change
    }

    /// Re-tile all on `screen`: rearranges the strip to the screen's profile as one undo step and makes the result
    /// what this screen comes back to. Must run inside a sanctioned engine mutation scope. Nil when the strip
    /// cannot be read (a live drag) or is already arranged that way.
    @MainActor @discardableResult
    mutating func retile(
        on screen: ScreenIdentity?,
        engine: NiriLayoutEngine,
        workspaceId: WorkspaceDescriptor.ID,
        focused: WindowToken?,
        fit: RetileFit? = nil,
        timing: NiriLayoutStepTiming? = nil
    ) -> NiriLayoutHistoryStep? {
        guard let before = engine.layoutSnapshot(in: workspaceId, focused: focused) else { return nil }
        let target = ScreenArrangement.retiled(before, for: engine.screenProfile(in: workspaceId), fit: fit)
        guard !target.hasSameLayout(as: before),
              engine.restoreLayoutSnapshot(target, in: workspaceId)
        else { return nil }
        engine.recordLayoutChange(in: workspaceId, since: before, timing: timing)
        if let screen, let after = engine.layoutSnapshot(in: workspaceId, focused: focused) {
            store.save(after, for: screen)
        }
        return NiriLayoutHistoryStep(focused: focused)
    }

    /// Moves every width that is not one of the profile's widths to the nearest one. False when none needed it.
    @MainActor
    private func revalidateWidths(
        engine: NiriLayoutEngine,
        workspaceId: WorkspaceDescriptor.ID,
        profile: ScreenProfile
    ) -> Bool {
        guard let current = engine.layoutSnapshot(in: workspaceId, focused: nil),
              ScreenArrangement.needsWidthRevalidation(current, for: profile)
        else { return false }
        engine.restoreLayoutSnapshot(ScreenArrangement.revalidatingWidths(current, for: profile), in: workspaceId)
        return true
    }
}
