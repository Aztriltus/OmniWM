// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM
import OmniWMIPC
import OmniWMScriptHost
import XCTest

@MainActor
final class ConfigScriptListDetailsTests: XCTestCase {
    private let sessionToken = "list-details"

    func testEachDetailedListHasItsOwnAllowance() async throws {
        let display = NiriGatherFixture.monitor(displayId: 1)
        let extraWorkspaces = 8
        let base = try NiriGatherFixture(
            prefix: "list-detail-allowance", monitors: [display],
            workspaces: (1 ... extraWorkspaces).map { .init(name: String($0), monitor: display) }
        )
        let controller = base.controller
        let workspaces = controller.settings.workspaces
        let count = base.manager.sortedWorkspaces().count
        XCTAssertEqual(count, workspaces.configurations.count)
        let label = String(repeating: "x", count: ConfigScriptSnapshot.detailByteLimit / (count - 1))
        for index in workspaces.configurations.indices {
            workspaces.configurations[index].displayName = label
        }
        let reads: ConfigScriptReads = [.workspaces, .monitors, .workspaceDetails, .monitorDetails]
        let snapshot = capture(reads, from: controller)
        try await invoke("""
        local function detailed(rows)
            local cut = 0
            for index, row in rows do
                if row.displayName then
                    assert(#row.displayName == \(label.utf8.count) and cut == 0, 'rows after the cut keep no details')
                elseif cut == 0 then
                    cut = index
                end
                assert(row.id and row.name, 'every row keeps its base fields')
            end
            return cut
        end
        omniwm.on('workspace.active', function(ctx)
            assert(#ctx.workspaces == \(count) and ctx.truncated.workspaces == false)
            assert(ctx.truncated.details.workspaces == true and ctx.truncated.details.monitors == false)
            local cut = detailed(ctx.workspaces)
            assert(cut > 1 and cut <= \(count), 'details stop at a row boundary')
            assert(ctx.monitors[1].main ~= nil and ctx.monitors[1].orientation)
        end, { reads = { 'workspaces', 'monitors', 'details' } })
        omniwm.on('workspace.active', function(ctx)
            assert(ctx.truncated.details.monitors == false and ctx.truncated.details.workspaces == nil)
            assert(ctx.monitors[1].orientation and ctx.workspaces == nil)
        end, { reads = { 'monitors', 'details' } })
        omniwm.on('workspace.active', function(ctx)
            assert(#ctx.workspaces == \(count) and ctx.truncated.details == nil and detailed(ctx.workspaces) == 1)
        end, { reads = { 'workspaces' } })
        """, expecting: reads, on: snapshot)
    }

    func testWorkspaceNumbersStayExactInLuau() async throws {
        let display = NiriGatherFixture.monitor(displayId: 1)
        let largest = OMNI_CONFIG_MAX_SAFE_INTEGER
        let names = [String(largest), String(largest + 1)]
        let base = try NiriGatherFixture(
            prefix: "list-detail-numbers", monitors: [display],
            workspaces: names.map { .init(name: $0, monitor: display) }
        )
        let snapshot = capture([.workspaces, .workspaceDetails], from: base.controller)
        try await invoke("""
        omniwm.on('workspace.active', function(ctx)
            local rows = {}
            for _, row in ctx.workspaces do rows[row.name] = row end
            assert(rows['\(names[0])'].number == \(largest), 'the largest exact number')
            assert(rows['\(names[1])'] and rows['\(names[1])'].number == nil, 'no rounded number')
        end, { reads = { 'workspaces', 'details' } })
        """, expecting: [.workspaces, .workspaceDetails], on: snapshot)
    }

