// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM
import XCTest

final class LayoutSectionsSettingsExportTests: XCTestCase {
    func testDefaultSectionsKeepCanonicalTableShapeAndValues() throws {
        let defaults = SettingsExport.defaults()
        let data = try SettingsLuauDocument.initialSource(defaults)
        let tree = try SettingsLuauFixture.fields(in: data)

        XCTAssertEqual(tree["gaps"], .record([
            "size": .integer(16),
            "fullscreenUsesOuterGaps": .boolean(false),
            "outer": .record(["left": .integer(0), "right": .integer(0), "top": .integer(0), "bottom": .integer(0)])
        ]))
        XCTAssertEqual(tree["niri"], .record([
            "infiniteLoop": .boolean(false),
            "centerFocusedColumn": .string("never"),
            "alwaysCenterSingleColumn": .boolean(false),
            "singleWindowFit": .string("fill"),
            "edgeGaps": .boolean(true),
            "resizeStepPercent": .integer(5),
            "moveWindowStacksIntoColumn": .boolean(true),
            "allowOverscroll": .boolean(false),
            "overscrollVisibleStripPercent": .integer(5),
            "shrinkToFit": .boolean(false),
            "edgePeekPercent": SettingsLuauFixture.number(BuiltInSettingsDefaults.niriEdgePeekPercent),
            "keepSizeOnUnstack": .boolean(false),
            "keepStripEndsOnScreen": .boolean(false)
        ]))
        func screen(_ divisions: [Int64], _ openingWidth: String) -> SettingsLuauValue {
            .record(["divisions": .list(divisions.map { .integer($0) }), "openingWidth": .string(openingWidth)])
        }
        XCTAssertEqual(tree["screens"], .record([
            "laptop": screen([2, 3], "1"),
            "desktop": screen([2, 3], "1/2"),
            "large": screen([2, 3], "1/3")
        ]))
        XCTAssertEqual(try SettingsLuauFixture.decode(data), defaults)
    }

    func testRetiredDwindleSettingsAndHotkeyIdsAreIgnoredOnLoad() throws {
        var fields = try SettingsLuauFixture.fields()
        fields["dwindle"] = .record(["smartSplit": .boolean(true), "defaultSplitRatio": .number(0.6)])
        fields["monitorDwindleOverrides"] = .list([
            .record(["id": .string(UUID().uuidString), "monitorName": .string("Panel"), "smartSplit": .boolean(false)])
        ])

        XCTAssertEqual(try SettingsLuauFixture.decode(SettingsLuauFixture.source(fields)), .defaults())

        let retired = ["moveToRoot", "toggleSplit", "swapSplit", "moveColumn.up", "moveColumn.down", "preselectClear"]
            + ["resizeGrow.horizontal", "resizeShrink.vertical", "resizeFocusedWindow.grow"]
            + ["resizeInDirection.left", "preselect.up"]
        let persisted = retired.map { PersistedHotkeyBinding(id: $0, binding: .unassigned) }
        XCTAssertNoThrow(try HotkeyBindingRegistry.resolve(persisted))
    }

    func testNonoptionalSectionFieldsRemainRequired() throws {
        let sections = [
            "gaps": ["size", "fullscreenUsesOuterGaps"],
            "gaps.outer": ["left", "right", "top", "bottom"],
            "niri": [
                "infiniteLoop", "centerFocusedColumn",
                "alwaysCenterSingleColumn", "singleWindowFit"
            ]
        ]
        for (section, keys) in sections {
            try SettingsLuauFixture.assertRequiredFields(keys, in: section)
        }
    }

    @MainActor
    func testResizeIncrementDefaultsWhenOmittedAndClampsInSettings() throws {
        let source = String(decoding: try SettingsLuauDocument.initialSource(.defaults()), as: UTF8.self)
        let omitted = try removing(key: "resizeStepPercent", from: "niri", in: source)
        let decoded = try SettingsLuauFixture.decode(Data(omitted.utf8))
        XCTAssertEqual(decoded.niri.resizeStepPercent, SettingsExport.Niri.defaults().resizeStepPercent)
        let settings = NiriSettings()
        XCTAssertEqual(settings.resizeStepPercent, 5)
        settings.resizeStepPercent = 17
        settings.apply(decoded.niri, baseline: .defaults())
        XCTAssertEqual(settings.resizeStepPercent, 5)

        var savedValues: [Int] = []
        settings.onChange = { savedValues.append(settings.resizeStepPercent) }
        for (input, expected) in [(0, 1), (-7, 1), (101, 100), (1, 1), (100, 100), (7, 7)] {
            settings.resizeStepPercent = input
            XCTAssertEqual(settings.resizeStepPercent, expected)
            XCTAssertEqual(savedValues.last, expected)
        }
        XCTAssertEqual(savedValues.count, 6)
        settings.onChange = nil

        var exported = SettingsExport.Niri.defaults()
        exported.resizeStepPercent = -1
        settings.apply(exported, baseline: .defaults())
        XCTAssertEqual(settings.resizeStepPercent, 1)
    }

