// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import ApplicationServices
import Foundation
@testable import OmniWM
import OmniWMIPC
import XCTest

@MainActor
final class ConfigScriptAppRuleReadTests: XCTestCase {
    private struct App {
        let bundleId: String
        let name: String
        var frame: CGRect?
    }

    private let workspaces = ["1", "2"]

    func testWholeReadLimitsDoNotSpillAcrossSectionsOrListeners() async throws {
        let fixture = try scene()
        let controller = fixture.controller
        controller.settings.appRules = []
        let reads: ConfigScriptReads = [.apps, .rules, .workspaces]
        let empty = capture(reads, from: controller)
        let workspace = fixture.workspace(workspaces[0])
        let apps = [
            App(bundleId: "fixture.kept", name: "A First"),
            App(bundleId: "fixture.oversized", name: String(repeating: "M", count: ConfigScriptSnapshot.byteLimit)),
            App(bundleId: "fixture.later", name: "Z Later")
        ]
        for (index, app) in apps.enumerated() {
            track(app, token: fixture.token(index + 1), in: workspace, with: controller)
        }
        let rowLimit = ConfigScriptSnapshot.rowLimit
        let rules = (0 ... rowLimit).map { AppRule(bundleId: "fixture.rule\($0)", layout: .tile) }
        controller.settings.appRules = rules
        let full = capture(reads, from: controller)
        let keptApp = try XCTUnwrap(apps.first)
        let keptRules = rules.prefix(rowLimit)
        for (snapshot, truncated) in [(empty, false), (full, true)] {
            let ruleIDs = (truncated ? keptRules.map { lua($0.id.uuidString) } : []).joined(separator: ",")
            try await invoke("""
            local expectedRules = { \(ruleIDs) }
            omniwm.on('workspace.active', function(ctx)
                assert(table.isfrozen(ctx.truncated) and table.isfrozen(ctx.apps) and table.isfrozen(ctx.rules))
                assert(ctx.truncated.apps == \(truncated) and ctx.truncated.rules == \(truncated))
                assert(ctx.truncated.workspaces == nil and ctx.workspaces == nil)
                if \(truncated) then
                    local app = assert(ctx.apps[1])
                    assert(#ctx.apps == 1 and app.bundleId == \(lua(keptApp.bundleId)))
                    assert(app.name == \(lua(keptApp.name)))
                else
                    assert(#ctx.apps == 0)
                end
                assert(#ctx.rules == #expectedRules)
                for index, rule in ctx.rules do
                    assert(rule.id == expectedRules[index] and rule.position == index)
                end
            end, { reads = { 'apps', 'rules' } })
            omniwm.on('workspace.active', function(ctx)
                assert(ctx.truncated.workspaces == false and #ctx.workspaces > 0)
                assert(ctx.truncated.apps == nil and ctx.apps == nil)
                assert(ctx.truncated.rules == nil and ctx.rules == nil)
            end, { reads = { 'workspaces' } })
            """, expecting: reads, snapshot: snapshot)
        }
    }

    private static let compareRows = """
    local function same(row, expected, label)
        assert(type(row) == 'table' and table.isfrozen(row), label)
        for key, value in expected do
            local path = label .. '.' .. tostring(key)
            if type(value) == 'table' then
                same(row[key], value, path)
            else
                assert(row[key] == value, path)
            end
        end
        for key in row do assert(expected[key] ~= nil, label .. '.' .. tostring(key)) end
    end
    """

    private func scene() throws -> NiriGatherFixture {
        let display = NiriGatherFixture.monitor(displayId: UInt32(getpid()))
        return try NiriGatherFixture(
            prefix: "config-app-rule-reads", monitors: [display],
            workspaces: workspaces.map { .init(name: $0, monitor: display) }
        )
    }

    private func track(
        _ app: App, token: WindowToken, in workspace: WorkspaceDescriptor.ID, with controller: WMController
    ) {
        _ = WindowAdmissionTestSupport.track(token, in: workspace, controller: controller)
        _ = controller.appInfoCache.info(for: token.pid) { _ in
            .init(name: app.name, bundleId: app.bundleId, icon: nil, activationPolicy: .regular)
        }
        if let frame = app.frame {
            controller.axManager.confirmFrameWrite(for: token.windowId, frame: frame)
        }
    }

    private func capture(_ reads: ConfigScriptReads, from controller: WMController) -> ConfigScriptSnapshot {
        var pool = ConfigScriptSnapshotPool()
        return controller.configScriptSnapshot(reads: reads, target: controller.configScriptTarget(), pool: &pool)
    }

    private func lua(_ value: String?) -> String {
        value.map { String(reflecting: $0) } ?? "nil"
    }

    private func lua<T: CustomStringConvertible>(_ value: T?) -> String {
        value?.description ?? "nil"
    }

    private func invoke(
        _ source: String, expecting reads: ConfigScriptReads, snapshot: ConfigScriptSnapshot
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
}
