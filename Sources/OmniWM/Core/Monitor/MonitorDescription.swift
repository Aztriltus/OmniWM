// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

enum MonitorDescription: Equatable {
    case main
    case secondary
    case tertiary
    case output(OutputId)

    /// `.main` is the primary display (the one macOS reports as main), or the first display when none is.
    /// The other roles follow in screen order.
    func resolveMonitor(sortedMonitors: [Monitor]) -> Monitor? {
        switch self {
        case .main:
            return Self.monitor(atRole: 0, sortedMonitors: sortedMonitors)
        case .secondary:
            return Self.monitor(atRole: 1, sortedMonitors: sortedMonitors)
        case .tertiary:
            return Self.monitor(atRole: 2, sortedMonitors: sortedMonitors)
        case let .output(output):
            return output.resolveMonitor(in: sortedMonitors)
        }
    }

    private static func monitor(atRole index: Int, sortedMonitors: [Monitor]) -> Monitor? {
        let main = sortedMonitors.first(where: \.isMain)
        let ordered = (main.map { [$0] } ?? []) + sortedMonitors.filter { $0.id != main?.id }
        return ordered.indices.contains(index) ? ordered[index] : nil
    }
}
