// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation
@testable import OmniWM
import XCTest

/// The remembered shape of the desktop tile: the model, its file, and how a fresh engine uses it. Pure logic: no
/// controller, no window, no capture.
@MainActor
final class DesktopTileMemoryTests: XCTestCase {
    private func decodeState(_ json: String) throws -> RuntimeState {
        try JSONDecoder().decode(RuntimeState.self, from: Data(json.utf8))
    }

    private func entry(_ numerator: Int, _ denominator: Int, full: Bool = false, at position: DesktopTileMemory.Position = .first)
        -> DesktopTileMemory.Entry
    {
        DesktopTileMemory.Entry(width: ScreenFraction(numerator, denominator), isFullWidth: full, position: position)
    }

    // MARK: Shape and tolerant read

    func testTheFileHoldsOneEntryPerKindWithTheWidthAsAnExactShare() throws {
        var memory = DesktopTileMemory()
        memory[.external] = entry(1, 2)
        memory[.laptop] = entry(1, 1, full: true, at: .last)
        let state = RuntimeState(desktopTile: memory)

        let data = try JSONEncoder().encode(state)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let tile = try XCTUnwrap(object["desktopTile"] as? [String: [String: Any]])

        XCTAssertEqual(Set(tile.keys), ["external", "laptop"])
        XCTAssertEqual(tile["external"]?["width"] as? String, "1/2")
        XCTAssertEqual(tile["external"]?["fullWidth"] as? Bool, false)
        XCTAssertEqual(tile["external"]?["position"] as? String, "first")
        XCTAssertEqual(tile["laptop"]?["width"] as? String, "1")
        XCTAssertEqual(tile["laptop"]?["position"] as? String, "last")
        XCTAssertEqual(try JSONDecoder().decode(RuntimeState.self, from: data), state)
    }

