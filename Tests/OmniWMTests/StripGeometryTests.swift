// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// Column frames on the strip with the product's fixed gaps (6 between windows, none at the screen edge).
@MainActor
final class StripGeometryTests: XCTestCase {
    private let gap = FixedSettings.innerGap

    private struct Screen {
        let name: String
        let frame: CGRect
    }

    /// A MacBook-sized and a 4K-sized working area, as the strip sees them.
    private let screens = [
        Screen(name: "laptop", frame: CGRect(x: 0, y: 0, width: 1512, height: 944)),
        Screen(name: "4K", frame: CGRect(x: 0, y: 0, width: 3840, height: 2135))
    ]

    private let third: CGFloat = 1.0 / 3
    private let twoThirds: CGFloat = 2.0 / 3

    private struct Strip {
        let engine = NiriLayoutEngine()
        let workspaceId = WorkspaceDescriptor.ID()
        var tokens: [WindowToken] = []
        var state = ViewportState()
    }

    private func makeStrip(_ shares: [CGFloat], on frame: CGRect) -> Strip {
        var strip = Strip()
        var previous: NodeId?
        for (index, share) in shares.enumerated() {
            let token = WindowToken(pid: 600, windowId: index + 1)
            let window = strip.engine.addWindow(token: token, to: strip.workspaceId, afterSelection: previous)
            previous = window.id
            strip.engine.findColumn(containing: window, in: strip.workspaceId)?.width = .proportion(share)
            strip.tokens.append(token)
        }
        let first = strip.engine.findNode(for: strip.tokens[0], in: strip.workspaceId)!
        strip.state.selectedNodeId = first.id
        strip.engine.ensureSelectionVisible(node: first, context: context(strip, frame), state: &strip.state)
        return strip
    }

    private func context(_ strip: Strip, _ frame: CGRect) -> NiriInteractionContext {
        NiriInteractionContext(
            workspaceId: strip.workspaceId, motion: .disabled, workingFrame: frame, gaps: gap, orientation: .horizontal
        )
    }

    private func frames(_ strip: Strip, on frame: CGRect) -> [CGRect] {
        let layout = strip.engine.calculateLayout(
            state: strip.state,
            workspaceId: strip.workspaceId,
            monitorFrame: frame,
            gaps: (horizontal: gap, vertical: gap),
            scale: 2,
            orientation: .horizontal
        )
        return strip.tokens.map { layout[$0] ?? .null }
    }

    /// The width a column of `share` takes, which is a share of the space left after the gaps either side of it.
    private func width(of share: CGFloat, on frame: CGRect) -> CGFloat {
        (frame.width - gap) * share - gap
    }

    func testTheFixedGapsAreSixBetweenWindowsAndNoneAtTheScreenEdge() {
        XCTAssertEqual(FixedSettings.innerGap, 6)
        XCTAssertEqual(FixedSettings.outerGaps, OuterGaps(left: 0, right: 0, top: 0, bottom: 0))
    }

    // MARK: One column

    func testALoneWindowFillsTheScreenWhateverWidthItHas() {
        for screen in screens {
            for share in [third, 0.5, twoThirds, 1] {
                let strip = makeStrip([share], on: screen.frame)

                XCTAssertEqual(frames(strip, on: screen.frame), [screen.frame], "\(screen.name) at \(share)")
            }
        }
    }

    // MARK: Columns that together fill the screen

    private let fullScreenCombinations: [(name: String, shares: [CGFloat])] = [
        ("two halves", [0.5, 0.5]),
        ("three thirds", [1.0 / 3, 1.0 / 3, 1.0 / 3]),
        ("two thirds and a third", [2.0 / 3, 1.0 / 3]),
        ("a third and two thirds", [1.0 / 3, 2.0 / 3])
    ]

    func testColumnsThatSumToTheWholeScreenFillItExactlyWithOneGapBetweenAndAtBothEnds() {
        for screen in screens {
            for combination in fullScreenCombinations {
                let strip = makeStrip(combination.shares, on: screen.frame)
                let result = frames(strip, on: screen.frame)

                XCTAssertEqual(result.first?.minX ?? -1, gap, accuracy: 1, "\(screen.name) \(combination.name) left")
                XCTAssertEqual(
                    screen.frame.maxX - (result.last?.maxX ?? 0), gap, accuracy: 1,
                    "\(screen.name) \(combination.name) right"
                )
                for (left, right) in zip(result, result.dropFirst()) {
                    XCTAssertEqual(right.minX - left.maxX, gap, accuracy: 0.5, "\(screen.name) \(combination.name) gap")
                }
            }
        }
    }

    func testEachColumnTakesItsShareOfTheSpaceAfterGaps() {
        for screen in screens {
            for combination in fullScreenCombinations {
                let strip = makeStrip(combination.shares, on: screen.frame)
                let result = frames(strip, on: screen.frame)

                for (index, share) in combination.shares.enumerated() {
                    XCTAssertEqual(
                        result[index].width, width(of: share, on: screen.frame), accuracy: 1,
                        "\(screen.name) \(combination.name) column \(index)"
                    )
                }
            }
        }
    }