    private func assertDisplayDetails(
        match query: [IPCDisplayQuerySnapshot], displays: [Monitor], on snapshot: ConfigScriptSnapshot
    ) async throws {
        let expected = try query.map { display in
            let monitor = try XCTUnwrap(displays.first { $0.name == display.name })
            let gaps = [display.outerGapLeft, display.outerGapRight, display.outerGapTop, display.outerGapBottom]
            let insets = try XCTUnwrap(display.reservedInsets)
            let fields = [
                "main = \(lua(display.isMain))",
                "current = \(lua(display.isCurrent))",
                "uuid = \(lua(display.uuid))",
                "hasNotch = \(lua(display.hasNotch))",
                "notch = \(display.notch.map { "{ \($0.start), \($0.end) }" } ?? "nil")",
                "orientation = \(lua(display.orientation?.rawValue))",
                "innerGap = \(lua(display.innerGap))",
                "outerGaps = { \(gaps.map(lua).joined(separator: ", ")) }",
                "fullscreenUsesOuterGaps = \(lua(display.fullscreenUsesOuterGaps))",
                "menuBarHeight = \(lua(display.menuBarHeight))",
                "insets = { \(insets.left), \(insets.right), \(insets.top), \(insets.bottom) }",
                "bars = { \(try XCTUnwrap(display.barFrames).map(luaRect).joined(separator: ", ")) }"
            ]
            return "['\(monitor.id.scriptIdentifier)'] = { \(fields.joined(separator: ", ")) }"
        }
        try await invoke("""
        local expected = { \(expected.joined(separator: ",\n")) }
        local function same(values, wanted, keys, name)
            assert(table.isfrozen(values), name)
            for index, key in keys do
                assert(values[key] == wanted[index], name .. '.' .. key)
            end
        end
        omniwm.on('workspace.active', function(ctx)
            assert(#ctx.monitors == \(query.count))
            for _, row in ctx.monitors do
                local want = assert(expected[row.id], row.id)
                assert(row.main == want.main and row.current == want.current and row.uuid == want.uuid, row.name)
                assert(row.hasNotch == want.hasNotch and row.orientation == want.orientation, row.name)
                if want.notch then
                    same(row.notch, want.notch, { 'left', 'right' }, 'notch')
                else
                    assert(row.notch == nil, row.name)
                end
                assert(row.innerGap == want.innerGap and row.menuBarHeight == want.menuBarHeight, row.name)
                assert(row.fullscreenUsesOuterGaps == want.fullscreenUsesOuterGaps, row.name)
                local edges = { 'left', 'right', 'top', 'bottom' }
                same(row.outerGaps, want.outerGaps, edges, 'outerGaps')
                same(row.reservedInsets, want.insets, edges, 'reservedInsets')
                assert(table.isfrozen(row.barFrames) and #row.barFrames == #want.bars, row.name)
                for index, frame in row.barFrames do
                    same(frame, want.bars[index], { 'x', 'y', 'width', 'height' }, 'barFrames')
                end
            end
            assert(ctx.truncated.details.monitors == false)
        end, { reads = { 'monitors', 'details' } })
        """, expecting: [.monitors, .monitorDetails], on: snapshot)
    }

    private func capture(_ reads: ConfigScriptReads, from controller: WMController) -> ConfigScriptSnapshot {
        var pool = ConfigScriptSnapshotPool()
        return controller.configScriptSnapshot(reads: reads, target: controller.configScriptTarget(), pool: &pool)
    }

    private func invoke(
        _ source: String, expecting reads: ConfigScriptReads, on snapshot: ConfigScriptSnapshot
    ) async throws {
        let result = try await ConfigScriptLoader().evaluate(Data(source.utf8), hyperMask: 0)
        let generation = try XCTUnwrap(result.generation)
        XCTAssertEqual(result.events.reduce(into: ConfigScriptReads()) { $0.formUnion($1.reads) }, reads)
        for listener in result.events {
            _ = try await generation.invoke(
                function: listener.function, event: ConfigScriptEventPayload(name: "observed"), snapshot: snapshot
            )
        }
    }

    private func collectBackingScales(of displays: [Monitor], in controller: WMController) {
        controller.layoutRefreshController.layoutState.backingScaleByDisplay = Dictionary(
            uniqueKeysWithValues: displays.map { ($0.displayId, $0.backingScale) }
        )
    }

    private func luaColumns(_ columns: [IPCWorkspaceColumn]) -> String {
        "{ " + columns.map { "{ '\($0.mode.rawValue)', '\($0.viewport.rawValue)' }" }
            .joined(separator: ", ") + " }"
    }

    private func luaRect(_ rect: IPCRect) -> String {
        "{ \(rect.x), \(rect.y), \(rect.width), \(rect.height) }"
    }

    private func lua(_ value: String?) -> String {
        value.map { "'\($0)'" } ?? "nil"
    }

    private func lua(_ value: Bool?) -> String {
        value.map { $0 ? "true" : "false" } ?? "nil"
    }

    private func lua(_ value: Int?) -> String {
        value.map(String.init) ?? "nil"
    }

    private func lua(_ value: Double?) -> String {
        value.map { "\($0)" } ?? "nil"
    }

    private func lua(_ value: CGFloat?) -> String {
        lua(value.map(Double.init))
    }
}
