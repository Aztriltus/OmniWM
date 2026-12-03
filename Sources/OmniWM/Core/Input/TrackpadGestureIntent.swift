// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

enum OverviewGestureAction: Equatable {
    case open
    case close
    case resume

    var direction: CGFloat {
        switch self {
        case .open: 1
        case .close: -1
        case .resume: 0
        }
    }

    func accepts(verticalTranslation: CGFloat) -> Bool {
        direction == 0 ? verticalTranslation != 0 : verticalTranslation * direction > 0
    }
}

enum TrackpadGestureMode: Equatable {
    case overview(OverviewGestureAction)
    case columnScroll
}

enum TrackpadGestureIntent {
    private static let overviewSwipeTriggerUnits: CGFloat = 24.0
    static let overviewTravelUnits = 300.0

    static func overviewTriggered(action: OverviewGestureAction, translation: CGPoint) -> Bool {
        let displacement = translation.y * action.direction
        return displacement >= overviewSwipeTriggerUnits && displacement > abs(translation.x)
    }

    /// How far one frame of a committed strip-scroll swipe moves the strip.
    static func scrollDeltaUnits(primaryDelta: CGFloat, sensitivity: CGFloat, inverted: Bool) -> CGFloat {
        var deltaUnits = primaryDelta * sensitivity
        if inverted {
            deltaUnits = -deltaUnits
        }
        return deltaUnits
    }

    static func overviewProgress(units: Double) -> Double {
        units / overviewTravelUnits
    }

    struct Config: Equatable {
        var columnScrollEnabled: Bool
        var columnScrollFingerCount: Int
        var overviewAction: OverviewGestureAction?
        var overviewFingerCount: Int = 4

        var minimumFingerCount: Int {
            var minimum = Int.max
            if columnScrollEnabled { minimum = min(minimum, columnScrollFingerCount) }
            if overviewAction != nil { minimum = min(minimum, overviewFingerCount) }
            return minimum == .max ? 0 : minimum
        }
    }

    static func overviewConflict(_ config: Config, columnScrollAxis: GestureAxis?) -> TrackpadGestureMode? {
        guard config.overviewAction == .open else { return nil }
        if config.columnScrollEnabled,
           config.columnScrollFingerCount == config.overviewFingerCount,
           columnScrollAxis == .vertical
        {
            return .columnScroll
        }
        return nil
    }

    static func allowsGestureStart(_ config: Config, fingerCount: Int) -> Bool {
        (config.overviewAction != nil && fingerCount == config.overviewFingerCount)
            || (config.columnScrollEnabled && fingerCount == config.columnScrollFingerCount)
    }

    static func hasCandidateMode(
        _ config: Config,
        fingerCount: Int,
        columnContextAvailable: Bool
    ) -> Bool {
        (config.overviewAction != nil && fingerCount == config.overviewFingerCount)
            || (config.columnScrollEnabled && fingerCount == config.columnScrollFingerCount && columnContextAvailable)
    }

    static func resolveMode(
        _ config: Config,
        fingerCount: Int,
        cumulativeTranslation: CGVector,
        columnScrollAxis: GestureAxis,
        columnContextAvailable: Bool
    ) -> TrackpadGestureMode? {
        let dominantAxis: GestureAxis = abs(cumulativeTranslation.dx) > abs(cumulativeTranslation.dy) ?
            .horizontal : .vertical
        let columnCandidate = config.columnScrollEnabled
            && fingerCount == config.columnScrollFingerCount
            && columnContextAvailable
        let contextAxis = columnContextAvailable ? columnScrollAxis : nil
        if let action = config.overviewAction, fingerCount == config.overviewFingerCount,
           dominantAxis == .vertical, action.accepts(verticalTranslation: cumulativeTranslation.dy)
        {
            guard overviewConflict(config, columnScrollAxis: contextAxis) == nil else { return nil }
            return .overview(action)
        }
        if columnCandidate, dominantAxis == columnScrollAxis {
            return .columnScroll
        }
        return nil
    }

    static let recognitionThreshold: CGFloat = 16
    static let undecidedDirectionTravelLimit = recognitionThreshold * 4
    static let undecidedDirectionAxisRatio: CGFloat = 2
    static let appScrollFingerCount = GestureFingerCount.two.rawValue

    static func directionMayStillResolve(
        _ config: Config,
        fingerCount: Int,
        cumulativeTranslation: CGVector
    ) -> Bool {
        guard fingerCount != appScrollFingerCount else { return false }
        let horizontal = abs(cumulativeTranslation.dx)
        let vertical = abs(cumulativeTranslation.dy)
        let travelSquared = horizontal * horizontal + vertical * vertical
        guard travelSquared < undecidedDirectionTravelLimit * undecidedDirectionTravelLimit,
              min(horizontal, vertical) * undecidedDirectionAxisRatio >= max(horizontal, vertical)
        else { return false }
        return config.overviewAction != nil && fingerCount == config.overviewFingerCount
    }
}
