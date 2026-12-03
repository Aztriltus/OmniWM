// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

enum StatusMenuItem: String, CaseIterable, Identifiable {
    case settings
    case appRules
    case advanced
    case diagnostics
    case helpLinks

    var id: String {
        rawValue
    }
}
