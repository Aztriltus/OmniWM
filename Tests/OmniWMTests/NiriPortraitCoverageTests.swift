// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation
@testable import OmniWM
import XCTest

/// Settled coverage on a portrait screen. Edge pictures are gone (nothing is captured outside Overview), so a column
/// past the top of a screen with another display beside it is parked and does not count as covering.
final class NiriPortraitCoverageTests: NiriInteractionTestCase {
    private let sourceFrame = CGRect(x: 0, y: 0, width: 800, height: 600)
    private let scale: CGFloat = 2

    func testOnlyTheParkedMultiDisplayTopNeighborIsExcluded() {
        let disabled = input()
        let nativeSingleDisplay = input(hasOtherMonitor: false)
        let expectedTrailingOffset = -(sourceFrame.height - disabled.containerSpans[disabled.selectedIndex])

        XCTAssertEqual(NiriSettledCoverageEvaluator.bestOffset(for: disabled), expectedTrailingOffset)
        XCTAssertEqual(
            NiriSettledCoverageEvaluator.bestOffset(for: nativeSingleDisplay), nativeSingleDisplay.semanticOffset
        )
        let recovered = input(semanticOffset: expectedTrailingOffset)
        XCTAssertEqual(NiriSettledCoverageEvaluator.bestOffset(for: recovered), expectedTrailingOffset)
    }

    func testActiveOversizedColumnRemainsCounted() {
        let source = monitor(id: 100, frame: sourceFrame)
        let oversized = NiriSettledCoverageEvaluator.Input(
            containerSpans: [sourceFrame.height + sourceFrame.height / 2, sourceFrame.height / 2],
            selectedIndex: 0, activeIndex: 0, semanticOffset: 0, gap: 0, workingFrame: sourceFrame,
            sourceMonitor: source, monitors: [source, otherMonitor], orientation: .vertical, scale: scale
        )
        XCTAssertEqual(NiriSettledCoverageEvaluator.bestOffset(for: oversized), oversized.semanticOffset)
    }

    func testTopThresholdUsesFullDisplayAndOnePhysicalPixelBeyondItIsHidden() {
        let working = sourceFrame.insetBy(dx: 0, dy: sourceFrame.height / 10)
        let half = working.height / 2
        let upperSpan = sourceFrame.maxY - (working.minY + half)
        let touching = input(spans: [half, half, upperSpan], workingFrame: working)
        let crossing = input(spans: [half, half, upperSpan + 1 / scale], workingFrame: working)

        XCTAssertEqual(NiriSettledCoverageEvaluator.bestOffset(for: touching), touching.semanticOffset)
        XCTAssertEqual(NiriSettledCoverageEvaluator.bestOffset(for: crossing), -(working.height - half))
    }

    func testHorizontalCoverageKeepsTheOffset() {
        let horizontal = input(orientation: .horizontal)
        XCTAssertEqual(NiriSettledCoverageEvaluator.bestOffset(for: horizontal), horizontal.semanticOffset)
    }

    func testCommandTimeRecoveryMovesOffTheParkedTopNeighbor() {
        let engine = NiriLayoutEngine()
        let workspaceId = WorkspaceDescriptor.ID()
        let source = nativeMonitor(id: 100, frame: sourceFrame)
        let other = nativeMonitor(id: 101, frame: otherMonitor.frame)
        _ = engine.ensureMonitor(for: source.id, monitor: source, orientation: .vertical)
        _ = engine.ensureMonitor(for: other.id, monitor: other, orientation: .horizontal)
        let spans = [sourceFrame.height / 2, sourceFrame.height / 2, sourceFrame.height]
        var nodes: [NiriWindow] = []
        for index in spans.indices {
            nodes.append(addWindow(engine, pid: 10_300, windowId: index + 1, to: workspaceId, after: nodes.last))
        }
        engine.moveWorkspace(workspaceId, to: source.id, monitor: source)
        for (column, span) in zip(engine.columns(in: workspaceId), spans) {
            column.height = .fixed(span)
            column.cachedHeight = span
        }
        let selectedIndex = 1
        var state = ViewportState(activeColumnIndex: selectedIndex, selectedNodeId: nodes[selectedIndex].id)
        let context = NiriInteractionContext(
            workspaceId: workspaceId, motion: .disabled, workingFrame: sourceFrame, gaps: 0, orientation: .vertical
        )
        XCTAssertTrue(engine.recoverSettledCoverage(context: context, state: &state))
        XCTAssertEqual(state.viewOffset, -(sourceFrame.height - spans[selectedIndex]))
    }

    private func input(
        hasOtherMonitor: Bool = true,
        semanticOffset: CGFloat = 0,
        spans: [CGFloat]? = nil,
        workingFrame: CGRect? = nil,
        orientation: Monitor.Orientation = .vertical
    ) -> NiriSettledCoverageEvaluator.Input {
        let source = monitor(id: 100, frame: sourceFrame)
        let span = orientation == .vertical ? sourceFrame.height : sourceFrame.width
        return NiriSettledCoverageEvaluator.Input(
            containerSpans: spans ?? [span / 2, span / 2, span], selectedIndex: 1, activeIndex: 1,
            semanticOffset: semanticOffset, gap: 0, workingFrame: workingFrame ?? sourceFrame,
            sourceMonitor: source, monitors: hasOtherMonitor ? [source, otherMonitor] : [source],
            orientation: orientation, scale: scale
        )
    }

    private var otherMonitor: HiddenPlacementMonitorContext {
        monitor(
            id: 101,
            frame: sourceFrame.offsetBy(dx: sourceFrame.width * 2, dy: sourceFrame.height * 2)
        )
    }

    private func monitor(id: UInt32, frame: CGRect) -> HiddenPlacementMonitorContext {
        HiddenPlacementMonitorContext(id: .init(displayId: id), frame: frame, visibleFrame: frame)
    }

    private func nativeMonitor(id: UInt32, frame: CGRect) -> Monitor {
        Monitor(
            id: .init(displayId: id), displayId: id, frame: frame, visibleFrame: frame,
            hasNotch: false, name: "Coverage"
        )
    }
}
