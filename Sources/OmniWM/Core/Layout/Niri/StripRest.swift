// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

/// Where the strip may come to rest, and how a released three-finger swipe chooses one.
///
/// Pure. Everything is measured in strip coordinates: a column's `position` is its leading edge on the strip, and a
/// `viewStart` is where the screen's leading edge (the working area's) sits on the strip. Callers convert to and from
/// `ViewportState.viewOffset`, which is the view start measured from the active column.
enum StripRest {
    /// The kind of resting place the strip holds for the active column. `free` is anywhere else: the minimal-scroll
    /// rule left it in between.
    enum Kind: Equatable {
        case leading
        case centred
        case trailing
        case free
    }

    /// How a focus change scrolls the strip: as little as possible, or the column to its centred place.
    enum Preference: Equatable {
        case minimal
        case centre
    }

    struct Column: Equatable {
        var position: CGFloat
        var span: CGFloat
        /// A column the screen frames on its own terms (fullscreen or maximised) has this one view start.
        var fixedStart: CGFloat?

        init(position: CGFloat, span: CGFloat, fixedStart: CGFloat? = nil) {
            self.position = position
            self.span = span
            self.fixedStart = fixedStart
        }
    }

    struct Place: Equatable {
        var column: Int
        var kind: Kind
        var viewStart: CGFloat
    }

    struct Strip: Equatable {
        var columns: [Column]
        /// The working area's width.
        var viewSpan: CGFloat
        /// The gap between columns, and between a flush column and the screen edge.
        var gap: CGFloat
    }

    /// Two resting places closer than this are one.
    static let duplicateTolerance: CGFloat = 1
    /// The strip counts as resting at a place within this distance of it.
    static let restTolerance: CGFloat = 0.5

    /// A release is a flick when the strip moves at least this fast (points per second of strip motion)...
    static let flickMinimumVelocity: Double = 600
    /// ...and the fingers were down no longer than this. A deliberate drag takes longer, however fast it ends.
    static let flickMaximumDuration: TimeInterval = 0.35

    /// How far a drag beyond the limits can stretch at most, as a share of the screen's width.
    static let rubberBandShare: CGFloat = 0.25

    // MARK: Resting places

    /// A column at least this wide has one resting place.
    static func isFullWidth(_ column: Column, in strip: Strip) -> Bool {
        column.fixedStart != nil || column.span >= strip.viewSpan - 2 * strip.gap - duplicateTolerance / 2
    }

    /// The view start that rests the column in the given kind of place. `nil` for `.free`.
    static func viewStart(_ kind: Kind, of index: Int, in strip: Strip) -> CGFloat? {
        guard strip.columns.indices.contains(index) else { return nil }
        let column = strip.columns[index]
        if let fixed = column.fixedStart { return kind == .free ? nil : fixed }
        let single = isFullWidth(column, in: strip)
        switch kind {
        case .free:
            return nil
        case .centred:
            return column.position - max(0, strip.viewSpan - column.span) / 2
        case .leading:
            return single ? viewStart(.centred, of: index, in: strip) : column.position - strip.gap
        case .trailing:
            return single
                ? viewStart(.centred, of: index, in: strip)
                : column.position + column.span + strip.gap - strip.viewSpan
        }
    }

    /// The column's resting places: flush left, centred and flush right, with duplicates within a point collapsed
    /// into the first of them. A full-width column has one.
    static func places(of index: Int, in strip: Strip) -> [Place] {
        var places: [Place] = []
        for kind in [Kind.leading, .centred, .trailing] {
            guard let start = viewStart(kind, of: index, in: strip) else { continue }
            if places.contains(where: { abs($0.viewStart - start) <= duplicateTolerance }) { continue }
            places.append(Place(column: index, kind: kind, viewStart: start))
        }
        return places
    }

    /// The kind of resting place of the column the strip rests at, or `.free` when it rests at none.
    static func kind(at viewStart: CGFloat, of index: Int, in strip: Strip) -> Kind {
        places(of: index, in: strip).first { abs($0.viewStart - viewStart) <= restTolerance }?.kind ?? .free
    }

    // MARK: Limits

    /// The range of view starts a drag may rest in: from the first column centred to the last column centred, with
    /// bare desktop beside them. Beyond it a drag meets the rubber band.
    static func limits(of strip: Strip) -> ClosedRange<CGFloat>? {
        guard let lower = viewStart(.centred, of: 0, in: strip),
              let upper = viewStart(.centred, of: strip.columns.count - 1, in: strip)
        else { return nil }
        return min(lower, upper) ... max(lower, upper)
    }

