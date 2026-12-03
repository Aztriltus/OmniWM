// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM
import OmniWMAutomation
import OmniWMIPC
import XCTest

@MainActor
final class SetVisibleContainersCommandTests: XCTestCase {
    private let counts = IPCVisibleContainerCounts.range

    func testTheCLIAcceptsEveryCountInRangeAndNothingElse() {
        for count in counts {
            XCTAssertEqual(
                IPCCommandRequest(commandWords: ["set-visible-containers", "\(count)"]),
                .init(.sizing(.setVisibleContainers(count: count)))
            )
        }
        let outside = [["\(counts.upperBound + 1)"], ["\(counts.lowerBound - 1)"]]
        let malformed = [["two"], ["off"], [], ["\(counts.lowerBound)", "\(counts.upperBound)"]]
        for words in outside + malformed {
            XCTAssertNil(IPCCommandRequest(commandWords: ["set-visible-containers"] + words), "\(words)")
        }
    }

    func testAJSONRequestOutsideTheCountRangeIsRejected() throws {
        let valid = Data(
            #"{"arguments":{"visibleContainerCount":\#(counts.upperBound)},"name":"set-visible-containers"}"#.utf8
        )
        XCTAssertEqual(
            try JSONDecoder().decode(IPCCommandRequest.self, from: valid),
            .init(.sizing(.setVisibleContainers(count: counts.upperBound)))
        )
        for count in [counts.lowerBound - 1, counts.upperBound + 1] {
            let invalid = Data(
                #"{"arguments":{"visibleContainerCount":\#(count)},"name":"set-visible-containers"}"#.utf8
            )
            XCTAssertThrowsError(try JSONDecoder().decode(IPCCommandRequest.self, from: invalid), "\(count)")
        }
    }

}
