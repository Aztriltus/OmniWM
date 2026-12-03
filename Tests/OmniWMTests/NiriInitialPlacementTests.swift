// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import ApplicationServices
import Foundation
@testable import OmniWM
import XCTest

@MainActor
final class NiriInitialPlacementTests: XCTestCase {

    private enum AnchorInvalidation: CaseIterable {
        case noFocus
        case closed
        case moved
        case rekeyed
    }

}
