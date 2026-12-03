// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// Every shortcut that changes the arrangement is one undo step, and redo puts it back. Each action runs the
/// engine call the shortcut handler runs, between the same snapshot and record the handler wraps it in.
@MainActor
final class ShortcutUndoRedoTests: XCTestCase {
    /// Three windows in columns of a third: [1] [2] [3]. Window 2 is the one acted on, so it has a neighbour on
    /// each side; window 1 or 3 is used where an edge is wanted.
    private func makeFixture() -> StripFixture {
        let fixture = StripFixture(shares: [1.0 / 3, 1.0 / 3, 1.0 / 3])
        fixture.focus(2)
        return fixture
    }

    /// Runs `action` on `number`, recording it as the handler does. Returns whether the engine did anything.
    @discardableResult
    private func perform(_ action: ShortcutAction, on number: Int, in fixture: StripFixture) -> Bool {
        let before = fixture.engine.layoutSnapshot(in: fixture.workspaceId, focused: nil)
        let window = fixture.window(number)
        let column = fixture.column(of: number)
        var changed = true
        switch action {
        case .moveLeft:
            changed = fixture.engine.shortcutMoveSideways(
                window, direction: .left, context: fixture.context, state: &fixture.state
            ) != nil
        case .moveRight:
            changed = fixture.engine.shortcutMoveSideways(
                window, direction: .right, context: fixture.context, state: &fixture.state
            ) != nil
        case .moveUp:
            changed = fixture.engine.shortcutMoveVertically(
                window, direction: .up, context: fixture.context, state: &fixture.state
            ) != nil
        case .moveDown:
            changed = fixture.engine.shortcutMoveVertically(
                window, direction: .down, context: fixture.context, state: &fixture.state
            ) != nil
        case .wider:
            changed = fixture.engine.stepContainerPrimarySpan(
                column, wider: true, context: fixture.context, state: &fixture.state
            )
        case .narrower:
            changed = fixture.engine.stepContainerPrimarySpan(
                column, wider: false, context: fixture.context, state: &fixture.state
            )
        case .fullWidth:
            fixture.engine.toggleContainerFullPrimarySpan(column, context: fixture.context, state: &fixture.state)
        case .tabs:
            changed = fixture.engine.toggleColumnTabbed(
                column, in: fixture.workspaceId, motion: .disabled, orientation: .horizontal
            )
        case .fullscreen,
             .float,
             .overview,
             .undo,
             .redo:
            XCTFail("\(action) does not record an undo step")
        }
        fixture.engine.recordLayoutChange(in: fixture.workspaceId, since: before)
        return changed
    }

    private func undo(_ fixture: StripFixture) -> Bool {
        fixture.engine.stepLayoutHistory(.undo, in: fixture.workspaceId, focused: nil) != nil
    }

    private func redo(_ fixture: StripFixture) -> Bool {
        fixture.engine.stepLayoutHistory(.redo, in: fixture.workspaceId, focused: nil) != nil
    }

    /// A strip in which `action` does something, with the window to act on.
    private func fixture(for action: ShortcutAction) -> (fixture: StripFixture, window: Int) {
        let fixture = makeFixture()
        switch action {
        case .narrower:
            // Needs a column wider than the narrowest width.
            fixture.column(of: 2).width = .proportion(0.5)
            return (fixture, 2)
        case .tabs:
            // Tabs only change the look of a column with several windows.
            let target = fixture.column(of: 1)
            let source = fixture.column(of: 2)
            target.insertChild(fixture.window(2), at: target.windowNodes.count)
            if source.windowNodes.isEmpty { source.remove() }
            return (fixture, 1)
        default:
            return (fixture, 2)
        }
    }

    private var recorded: [ShortcutAction] {
        ShortcutAction.allCases.filter { CommandHandler.recordsLayoutChange($0) }
    }

    func testTheActionsThatChangeTheArrangementAreExactlyTheEightThatAreRecorded() {
        XCTAssertEqual(Set(recorded), [.moveLeft, .moveRight, .moveUp, .moveDown, .wider, .narrower, .fullWidth, .tabs])
    }

    func testEachRecordedActionActuallyChangesTheArrangement() {
        for action in recorded {
            let (fixture, number) = fixture(for: action)
            let before = fixture.snapshot()

            XCTAssertTrue(perform(action, on: number, in: fixture), "\(action) did nothing")

            XCTAssertFalse(fixture.snapshot().hasSameLayout(as: before), "\(action) changed nothing")
        }
    }

    func testEachRecordedActionIsExactlyOneUndoStep() {
        for action in recorded {
            let (fixture, number) = fixture(for: action)
            let before = fixture.snapshot()
            perform(action, on: number, in: fixture)

            XCTAssertTrue(undo(fixture), "\(action): first undo")

            XCTAssertTrue(fixture.snapshot().hasSameLayout(as: before), "\(action): undo restores the arrangement")
            XCTAssertFalse(undo(fixture), "\(action): there is no second step")
        }
    }