    func testColumnsNeverOverlapAndNeverLeaveTheScreenWhenTheyFit() {
        for screen in screens {
            for combination in fullScreenCombinations {
                let strip = makeStrip(combination.shares, on: screen.frame)
                let result = frames(strip, on: screen.frame)

                for frame in result {
                    XCTAssertGreaterThanOrEqual(frame.minX, 0, "\(screen.name) \(combination.name)")
                    XCTAssertLessThanOrEqual(frame.maxX, screen.frame.maxX, "\(screen.name) \(combination.name)")
                    XCTAssertGreaterThanOrEqual(frame.minY, 0, "\(screen.name) \(combination.name)")
                    XCTAssertLessThanOrEqual(frame.maxY, screen.frame.maxY, "\(screen.name) \(combination.name)")
                }
                for (left, right) in zip(result, result.dropFirst()) {
                    XCTAssertFalse(left.intersects(right), "\(screen.name) \(combination.name)")
                }
            }
        }
    }

    func testEveryColumnIsInsetBySixAtTheTopAndBottom() {
        for screen in screens {
            let strip = makeStrip([0.5, 0.5], on: screen.frame)

            for frame in frames(strip, on: screen.frame) {
                XCTAssertEqual(frame.minY, gap, accuracy: 0.5, screen.name)
                XCTAssertEqual(screen.frame.maxY - frame.maxY, gap, accuracy: 0.5, screen.name)
            }
        }
    }

    // MARK: Columns that do not all fit

    func testTwoFullWidthColumnsScrollInsteadOfSharingTheScreen() {
        for screen in screens {
            let strip = makeStrip([1, 1], on: screen.frame)
            let result = frames(strip, on: screen.frame)

            XCTAssertEqual(result[0].width, screen.frame.width - 2 * gap, accuracy: 1, screen.name)
            XCTAssertGreaterThanOrEqual(result[1].minX, screen.frame.maxX - 1, "\(screen.name): second column is off screen")
        }
    }

    func testTheFirstTwoOfThreeHalfColumnsShareTheScreenAndTheThirdWaitsOffScreen() {
        for screen in screens {
            let strip = makeStrip([0.5, 0.5, 0.5], on: screen.frame)
            let result = frames(strip, on: screen.frame)

            XCTAssertEqual(result[0].width, width(of: 0.5, on: screen.frame), accuracy: 1, screen.name)
            XCTAssertEqual(result[1].minX - result[0].maxX, gap, accuracy: 0.5, screen.name)
            XCTAssertLessThanOrEqual(result[1].maxX, screen.frame.maxX, screen.name)
            XCTAssertGreaterThanOrEqual(result[2].minX, screen.frame.maxX - 1, "\(screen.name): third is parked")
        }
    }

    // MARK: A window that needs more than its share

    private func widen(_ strip: Strip, column index: Int, toAtLeast minimum: CGFloat) {
        strip.engine.updateWindowConstraints(
            for: strip.tokens[index],
            constraints: WindowSizeConstraints(
                minSize: CGSize(width: minimum, height: 1), maxSize: .zero, isFixed: false
            ),
            in: strip.workspaceId,
            motion: .disabled
        )
    }

    func testAMinimumWiderThanItsShareIsHonouredAndTheNeighbourMovesOverToMakeRoom() {
        for screen in screens {
            let strip = makeStrip([0.5, 0.5], on: screen.frame)
            let minimum = screen.frame.width * 0.62
            widen(strip, column: 0, toAtLeast: minimum)

            let result = frames(strip, on: screen.frame)

            XCTAssertGreaterThanOrEqual(result[0].width, minimum - 0.5, screen.name)
            XCTAssertEqual(result[1].minX - result[0].maxX, gap, accuracy: 0.5, "\(screen.name): the gap is kept")
            XCTAssertFalse(result[0].intersects(result[1]), screen.name)
        }
    }

    func testAMinimumWiderThanItsShareLeavesTheOtherColumnsAtTheirOwnWidth() {
        for screen in screens {
            let strip = makeStrip([0.5, 0.5], on: screen.frame)
            widen(strip, column: 0, toAtLeast: screen.frame.width * 0.62)

            let result = frames(strip, on: screen.frame)

            XCTAssertEqual(result[1].width, width(of: 0.5, on: screen.frame), accuracy: 1, screen.name)
        }
    }

    func testAMinimumNarrowerThanItsShareChangesNothing() {
        for screen in screens {
            let strip = makeStrip([0.5, 0.5], on: screen.frame)
            let before = frames(strip, on: screen.frame)

            widen(strip, column: 0, toAtLeast: 300)

            XCTAssertEqual(frames(strip, on: screen.frame), before, screen.name)
        }
    }

    func testAMinimumInTheMiddleOfThreeColumnsPushesOnlyTheColumnsAfterIt() {
        for screen in screens {
            let strip = makeStrip([third, third, third], on: screen.frame)
            let before = frames(strip, on: screen.frame)
            widen(strip, column: 1, toAtLeast: screen.frame.width * 0.45)

            let after = frames(strip, on: screen.frame)

            XCTAssertEqual(after[0], before[0], screen.name)
            XCTAssertEqual(after[1].minX, before[1].minX, accuracy: 0.5, screen.name)
            XCTAssertGreaterThan(after[1].width, before[1].width, screen.name)
            XCTAssertEqual(after[2].minX - after[1].maxX, gap, accuracy: 0.5, screen.name)
        }
    }
}
