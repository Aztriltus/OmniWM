// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

@MainActor
func fatal(
    _ reason: String = "",
    file: StaticString = #fileID,
    line: UInt = #line,
    function: StaticString = #function
) -> Never {
    let coordinate = "\(file):\(line) \(function)"
    Log.diagnostics.fault("FATAL \(reason) @ \(coordinate)")
    fatalError("OmniWM fatal: \(reason) @ \(coordinate)")
}

func fatalOffMain(
    _ reason: String = "",
    file: StaticString = #fileID,
    line: UInt = #line,
    function: StaticString = #function
) -> Never {
    let coordinate = "\(file):\(line) \(function)"
    Log.diagnostics.fault("FATAL \(reason) @ \(coordinate)")
    fatalError("OmniWM fatal: \(reason) @ \(coordinate)")
}