    /// How far the strip may drift while a column keeps its centre on screen, so that the result stays within the
    /// limits: the first column's centre never right of the screen's, the last column's never left of it.
    /// `first`, `last` and `screen` are spans on screen; a positive drift moves the strip's content leftwards.
    static func allowedDrift(
        first: ClosedRange<CGFloat>,
        last: ClosedRange<CGFloat>,
        screen: ClosedRange<CGFloat>
    ) -> ClosedRange<CGFloat> {
        let screenCentre = (screen.lowerBound + screen.upperBound) / 2
        let lowest = (first.lowerBound + first.upperBound) / 2 - screenCentre
        let highest = (last.lowerBound + last.upperBound) / 2 - screenCentre
        return min(lowest, highest) ... max(lowest, highest)
    }

    // MARK: Holding a resting place

    enum Settle: Equatable {
        /// The strip rests at one of the active column's places, or is free inside the limits: leave it.
        case stay
        /// The strip holds a kind of place whose position changed (a width changed): go to it.
        case rest(at: CGFloat)
        /// The strip is free and beyond the limits: bring it back to this view start.
        case clamp(to: CGFloat)
    }

    /// What an idle relayout does with the strip. `held` is the kind of place the strip was last put at for the active
    /// column, `.free` when nothing holds it.
    static func settle(viewStart: CGFloat, active: Int, held: Kind, in strip: Strip) -> Settle {
        if let start = Self.viewStart(held, of: active, in: strip) {
            return abs(start - viewStart) > restTolerance ? .rest(at: start) : .stay
        }
        if kind(at: viewStart, of: active, in: strip) != .free { return .stay }
        guard let limits = limits(of: strip) else { return .stay }
        let clamped = min(max(viewStart, limits.lowerBound), limits.upperBound)
        return abs(clamped - viewStart) > restTolerance ? .clamp(to: clamped) : .stay
    }

    // MARK: Releasing a swipe

    struct Release: Equatable {
        /// Strip motion at release, points per second; positive moves the view towards later columns.
        var velocity: Double
        /// How long the fingers moved the strip.
        var duration: TimeInterval
    }

    /// The direction of a flick, +1 towards later columns or -1 towards earlier ones; `nil` when the release is a
    /// drag.
    static func flickDirection(of release: Release) -> Int? {
        guard release.velocity.isFinite, release.duration.isFinite,
              abs(release.velocity) >= flickMinimumVelocity,
              release.duration <= flickMaximumDuration
        else { return nil }
        return release.velocity > 0 ? 1 : -1
    }

    /// Where a flick lands: exactly one column on from the column active when the fingers touched down, flush left
    /// (or its one place when it is full width), however fast the flick. `nil` past either end of the strip, where a
    /// flick only bounces back.
    static func flickTarget(from active: Int, direction: Int, in strip: Strip) -> Place? {
        let target = active + direction.signum()
        guard strip.columns.indices.contains(target) else { return nil }
        return places(of: target, in: strip).first
    }

    /// Where a drag released at `viewStart` settles: the nearest resting place of any column within the limits.
    static func nearestPlace(to viewStart: CGFloat, in strip: Strip) -> Place? {
        guard let limits = limits(of: strip) else { return nil }
        var best: Place?
        for index in strip.columns.indices {
            for place in places(of: index, in: strip)
                where place.viewStart >= limits.lowerBound - restTolerance
                && place.viewStart <= limits.upperBound + restTolerance
            {
                guard let current = best else {
                    best = place
                    continue
                }
                if abs(place.viewStart - viewStart) < abs(current.viewStart - viewStart) - 1e-6 {
                    best = place
                }
            }
        }
        return best
    }

    /// Where a release lands. A flick moves one column from `active`; at either end it bounces back to where the strip
    /// rested when the fingers touched down (`restingStart`, or the active column's place nearest to it when the strip
    /// was still moving then), keeping `active`. A drag settles on the nearest place.
    static func releaseTarget(
        _ release: Release,
        at viewStart: CGFloat,
        active: Int,
        restingStart: CGFloat,
        in strip: Strip
    ) -> Place? {
        if let direction = flickDirection(of: release) {
            if let place = flickTarget(from: active, direction: direction, in: strip) { return place }
            return places(of: active, in: strip).min { abs($0.viewStart - restingStart) < abs($1.viewStart - restingStart) }
        }
        return nearestPlace(to: viewStart, in: strip)
    }

    // MARK: Rubber band

    /// A drag beyond the limits moves the strip ever less, approaching a quarter of the screen past them.
    static func rubberBanded(_ viewStart: CGFloat, within limits: ClosedRange<CGFloat>, viewSpan: CGFloat) -> CGFloat {
        CGFloat(RubberBand.band(
            Double(viewStart),
            within: Double(limits.lowerBound) ... Double(limits.upperBound),
            dimension: Double(viewSpan * rubberBandShare)
        ))
    }
}