    @MainActor
    func testResizeIncrementRoundTripPreservesShortcutAssignments() throws {
        let settings = NiriSettings()
        settings.resizeStepPercent = 7
        var export = SettingsExport.defaults()
        export.niri = settings.export()
        let ids = ["ContainerPrimary", "WindowPrimary", "WindowSecondary"].flatMap { span in
            ["shrink", "grow"].map { "resize\(span)Span.\($0)" }
        }
        let shortcut = try XCTUnwrap(KeySymbolMapper.fromHumanReadable("Hyper+Minus"))
        for index in export.hotkeyBindings.indices where ids.contains(export.hotkeyBindings[index].id) {
            export.hotkeyBindings[index] = try XCTUnwrap(HotkeyBindingRegistry.makeBinding(
                id: export.hotkeyBindings[index].id,
                binding: shortcut
            ))
        }

        let decoded = try SettingsLuauFixture.decode(SettingsLuauDocument.initialSource(export))
        let restored = NiriSettings()
        restored.apply(decoded.niri, baseline: .defaults())
        XCTAssertEqual(restored.resizeStepPercent, 7)
        XCTAssertEqual(decoded.hotkeyBindings, export.hotkeyBindings)
        XCTAssertEqual(decoded.hotkeyBindings.filter { ids.contains($0.id) }.count, 6)
    }

    @MainActor
    func testStripControlsDefaultOffRoundTripAndLoadWhenOmitted() throws {
        let controls: [(
            key: String,
            export: WritableKeyPath<SettingsExport.Niri, Bool?>,
            setting: ReferenceWritableKeyPath<NiriSettings, Bool>
        )] = [
            ("keepSizeOnUnstack", \.keepSizeOnUnstack, \.keepSizeOnUnstack),
            ("keepStripEndsOnScreen", \.keepStripEndsOnScreen, \.keepStripEndsOnScreen)
        ]
        let source = String(decoding: try SettingsLuauDocument.initialSource(.defaults()), as: UTF8.self)
        for control in controls {
            XCTAssertEqual(SettingsExport.defaults().niri[keyPath: control.export], false, control.key)
            XCTAssertFalse(NiriSettings()[keyPath: control.setting], control.key)

            var export = SettingsExport.defaults()
            export.niri[keyPath: control.export] = true
            let encoded = try SettingsLuauDocument.initialSource(export)
            XCTAssertTrue(String(decoding: encoded, as: UTF8.self).contains("\(control.key) = true"), control.key)
            XCTAssertEqual(try SettingsLuauFixture.decode(encoded), export, control.key)
            XCTAssertNoThrow(try SettingsLuauFixture.decode(encoded), control.key)
            let settings = NiriSettings()
            settings.apply(export.niri, baseline: .defaults())
            XCTAssertTrue(settings[keyPath: control.setting], control.key)
            XCTAssertEqual(settings.export()[keyPath: control.export], true, control.key)

            let omitted = try removing(key: control.key, from: "niri", in: source)
            let result = try SettingsLuauDocument(Data(omitted.utf8))
            XCTAssertEqual(
                result.export.niri[keyPath: control.export],
                SettingsExport.Niri.defaults()[keyPath: control.export],
                control.key
            )
            settings.apply(result.export.niri, baseline: .defaults())
            XCTAssertFalse(settings[keyPath: control.setting], control.key)
        }
    }

    @MainActor
    func testScreenProfilesRoundTripAndApplyToTheStore() throws {
        var export = SettingsExport.defaults()
        export.screens.large = .init(divisions: [2, 3, 4], openingWidth: ScreenFraction(1, 4))
        let encoded = try SettingsLuauDocument.initialSource(export)
        let text = String(decoding: encoded, as: UTF8.self)
        XCTAssertTrue(text.contains("openingWidth = \"1/4\""), text)
        let decoded = try SettingsLuauFixture.decode(encoded)
        XCTAssertEqual(decoded, export)

        let settings = ScreenSettings()
        settings.apply(decoded.screens)
        XCTAssertEqual(settings.large.widths.map(\.description), ["1/4", "1/3", "1/2", "2/3", "3/4", "1"])
        XCTAssertEqual(settings.large.openingWidth, ScreenFraction(1, 4))
        XCTAssertEqual(settings.large.rows, 2)
        XCTAssertEqual(settings.export(), export.screens)
    }

    @MainActor
    func testScreenProfilesAreNormalisedOnLoad() throws {
        var fields = try SettingsLuauFixture.fields()
        fields["screens"] = .record([
            "laptop": .record(["divisions": .list([.integer(5), .integer(4), .integer(4)])]),
            "desktop": .record(["divisions": .list([]), "openingWidth": .string("3/4")]),
            "large": .record(["divisions": .list([.integer(2)]), "openingWidth": .number(1.0 / 3)])
        ])
        let decoded = try SettingsLuauFixture.decode(SettingsLuauFixture.source(fields))
        let settings = ScreenSettings()
        settings.apply(decoded.screens)

        XCTAssertEqual(settings.laptop.divisions.values, [4], "unknown and repeated divisions are dropped")
        XCTAssertEqual(settings.laptop.openingWidth, .whole, "laptop opens full width by default")
        XCTAssertEqual(settings.desktop.divisions.values, [2, 3], "an empty set falls back to halves and thirds")
        XCTAssertEqual(settings.desktop.openingWidth, ScreenFraction(2, 3), "3/4 is not a width there; nearest wins")
        XCTAssertEqual(settings.large.openingWidth, ScreenFraction(1, 2), "1/3 written as a number, then the nearest half")
    }

