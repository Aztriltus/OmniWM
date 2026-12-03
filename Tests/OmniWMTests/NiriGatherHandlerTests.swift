// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation
@testable import OmniWM
import XCTest

@MainActor
final class NiriGatherHandlerTests: XCTestCase {
    private enum FocusScenario: CaseIterable {
        case focusedIncluded
        case focusedExcluded
        case sourceEmptied
        case floatingFocus
        case externalFocus
    }

}
