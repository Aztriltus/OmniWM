// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

extension LocalizedStringResource.BundleDescription {
    static var omniWM: Self {
        .atURL(Bundle.module.bundleURL)
    }
}
