// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

struct OffsetTransition: Equatable {
    enum Kind: Equatable {
        case jump
        case spring(SpringConfig)
        case edgeScroll(speed: CGFloat)
    }

    var rebaseDelta: CGFloat = 0
    var kind: Kind?
}

struct ViewportState: Equatable {
    var activeColumnIndex: Int = 0

    var viewOffset: CGFloat = 0.0

    /// The kind of resting place the strip was last put at for the active column, and the offset it was put at. It
    /// holds only while the offset is still that one: anything else that moved the strip leaves it free.
    var rest: StripRest.Kind = .free
    var restOffset: CGFloat = 0

    var offsetTransition = OffsetTransition()

    var selectedNodeId: NodeId?

    var viewOffsetToRestore: CGFloat?

    var activatePrevColumnOnRemoval: CGFloat?

    var displayRefreshRate: Double = 60.0
}

extension ViewportState {
    var hasPendingOffsetAnimation: Bool {
        switch offsetTransition.kind {
        case .spring,
             .edgeScroll: true
        default: false
        }
    }

    mutating func rebaseOffset(by delta: CGFloat) {
        viewOffset += delta
        offsetTransition.rebaseDelta += delta
    }

    mutating func jumpOffset(to offset: CGFloat) {
        offsetTransition.rebaseDelta += offset - viewOffset
        viewOffset = offset
        offsetTransition.kind = .jump
    }

    mutating func springOffset(to offset: CGFloat, config: SpringConfig? = nil) {
        viewOffset = offset
        offsetTransition.kind = .spring(config ?? .niriHorizontalViewMovement)
    }

    mutating func edgeScrollOffset(to limit: CGFloat, speed: CGFloat) {
        viewOffset = limit
        offsetTransition.kind = .edgeScroll(speed: speed)
    }

    mutating func clearOffsetTransition() {
        offsetTransition = OffsetTransition()
    }

    /// The resting place the strip holds for the active column, or `.free` when something since moved it.
    var heldRest: StripRest.Kind {
        abs(restOffset - viewOffset) <= StripRest.restTolerance ? rest : .free
    }

    /// Records that the strip rests (at its current offset) in this kind of place for the active column.
    mutating func noteRest(_ kind: StripRest.Kind) {
        rest = kind
        restOffset = viewOffset
    }
}