    func testAMissingEntryOrAMissingKeyReadsAsNothingRemembered() throws {
        XCTAssertNil(try decodeState("{}").desktopTile)
        XCTAssertTrue(try XCTUnwrap(decodeState(#"{"desktopTile":{}}"#).desktopTile).isEmpty)
    }

    func testMalformedDataIsLeftOutAndNeverLosesTheRestOfTheState() throws {
        for json in [
            #"{"desktopTile":"wide","screenRecordingPromptDeclined":true}"#,
            #"{"desktopTile":[1,2],"screenRecordingPromptDeclined":true}"#,
            #"{"desktopTile":{"external":5},"screenRecordingPromptDeclined":true}"#,
            #"{"desktopTile":{"external":{"width":"wide"}},"screenRecordingPromptDeclined":true}"#,
            #"{"desktopTile":{"external":{"width":"3/2"}},"screenRecordingPromptDeclined":true}"#,
            #"{"desktopTile":{"external":{"width":0.5}},"screenRecordingPromptDeclined":true}"#,
            #"{"desktopTile":{"external":{}},"screenRecordingPromptDeclined":true}"#,
        ] {
            let state = try decodeState(json)
            XCTAssertEqual(state.screenRecordingPromptDeclined, true, json)
            XCTAssertTrue(state.desktopTile?.isEmpty ?? true, json)
        }
    }

    func testOneBadEntryDoesNotTakeTheOthersWithIt() throws {
        let state = try decodeState(
            #"{"desktopTile":{"laptop":{"width":"nope"},"external":{"width":"1/3"},"large":{"width":"1/2"}}}"#
        )

        XCTAssertNil(state.desktopTile?[.laptop])
        XCTAssertEqual(state.desktopTile?[.external]?.width, ScreenFraction(1, 3))
        XCTAssertEqual(state.desktopTile?[.large]?.width, ScreenFraction(1, 2))
    }

    func testUnknownKeysAndUnknownValuesAreIgnored() throws {
        let state = try decodeState(
            #"{"future":1,"desktopTile":{"tablet":{"width":"1/2"},"external":{"width":"1/2","colour":"red","position":"middle","fullWidth":"yes"}}}"#
        )

        let remembered = try XCTUnwrap(state.desktopTile?[.external])
        XCTAssertEqual(remembered, entry(1, 2), "an unknown position reads as first, a wrong fullWidth as off")
        XCTAssertEqual(state.desktopTile?.entries.count, 1)
    }

    // MARK: Where a tile starts

    func testNothingRememberedStartsTheTileAtTheScreensOpeningWidthNotItsNarrowest() {
        let profile = ScreenProfile(kind: .external)

        let start = DesktopTileMemory().start(for: profile)

        XCTAssertEqual(start, DesktopTileMemory.Start(width: ScreenFraction(1, 2), isFullWidth: false, position: .first))
        XCTAssertNotEqual(start.width, profile.widths.first)
    }

    func testARememberedWidthThatIsStillOfferedIsUsedAsItIs() {
        var memory = DesktopTileMemory()
        memory[.external] = entry(2, 3, full: true, at: .last)

        let start = memory.start(for: ScreenProfile(kind: .external))

        XCTAssertEqual(start, DesktopTileMemory.Start(width: ScreenFraction(2, 3), isFullWidth: true, position: .last))
    }

    func testARememberedWidthThatIsNotOfferedAnyMoreFallsToTheNearestOne() {
        var memory = DesktopTileMemory()
        memory[.external] = entry(1, 4)

        XCTAssertEqual(memory.start(for: ScreenProfile(kind: .external)).width, ScreenFraction(1, 3))
        memory[.external] = entry(3, 4)
        XCTAssertEqual(memory.start(for: ScreenProfile(kind: .external)).width, ScreenFraction(2, 3))
    }

    func testEachKindOfScreenKeepsItsOwnWidth() {
        var memory = DesktopTileMemory()
        memory[.laptop] = entry(1, 2)

        XCTAssertEqual(memory.start(for: ScreenProfile(kind: .laptop)).width, ScreenFraction(1, 2))
        XCTAssertEqual(memory.start(for: ScreenProfile(kind: .large)).width, ScreenKind.large.defaultOpeningWidth)
    }

    // MARK: The state file

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("zmniwm-tile-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }

    func testTheMemoryWrittenByOneRunIsReadByTheNext() async throws {
        let directory = try temporaryDirectory()
        let store = RuntimeStateStore(directory: directory, deferSaves: false, desktopTileSaveDelay: .milliseconds(10))
        var memory = DesktopTileMemory()
        memory[.external] = entry(1, 2)
        memory[.large] = entry(1, 3, at: .last)

        store.desktopTileMemory = memory
        try await Task.sleep(for: .milliseconds(300))

        let reloaded = RuntimeStateStore(directory: directory, deferSaves: false)
        XCTAssertEqual(reloaded.desktopTileMemory, memory)
        let text = try String(contentsOf: store.fileURL, encoding: .utf8)
        XCTAssertTrue(text.contains("1/2") || text.contains("1\\/2"), text)
    }

    func testAMalformedFileReadsAsNothingRememberedAndDoesNotCrash() throws {
        let directory = try temporaryDirectory()
        try Data("{ not json".utf8).write(to: directory.appendingPathComponent(RuntimeStateStore.fileName))

        let store = RuntimeStateStore(directory: directory, deferSaves: false)

        XCTAssertTrue(store.desktopTileMemory.isEmpty)
    }

    private final class WriteLog: @unchecked Sendable {
        private let lock = NSLock()
        private var states: [RuntimeState] = []

        func record(_ state: RuntimeState) {
            lock.lock()
            states.append(state)
            lock.unlock()
        }

        var writes: [RuntimeState] {
            lock.lock()
            defer { lock.unlock() }
            return states
        }
    }

    func testABurstOfChangesIsWrittenOnceWithTheLastOne() async throws {
        let log = WriteLog()
        let store = RuntimeStateStore(
            directory: try temporaryDirectory(),
            desktopTileSaveDelay: .milliseconds(150),
            writeState: { state, _ in log.record(state) }
        )

        for (numerator, denominator) in [(1, 3), (1, 2), (2, 3)] {
            var memory = store.desktopTileMemory
            memory[.external] = entry(numerator, denominator)
            store.desktopTileMemory = memory
            try await Task.sleep(for: .milliseconds(30))
        }
        XCTAssertEqual(log.writes.count, 0, "nothing is written while the changes keep coming")
        try await Task.sleep(for: .milliseconds(600))

        XCTAssertEqual(log.writes.count, 1)
        XCTAssertEqual(log.writes.first?.desktopTile?[.external]?.width, ScreenFraction(2, 3))
    }

    func testChangingNothingWritesNothing() async throws {
        let log = WriteLog()
        let store = RuntimeStateStore(
            directory: try temporaryDirectory(),
            desktopTileSaveDelay: .milliseconds(20),
            writeState: { state, _ in log.record(state) }
        )

        store.desktopTileMemory = DesktopTileMemory()
        try await Task.sleep(for: .milliseconds(200))

        XCTAssertEqual(log.writes.count, 0)
    }

    func testQuittingBeforeTheDelayStillWritesTheLastChange() throws {
        let log = WriteLog()
        let store = RuntimeStateStore(
            directory: try temporaryDirectory(),
            desktopTileSaveDelay: .seconds(60),
            writeState: { state, _ in log.record(state) }
        )
        var memory = DesktopTileMemory()
        memory[.laptop] = entry(1, 2)

        store.desktopTileMemory = memory
        store.flushNow()

        XCTAssertEqual(log.writes.count, 1)
        XCTAssertEqual(log.writes.first?.desktopTile, memory)
    }
}

/// How a fresh engine gives the tile its width, and when it reports a change worth remembering.
@MainActor
final class NiriDesktopTileMemoryTests: XCTestCase {
    private let workspaceId = WorkspaceDescriptor.ID()
    private let workingFrame = CGRect(x: 0, y: 0, width: 3_000, height: 1_000)
    private let gap: CGFloat = 12
    private let external = Monitor.stub(displayId: 1, width: 2_560, uuid: "11111111-1111-1111-1111-111111111111")
    private let laptop = Monitor.stub(displayId: 2, width: 1_512, uuid: "22222222-2222-2222-2222-222222222222")
    private let large = Monitor.stub(displayId: 3, width: 3_840, uuid: "33333333-3333-3333-3333-333333333333")
    private lazy var engine = NiriLayoutEngine()
    private var arrangements = ScreenArrangementMemory()
    private var current: Monitor?
    private var changes: [DesktopTileMemory] = []

    private var tile: NiriContainer? {
        engine.desktopTile(in: workspaceId)
    }

    private func token(_ id: Int) -> WindowToken {
        WindowToken(pid: 7, windowId: id)
    }

    private func order() -> [[Int]] {
        engine.columns(in: workspaceId).map { column in
            let ids = column.windowNodes.map(\.token.windowId)
            return column.isDesktopTile ? [-1] + ids : ids
        }
    }

    private func sync(_ ids: [Int]) {
        engine.syncWindows(ids.map(token), in: workspaceId, selectedNodeId: nil, desktopTileMembers: [:])
    }

    private var context: NiriInteractionContext {
        NiriInteractionContext(
            workspaceId: workspaceId, motion: .disabled, workingFrame: workingFrame, gaps: gap, orientation: .horizontal
        )
    }

    private func profile(of monitor: Monitor) -> ScreenProfile {
        switch monitor.id {
        case laptop.id: ScreenProfile(kind: .laptop)
        case large.id: ScreenProfile(kind: .large)
        default: ScreenProfile(kind: .external)
        }
    }

    /// The engine as the app has it after launch: every screen known with its profile; `remembering` is what the
    /// state file held.
    private func prepare(remembering memory: DesktopTileMemory = DesktopTileMemory()) {
        engine.isMutationSanctioned = true
        engine.desktopTileMemory = memory
        engine.onDesktopTileMemoryChange = { [unowned self] in changes.append($0) }
        for monitor in [external, laptop, large] {
            _ = engine.ensureMonitor(for: monitor.id, monitor: monitor, orientation: .horizontal)
            var settings = engine.globalResolvedSettings()
            settings.screenProfile = profile(of: monitor)
            engine.updateMonitorSettings(settings, for: monitor.id)
        }
    }

    private func assign(to monitor: Monitor) {
        engine.syncWorkspaceAssignments(
            [(workspaceId: workspaceId, monitor: monitor)], orientations: [monitor.id: .horizontal]
        )
        current = monitor
    }

    private func switchScreen(to monitor: Monitor) {
        let departure = arrangements.depart(
            from: current.flatMap(ScreenIdentity.init(monitor:)), engine: engine, workspaceId: workspaceId, focused: nil
        )
        assign(to: monitor)
        _ = arrangements.arrive(departure, on: ScreenIdentity(monitor: monitor), engine: engine)
    }

    private func memory(_ kind: ScreenKind, _ entry: DesktopTileMemory.Entry) -> DesktopTileMemory {
        var memory = DesktopTileMemory()
        memory[kind] = entry
        return memory
    }

    private func share(_ fraction: ScreenFraction) -> ProportionalSize {
        .proportion(CGFloat(fraction.value))
    }

    // MARK: A new tile

    func testWithNothingRememberedANewTileIsAtTheOpeningWidthAndFirst() {
        prepare()
        assign(to: external)
        sync([1, 2])

        XCTAssertEqual(order(), [[-1], [1], [2]])
        XCTAssertEqual(tile?.width, share(ScreenFraction(1, 2)))
        XCTAssertEqual(tile?.presetWidthIdx, ScreenProfile(kind: .external).index(of: 0.5))
        XCTAssertFalse(tile?.isFullWidth ?? true)
    }

    func testARememberedWidthIsAppliedWhenTheTileIsMade() {
        prepare(remembering: memory(.external, DesktopTileMemory.Entry(width: ScreenFraction(2, 3))))
        assign(to: external)
        sync([1, 2])

        XCTAssertEqual(tile?.width, share(ScreenFraction(2, 3)))
        XCTAssertEqual(tile?.presetWidthIdx, ScreenProfile(kind: .external).index(of: 2.0 / 3.0))
    }

    func testARememberedWidthThatIsNotOfferedBecomesTheNearestOffered() {
        prepare(remembering: memory(.external, DesktopTileMemory.Entry(width: ScreenFraction(1, 4))))
        assign(to: external)
        sync([])

        XCTAssertEqual(tile?.width, share(ScreenFraction(1, 3)))
    }

    func testFullWidthAndTheEndOfTheStripAreRemembered() {
        prepare(remembering: memory(
            .external, DesktopTileMemory.Entry(width: ScreenFraction(1, 2), isFullWidth: true, position: .last)
        ))
        assign(to: external)
        sync([1, 2])

        XCTAssertEqual(order(), [[1], [2], [-1]])
        XCTAssertTrue(tile?.isFullWidth ?? false)
        XCTAssertEqual(tile?.savedWidth, share(ScreenFraction(1, 2)), "full width steps back to the remembered width")
    }

    func testRememberedWidthsDoNotCrossKindsOfScreen() {
        prepare(remembering: memory(.laptop, DesktopTileMemory.Entry(width: ScreenFraction(1, 3))))
        assign(to: external)
        sync([])

        XCTAssertEqual(tile?.width, share(ScreenFraction(1, 2)))
    }

    func testTheRememberedWidthIsInPlaceBeforeTheFirstLayoutAndStaysThroughIt() throws {
        prepare(remembering: memory(.external, DesktopTileMemory.Entry(width: ScreenFraction(2, 3))))
        assign(to: external)
        sync([1])

        let frames = engine.calculateLayout(
            state: ViewportState(),
            workspaceId: workspaceId,
            monitorFrame: workingFrame,
            gaps: (horizontal: gap, vertical: gap),
            scale: 1,
            orientation: .horizontal
        )
        _ = frames

        let rect = try XCTUnwrap(tile?.frame)
        XCTAssertEqual(rect.width, (workingFrame.width - gap) * (2.0 / 3.0) - gap, accuracy: 1)
    }

    // MARK: A tile made before its screen was known (launch)

    func testATileMadeBeforeItsScreenIsKnownTakesTheRememberedWidthOfTheScreenWhenItIs() {
        // The fallback profile is External's; the strip turns out to be on the laptop.
        prepare(remembering: memory(.laptop, DesktopTileMemory.Entry(width: ScreenFraction(1, 3))))
        engine.ensureDesktopTile(in: workspaceId)
        XCTAssertEqual(tile?.width, share(ScreenFraction(1, 2)), "the fallback's start, since nothing is remembered for it")
        XCTAssertNotNil(tile?.desktopTileInitialShare)

        assign(to: laptop)

        XCTAssertEqual(tile?.width, share(ScreenFraction(1, 3)))
        XCTAssertNil(tile?.desktopTileInitialShare, "aligned once")
    }

    func testATileMadeBeforeItsScreenIsKnownTakesTheOpeningWidthOfTheScreenWhenNothingIsRemembered() {
        prepare()
        engine.ensureDesktopTile(in: workspaceId)

        assign(to: laptop)

        XCTAssertEqual(tile?.width, share(ScreenKind.laptop.defaultOpeningWidth))
    }

    func testATileTheUserResizedBeforeTheScreenWasKnownIsLeftAlone() {
        prepare(remembering: memory(.laptop, DesktopTileMemory.Entry(width: ScreenFraction(1, 3))))
        engine.ensureDesktopTile(in: workspaceId)
        tile?.width = share(ScreenFraction(2, 3))

        assign(to: laptop)

        XCTAssertEqual(tile?.width, share(ScreenFraction(2, 3)))
    }

    // MARK: A screen's arrangement from this run wins

    func testAScreenWithAnArrangementFromThisRunKeepsItsTileWidthWhateverIsRemembered() {
        prepare(remembering: memory(.laptop, DesktopTileMemory.Entry(width: ScreenFraction(1, 3))))
        assign(to: large)
        sync([1, 2])
        // First use of the laptop this run: the remembered width.
        switchScreen(to: laptop)
        XCTAssertEqual(tile?.width, share(ScreenFraction(1, 3)))
        // The user widens it on the laptop, goes away and comes back: that arrangement, not the remembered width.
        tile?.width = share(ScreenFraction(1, 2))
        switchScreen(to: large)
        switchScreen(to: laptop)

        XCTAssertEqual(tile?.width, share(ScreenFraction(1, 2)))
    }

    func testFirstUseOfAScreenThisRunStartsItsTileAtTheRememberedWidthNotTheOneCarriedOver() {
        prepare(remembering: memory(.laptop, DesktopTileMemory.Entry(width: ScreenFraction(1, 3))))
        assign(to: large)
        sync([1, 2])
        tile?.width = share(ScreenFraction(1, 2))

        switchScreen(to: laptop)

        XCTAssertEqual(tile?.width, share(ScreenFraction(1, 3)))
    }

    func testFirstUseOfAScreenWithNothingRememberedStillCarriesTheTilesWidthOver() {
        prepare()
        assign(to: large)
        sync([1, 2])
        tile?.width = share(ScreenFraction(1, 2))

        switchScreen(to: laptop)

        XCTAssertEqual(tile?.width, share(ScreenFraction(1, 2)))
    }

    func testAnArrangementOfTheScreenHeldThisRunBeatsTheRememberedWidthWhenDerived() {
        let profile = ScreenProfile(kind: .laptop)
        var snapshot = NiriLayoutSnapshot(columns: [], manualWidthColumnCount: nil, manualHeightColumnCount: nil, focused: nil)
        engine.isMutationSanctioned = true
        engine.ensureDesktopTile(in: workspaceId)
        snapshot = engine.layoutSnapshot(in: workspaceId, focused: nil) ?? snapshot
        let remembered = DesktopTileMemory.Entry(width: ScreenFraction(1, 3))

        let fromMemory = ScreenArrangement.derived(from: snapshot, for: profile, rememberedTile: remembered)
        let fromSaved = ScreenArrangement.derived(
            from: snapshot, for: profile, savedTile: snapshot.columns.first, rememberedTile: remembered
        )

        XCTAssertEqual(fromMemory.columns.first?.sizing.sizing.width, share(ScreenFraction(1, 3)))
        XCTAssertEqual(fromSaved.columns.first?.sizing.sizing.width, snapshot.columns.first?.sizing.sizing.width)
        XCTAssertNotEqual(fromSaved.columns.first?.sizing.sizing.width, share(ScreenFraction(1, 3)))
    }

    // MARK: What is reported

    func testAFreshTileAndAnUntouchedTileReportNothing() {
        prepare(remembering: memory(.external, DesktopTileMemory.Entry(width: ScreenFraction(2, 3))))
        assign(to: external)
        sync([1, 2])

        engine.observeDesktopTile()
        engine.observeDesktopTile()

        XCTAssertTrue(changes.isEmpty)
    }

    func testAWidthStepIsReportedForTheKindOfScreenOnce() {
        prepare()
        assign(to: external)
        sync([1, 2])
        engine.observeDesktopTile()
        var state = ViewportState()

        XCTAssertTrue(engine.stepContainerPrimarySpan(tile!, wider: true, context: context, state: &state))
        engine.observeDesktopTile()
        engine.observeDesktopTile()

        XCTAssertEqual(changes.count, 1)
        XCTAssertEqual(
            engine.desktopTileMemory[.external],
            DesktopTileMemory.Entry(width: ScreenFraction(2, 3), isFullWidth: false, position: .first)
        )
        XCTAssertEqual(changes.last, engine.desktopTileMemory)
        XCTAssertNil(engine.desktopTileMemory[.laptop])
    }

    func testFullWidthIsReportedWithTheWidthItReturnsTo() {
        prepare()
        assign(to: external)
        sync([1])
        engine.observeDesktopTile()
        var state = ViewportState()

        engine.toggleContainerFullPrimarySpan(tile!, context: context, state: &state)
        engine.observeDesktopTile()

        XCTAssertEqual(
            engine.desktopTileMemory[.external],
            DesktopTileMemory.Entry(width: ScreenFraction(1, 2), isFullWidth: true, position: .first)
        )
    }

    func testMovingTheTileToTheEndOfTheStripIsReportedAndAnyOtherPlaceReadsAsFirst() {
        prepare()
        assign(to: external)
        sync([1, 2])
        engine.observeDesktopTile()
        var state = ViewportState()

        XCTAssertTrue(engine.moveColumn(tile!, direction: .right, context: context, state: &state))
        engine.observeDesktopTile()
        XCTAssertEqual(order(), [[1], [-1], [2]])
        XCTAssertTrue(changes.isEmpty, "in the middle it still reads as first, which is what was remembered")

        XCTAssertTrue(engine.moveColumn(tile!, direction: .right, context: context, state: &state))
        engine.observeDesktopTile()

        XCTAssertEqual(order(), [[1], [2], [-1]])
        XCTAssertEqual(engine.desktopTileMemory[.external]?.position, .last)
        XCTAssertEqual(changes.count, 1)
    }

    func testAWidthBetweenTheScreensWidthsIsNotReported() {
        prepare()
        assign(to: external)
        sync([1])
        engine.observeDesktopTile()

        tile?.width = .proportion(0.41)
        engine.observeDesktopTile()

        XCTAssertTrue(changes.isEmpty)
        tile?.width = share(ScreenFraction(1, 3))
        engine.observeDesktopTile()
        XCTAssertEqual(engine.desktopTileMemory[.external]?.width, ScreenFraction(1, 3))
    }

    func testNothingIsReportedWhileTheStripIsBeingDragged() {
        prepare()
        assign(to: external)
        sync([1])
        engine.observeDesktopTile()
        var state = ViewportState()
        XCTAssertTrue(engine.stepContainerPrimarySpan(tile!, wider: true, context: context, state: &state))
        engine.interactiveResize = InteractiveResize(
            windowId: tile!.id,
            workspaceId: workspaceId,
            originalContainerSpan: nil,
            originalWindowBaseline: nil,
            edges: .right,
            startMouseLocation: .zero,
            columnIndex: 0,
            orientation: .horizontal,
            originalViewOffset: nil
        )

        engine.observeDesktopTile()
        XCTAssertTrue(changes.isEmpty)

        engine.interactiveResize = nil
        engine.observeDesktopTile()
        XCTAssertEqual(changes.count, 1)
    }

    func testAScreenSwitchIsNotTakenForTheUsersChoice() {
        prepare()
        assign(to: large)
        sync([1, 2])
        engine.observeDesktopTile()
        var state = ViewportState()
        XCTAssertTrue(engine.stepContainerPrimarySpan(tile!, wider: true, context: context, state: &state))
        engine.observeDesktopTile()
        XCTAssertEqual(changes.count, 1)

        switchScreen(to: laptop)
        engine.observeDesktopTile()
        switchScreen(to: large)
        engine.observeDesktopTile()

        XCTAssertEqual(changes.count, 1)
        XCTAssertNil(engine.desktopTileMemory[.laptop])
    }

    func testChangingTheScreensWidthsIsNotTakenForTheUsersChoice() {
        prepare()
        assign(to: external)
        sync([1])
        engine.observeDesktopTile()

        var settings = engine.globalResolvedSettings()
        settings.screenProfile = ScreenProfile(kind: .external, divisions: .normalized([2, 3, 4]))
        engine.updateMonitorSettings(settings, for: external.id)
        tile?.width = share(ScreenFraction(1, 4))
        engine.observeDesktopTile()

        XCTAssertTrue(changes.isEmpty)
    }

    func testTheEndOfAnEngineMutationScopeLooksAtTheTile() {
        let world = WorldStore(validatesScopes: false)
        prepare()
        assign(to: external)
        sync([1])
        world.installNiriEngine(engine, monitors: [])
        world.commitScope(in: nil, label: "first look", source: .command, snapshot: { WorldStoreCommitTests.snapshot(focus: world.focus) }) {}
        var state = ViewportState()

        world.commitScope(in: nil, label: "step", source: .command, snapshot: { WorldStoreCommitTests.snapshot(focus: world.focus) }) {
            XCTAssertTrue(self.engine.stepContainerPrimarySpan(self.tile!, wider: true, context: self.context, state: &state))
            XCTAssertTrue(self.changes.isEmpty, "not before the scope ends")
        }

        XCTAssertEqual(changes.count, 1)
    }
}

private extension Monitor {
    static func stub(displayId: CGDirectDisplayID, width: CGFloat, uuid: String) -> Monitor {
        let frame = CGRect(x: 0, y: 0, width: width, height: 1_000)
        return Monitor(
            id: Monitor.ID(displayId: displayId),
            displayId: displayId,
            frame: frame,
            visibleFrame: frame,
            hasNotch: false,
            name: "Display \(displayId)",
            displayUUID: uuid
        )
    }
}
