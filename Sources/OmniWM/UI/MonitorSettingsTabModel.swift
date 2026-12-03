// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import SwiftUI

struct MonitorDisplayLabel: Equatable {
    let name: String
    let duplicateIndex: Int?

    var badgeText: String? {
        duplicateIndex.map { "#\($0)" }
    }

    var accessibilityName: String {
        if let duplicateIndex {
            return String(localized: "\(name), duplicate \(duplicateIndex)")
        }
        return name
    }
}

enum MonitorSettingsTabModel {
    static func sortedMonitors(_ monitors: [Monitor]) -> [Monitor] {
        Monitor.sortedByPosition(monitors)
    }

    static func displayLabels(for monitors: [Monitor]) -> [Monitor.ID: MonitorDisplayLabel] {
        let sorted = sortedMonitors(monitors)
        let totals = sorted.reduce(into: [String: Int]()) { counts, monitor in
            counts[monitor.name, default: 0] += 1
        }
        var nextIndexByName: [String: Int] = [:]
        var labels: [Monitor.ID: MonitorDisplayLabel] = [:]

        for monitor in sorted {
            nextIndexByName[monitor.name, default: 0] += 1
            let total = totals[monitor.name, default: 0]
            let duplicateIndex = total > 1 ? nextIndexByName[monitor.name] : nil
            labels[monitor.id] = MonitorDisplayLabel(name: monitor.name, duplicateIndex: duplicateIndex)
        }

        return labels
    }
}

extension Monitor.Orientation {
    var displayName: String {
        switch self {
        case .horizontal: String(localized: "Horizontal")
        case .vertical: String(localized: "Vertical")
        }
    }
}