    func testAnUnreadableOpeningWidthIsRejected() throws {
        var fields = try SettingsLuauFixture.fields()
        fields["screens"] = .record(["desktop": .record([
            "divisions": .list([.integer(2)]), "openingWidth": .string("half")
        ])])
        XCTAssertThrowsError(try SettingsLuauFixture.decode(SettingsLuauFixture.source(fields)))
    }

    func testOlderFilesWithoutScreensOrWithRetiredSpanSettingsStillLoad() throws {
        var fields = try SettingsLuauFixture.fields()
        fields.removeValue(forKey: "screens")
        guard case var .record(niri)? = fields["niri"] else { return XCTFail("Expected niri table") }
        niri["visibleContainerCount"] = .integer(3)
        niri["fitToVisibleContainerCount"] = .boolean(true)
        niri["containerPrimarySpanPresets"] = .list([.number(0.25), .number(0.5)])
        niri["defaultContainerPrimarySpan"] = .string("app")
        niri["keepExistingWindowWidth"] = .boolean(true)
        niri["keepSizesOnDisplayMove"] = .boolean(true)
        niri["keepSizesOnSettingsChange"] = .boolean(true)
        fields["niri"] = .record(niri)
        fields["monitorNiriOverrides"] = .list([.record([
            "id": .string(UUID().uuidString),
            "monitorName": .string("Panel"),
            "visibleContainerCount": .integer(4),
            "fitToVisibleContainerCount": .boolean(true),
            "defaultContainerPrimarySpan": .number(0.4),
            "infiniteLoop": .boolean(true)
        ])])

        let decoded = try SettingsLuauFixture.decode(SettingsLuauFixture.source(fields))
        XCTAssertEqual(decoded.niri, SettingsExport.defaults().niri)
        XCTAssertEqual(decoded.screens, SettingsExport.Screens.defaults())
        XCTAssertEqual(decoded.monitorNiriSettings.first?.infiniteLoop, true)
    }

    @MainActor
    func testPeripheralVisionDefaultsToOffRoundTripsAndIsClampedFromZeroToTen() throws {
        XCTAssertEqual(BuiltInSettingsDefaults.niriEdgePeekPercent, 0)
        XCTAssertEqual(SettingsExport.defaults().niri.edgePeekPercent, BuiltInSettingsDefaults.niriEdgePeekPercent)
        XCTAssertEqual(NiriSettings().edgePeekPercent, BuiltInSettingsDefaults.niriEdgePeekPercent)
        var export = SettingsExport.defaults()
        export.niri.edgePeekPercent = 5
        let encoded = try SettingsLuauDocument.initialSource(export)
        XCTAssertTrue(String(decoding: encoded, as: UTF8.self).contains("edgePeekPercent = 5"))
        XCTAssertEqual(try SettingsLuauFixture.decode(encoded), export)

        let source = String(decoding: try SettingsLuauDocument.initialSource(.defaults()), as: UTF8.self)
        let omitted = try removing(key: "edgePeekPercent", from: "niri", in: source)
        let decoded = try SettingsLuauDocument(Data(omitted.utf8)).export
        XCTAssertEqual(decoded.niri.edgePeekPercent, BuiltInSettingsDefaults.niriEdgePeekPercent)
        let settings = NiriSettings()
        settings.apply(decoded.niri, baseline: .defaults())
        XCTAssertEqual(settings.edgePeekPercent, BuiltInSettingsDefaults.niriEdgePeekPercent)
        settings.edgePeekPercent = 40
        XCTAssertEqual(settings.edgePeekPercent, 10)
        settings.edgePeekPercent = -1
        XCTAssertEqual(settings.edgePeekPercent, 0)
    }

    @MainActor
    func testRemovedSwitchAndDropModifierAreRejected() throws {
        for key in ["macOSFusion", "macOSFusionModifier"] {
            let source = Data("return { niri = { \(key) = true } }".utf8)
            XCTAssertThrowsError(try SettingsLuauDocument(source)) { error in
                XCTAssertTrue(error.localizedDescription.contains("niri.\(key)"), error.localizedDescription)
            }
        }
    }

    private func removing(key: String, from section: String, in source: String) throws -> String {
        var tree = SettingsLuauValue.record(try SettingsLuauFixture.fields(in: Data(source.utf8)))
        let parts = section.split(separator: ".").map(String.init) + [key]
        XCTAssertNotNil(parts.reduce(Optional(tree)) { $0?[$1] })
        tree.set(nil, at: parts[...])
        return "return " + tree.literal()
    }
}