    func testRedoReappliesEachRecordedActionExactlyOnce() {
        for action in recorded {
            let (fixture, number) = fixture(for: action)
            perform(action, on: number, in: fixture)
            let after = fixture.snapshot()
            XCTAssertTrue(undo(fixture), "\(action): undo")

            XCTAssertTrue(redo(fixture), "\(action): redo")

            XCTAssertTrue(fixture.snapshot().hasSameLayout(as: after), "\(action): redo restores the result")
            XCTAssertFalse(redo(fixture), "\(action): nothing more to redo")
        }
    }

    func testUndoAndRedoCanBeRepeatedWithoutDrift() {
        for action in recorded {
            let (fixture, number) = fixture(for: action)
            let before = fixture.snapshot()
            perform(action, on: number, in: fixture)
            let after = fixture.snapshot()

            for _ in 0 ..< 3 {
                XCTAssertTrue(undo(fixture), "\(action)")
                XCTAssertTrue(fixture.snapshot().hasSameLayout(as: before), "\(action)")
                XCTAssertTrue(redo(fixture), "\(action)")
                XCTAssertTrue(fixture.snapshot().hasSameLayout(as: after), "\(action)")
            }
        }
    }

    // MARK: Several steps

    func testSeveralActionsUndoOneAtATimeInReverseOrder() {
        let fixture = makeFixture()
        let start = fixture.snapshot()
        perform(.wider, on: 2, in: fixture)
        let afterWider = fixture.snapshot()
        perform(.moveRight, on: 2, in: fixture)
        let afterMove = fixture.snapshot()
        perform(.fullWidth, on: 2, in: fixture)

        XCTAssertTrue(undo(fixture))
        XCTAssertTrue(fixture.snapshot().hasSameLayout(as: afterMove))
        XCTAssertTrue(undo(fixture))
        XCTAssertTrue(fixture.snapshot().hasSameLayout(as: afterWider))
        XCTAssertTrue(undo(fixture))
        XCTAssertTrue(fixture.snapshot().hasSameLayout(as: start))
        XCTAssertFalse(undo(fixture))
    }

    func testTheArrangementAfterAnUndoStepsMovesTheWindowsBackToTheirColumns() {
        let fixture = makeFixture()
        perform(.moveRight, on: 2, in: fixture)
        XCTAssertEqual(fixture.arrangement, [[1], [3], [2]])

        XCTAssertTrue(undo(fixture))

        XCTAssertEqual(fixture.arrangement, [[1], [2], [3]])
        XCTAssertTrue(redo(fixture))
        XCTAssertEqual(fixture.arrangement, [[1], [3], [2]])
    }

    func testANewActionAfterAnUndoDiscardsWhatCouldHaveBeenRedone() {
        let fixture = makeFixture()
        perform(.moveRight, on: 2, in: fixture)
        XCTAssertTrue(undo(fixture))

        perform(.wider, on: 2, in: fixture)

        XCTAssertFalse(redo(fixture))
    }

    // MARK: Actions that change nothing leave no step

    func testAMoveAgainstTheEndOfTheStripIsNotAnUndoStep() {
        let fixture = makeFixture()

        XCTAssertFalse(perform(.moveLeft, on: 1, in: fixture))
        XCTAssertFalse(perform(.moveRight, on: 3, in: fixture))

        XCTAssertFalse(undo(fixture))
    }

    func testSteppingNarrowerOnTheNarrowestWidthIsNotAnUndoStep() {
        let fixture = makeFixture()

        XCTAssertFalse(perform(.narrower, on: 2, in: fixture))

        XCTAssertFalse(undo(fixture))
    }

    func testSteppingWiderOnAFullWidthColumnIsNotAnUndoStep() {
        let fixture = makeFixture()
        fixture.column(of: 2).width = .proportion(1)

        XCTAssertFalse(perform(.wider, on: 2, in: fixture))

        XCTAssertFalse(undo(fixture))
    }

    // MARK: Actions that are not undo steps

    func testFullscreenFloatOverviewAndUndoRedoThemselvesAreNotRecorded() {
        let notRecorded = ShortcutAction.allCases.filter { !CommandHandler.recordsLayoutChange($0) }

        XCTAssertEqual(Set(notRecorded), [.fullscreen, .float, .overview, .undo, .redo])
    }

    // MARK: Widths that are no longer on offer

    func testUndoIsForgottenWhenTheScreensWidthsChange() {
        let fixture = StripFixture(shares: [1.0 / 3, 1.0 / 3], profile: .testing([2, 3, 4]))
        perform(.wider, on: 1, in: fixture)
        let widthsBefore = fixture.engine.offeredWidthsByWorkspace()

        fixture.engine.screenProfile = .testing([2, 3])

        XCTAssertTrue(fixture.engine.clearLayoutHistoryWhereWidthsChanged(from: widthsBefore))
        XCTAssertFalse(undo(fixture))
        XCTAssertFalse(redo(fixture))
    }

    func testUndoIsKeptWhenTheScreensWidthsStaySame() {
        let fixture = StripFixture(shares: [1.0 / 3, 1.0 / 3], profile: .testing([2, 3]))
        perform(.wider, on: 1, in: fixture)
        let widthsBefore = fixture.engine.offeredWidthsByWorkspace()

        XCTAssertFalse(fixture.engine.clearLayoutHistoryWhereWidthsChanged(from: widthsBefore))

        XCTAssertTrue(undo(fixture))
    }
}
