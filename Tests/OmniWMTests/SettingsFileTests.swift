// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM
import XCTest

/// `settings.json`: what is written, what is read back, and what a damaged file does.
@MainActor
final class SettingsFileTests: XCTestCase {
    private var directory: URL!

    override func setUp() {
        super.setUp()
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ZmniWMSettingsFileTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    private var fileURL: URL {
        directory.appendingPathComponent("settings.json")
    }

    private func write(_ text: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: fileURL)
    }

    private func makeStore() -> SettingsStore {
        SettingsStore(fileStore: SettingsFileStore(directory: directory))
    }

    func testDefaultsAreTheProductDefaults() {
        let settings = SettingsFile()
        XCTAssertEqual(settings.shortcutModifier.keys, [.control, .command])
        XCTAssertEqual(settings.floatingApps, [])
        XCTAssertEqual(settings.screens.laptop.divisions.values, [2, 3])
        XCTAssertEqual(settings.screens.laptop.openingWidth, .whole)
        XCTAssertEqual(settings.screens.external.openingWidth, ScreenFraction(1, 2))
        XCTAssertEqual(settings.screens.large.openingWidth, ScreenFraction(1, 3))
    }

    func testRoundTripKeepsEveryValue() throws {
        var settings = SettingsFile()
        settings.shortcutModifier = try XCTUnwrap(ShortcutModifier(validating: [.option, .command]))
        settings.screens.setProfile(ScreenProfile(kind: .external, divisions: .normalized([4]), openingWidth: ScreenFraction(3, 4)))
        settings.screens.setProfile(ScreenProfile(kind: .large, divisions: .normalized([2, 3, 4]), openingWidth: ScreenFraction(1, 4), rows: 1))
        settings.screens.setProfile(ScreenProfile(kind: .laptop, rows: 2))
        settings.floatingApps = ["com.apple.calculator", "com.apple.Preview"]

        let decoded = SettingsFileStore.decode(try SettingsFileStore.encode(settings))

        XCTAssertEqual(decoded, settings)
    }

    func testEncodedFileIsReadable() throws {
        var settings = SettingsFile()
        settings.floatingApps = ["com.apple.calculator"]
        let text = try XCTUnwrap(String(data: SettingsFileStore.encode(settings), encoding: .utf8))
        XCTAssertTrue(text.contains("\"shortcutModifier\" : [\n    \"control\",\n    \"command\"\n  ]"), text)
        XCTAssertTrue(text.contains("\"openingWidth\" : \"1/2\""), text)
        XCTAssertTrue(text.contains("\"divisions\" : [\n        2,\n        3\n      ]"), text)
        XCTAssertTrue(text.contains("\"rows\" : 2"), text)
        XCTAssertTrue(text.contains("\"rows\" : 1"), text)
    }

    func testAFileWithoutRowsGivesEachKindItsDefaultRows() throws {
        try write(#"{"screens": {"laptop": {"divisions": [2], "openingWidth": "1/2"}, "large": {"openingWidth": "1/3"}}}"#)
        let screens = makeStore().values.screens

        XCTAssertEqual(screens.laptop.rows, 1)
        XCTAssertEqual(screens.laptop.divisions.values, [2], "the rest of the screen still loads")
        XCTAssertEqual(screens.external.rows, 1)
        XCTAssertEqual(screens.large.rows, 2)
    }

    func testRowsOtherThanOneOrTwoFallBackOnTheirOwn() throws {
        try write("""
        {
          "screens": {
            "laptop": { "divisions": [4], "openingWidth": "3/4", "rows": 2 },
            "external": { "divisions": [2], "openingWidth": "1/2", "rows": 5 },
            "large": { "divisions": [2], "openingWidth": "1/2", "rows": "two" }
          }
        }
        """)
        let screens = makeStore().values.screens

        XCTAssertEqual(screens.laptop.rows, 2)
        XCTAssertEqual(screens.external.rows, 1)
        XCTAssertEqual(screens.external.divisions.values, [2])
        XCTAssertEqual(screens.large.rows, 2)
        XCTAssertEqual(screens.large.divisions.values, [2], "a bad rows value costs only itself")
        XCTAssertEqual(screens.large.openingWidth, ScreenFraction(1, 2))
    }

    func testChangingRowsIsWrittenStraightAway() {
        let store = makeStore()
        store.setProfile(store.profile(for: .laptop).withRows(2))
        XCTAssertEqual(SettingsFileStore(directory: directory).load().screens.laptop.rows, 2)
    }

    func testMissingFileGivesDefaultsAndWritesNothing() {
        let store = makeStore()
        XCTAssertEqual(store.values, SettingsFile())
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
    }

    func testMalformedFileGivesDefaultsAndIsLeftUntilTheUserChangesSomething() throws {
        try write("{ this is not json")
        let store = makeStore()

        XCTAssertEqual(store.values, SettingsFile())
        XCTAssertEqual(try String(contentsOf: fileURL, encoding: .utf8), "{ this is not json")

        store.floatingApps = ["com.apple.calculator"]

        XCTAssertEqual(SettingsFileStore(directory: directory).load().floatingApps, ["com.apple.calculator"])
    }

    func testAMalformedFileIsCopiedToBadBeforeTheFirstWrite() throws {
        let backup = directory.appendingPathComponent("settings.json.bad")
        try write("{ this is not json")
        try Data("older copy".utf8).write(to: backup)
        let store = makeStore()

        store.floatingApps = ["com.apple.calculator"]
        XCTAssertEqual(try String(contentsOf: backup, encoding: .utf8), "{ this is not json", "replaces an older copy")

        store.floatingApps = ["com.apple.Preview"]
        XCTAssertEqual(try String(contentsOf: backup, encoding: .utf8), "{ this is not json", "a valid file is never copied")
    }

    func testAValidFileIsNeverCopiedToBad() throws {
        try write(#"{"floatingApps": ["com.apple.calculator"]}"#)
        makeStore().floatingApps = ["com.apple.Preview"]
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appendingPathComponent("settings.json.bad").path))
    }

    func testFloatingAppsKeepTheStringsAroundABadItem() throws {
        try write(#"{"floatingApps": ["com.apple.calculator", 7, null, {"a": 1}, "com.apple.Preview"]}"#)
        XCTAssertEqual(makeStore().values.floatingApps, ["com.apple.calculator", "com.apple.Preview"])
    }

    func testWrongTopLevelTypeGivesDefaults() throws {
        try write("[1, 2, 3]")
        XCTAssertEqual(makeStore().values, SettingsFile())
    }

    func testUnknownKeysAreIgnored() throws {
        try write(#"{"gaps": 20, "floatingApps": ["com.apple.calculator"], "focusFollowsMouse": true}"#)
        let values = makeStore().values
        XCTAssertEqual(values.floatingApps, ["com.apple.calculator"])
        XCTAssertEqual(values.shortcutModifier, .default)
    }

    func testEachBadValueFallsBackOnItsOwn() throws {
        try write("""
        {
          "shortcutModifier": ["control", "shift"],
          "screens": {
            "laptop": { "divisions": [5, 7], "openingWidth": "1/2" },
            "external": { "divisions": [4], "openingWidth": "2/3" },
            "large": "wide"
          },
          "floatingApps": ["  com.apple.calculator ", "", "com.apple.calculator"]
        }
        """)
        let values = makeStore().values

        XCTAssertEqual(values.shortcutModifier, .default, "A modifier holding Shift falls back to the default")
        XCTAssertEqual(values.screens.laptop.divisions, .default, "No allowed divisions left")
        XCTAssertEqual(values.screens.laptop.openingWidth, ScreenFraction(1, 2))
        XCTAssertEqual(values.screens.external.divisions.values, [4])
        XCTAssertEqual(values.screens.external.openingWidth, ScreenFraction(3, 4), "Nearest quarter, wider on a tie")
        XCTAssertEqual(values.screens.large, .defaults(for: .large))
        XCTAssertEqual(values.floatingApps, ["com.apple.calculator"])
    }

    func testEveryChangeIsWrittenStraightAway() throws {
        let store = makeStore()
        store.shortcutModifier = try XCTUnwrap(ShortcutModifier(validating: [.control, .option]))
        XCTAssertEqual(SettingsFileStore(directory: directory).load().shortcutModifier.keys, [.control, .option])

        store.setProfile(store.profile(for: .laptop).toggling(4))
        XCTAssertEqual(SettingsFileStore(directory: directory).load().screens.laptop.divisions.values, [2, 3, 4])
    }

    func testFloatingAppsBecomeFloatRulesAfterTheBuiltInMinimumSizes() {
        let store = makeStore()
        let builtIn = FixedSettings.appMinimumSizeRules.count
        store.floatingApps = ["com.apple.calculator"]

        XCTAssertEqual(store.effectiveAppRules.count, builtIn + 1)
        XCTAssertEqual(store.effectiveAppRules.last?.bundleId, "com.apple.calculator")
        XCTAssertEqual(store.effectiveAppRules.last?.layout, .float)
    }

    func testChangeNotificationNamesWhatChanged() {
        let store = makeStore()
        var changes: [SettingsStore.Change] = []
        store.onChange = { changes.append($0) }

        store.floatingApps = ["com.apple.calculator"]
        store.floatingApps = ["com.apple.calculator"]
        store.setProfile(store.profile(for: .external).opening(at: ScreenFraction(1, 3)))

        XCTAssertEqual(changes, [.floatingApps, .screens])
    }
}

/// Turning a division on or off for one kind of screen.
final class ScreenDivisionToggleTests: XCTestCase {
    func testTheLastDivisionCannotBeTurnedOff() {
        let halves = ScreenProfile(kind: .external, divisions: .normalized([2]))
        XCTAssertEqual(halves.toggling(2), halves)
    }

    func testTurningOffADivisionMovesTheOpeningWidthToTheNearestRemainingWidth() {
        let profile = ScreenProfile(kind: .large, divisions: .normalized([2, 3]), openingWidth: ScreenFraction(1, 3))
        let halvesOnly = profile.toggling(3)
        XCTAssertEqual(halvesOnly.divisions.values, [2])
        XCTAssertEqual(halvesOnly.openingWidth, ScreenFraction(1, 2))
    }

    func testTurningADivisionOffAndOnAgainReturnsToTheRequestedOpeningWidth() {
        let profile = ScreenProfile(kind: .large, divisions: .normalized([2, 3]), openingWidth: ScreenFraction(1, 3))
        let halvesOnly = profile.toggling(3)
        XCTAssertEqual(halvesOnly.openingWidth, ScreenFraction(1, 2))
        XCTAssertEqual(halvesOnly.requestedOpeningWidth, ScreenFraction(1, 3))

        let back = halvesOnly.toggling(3)
        XCTAssertEqual(back.openingWidth, ScreenFraction(1, 3))
        XCTAssertEqual(back, profile)
        XCTAssertEqual(halvesOnly.withRows(1).requestedOpeningWidth, ScreenFraction(1, 3))
    }

    func testTheRequestedOpeningWidthIsWhatIsSaved() throws {
        var settings = SettingsFile()
        settings.screens.setProfile(
            ScreenProfile(kind: .large, divisions: .normalized([2, 3]), openingWidth: ScreenFraction(1, 3)).toggling(3)
        )

        let reloaded = SettingsFileStore.decode(try SettingsFileStore.encode(settings)).screens.large

        XCTAssertEqual(reloaded.requestedOpeningWidth, ScreenFraction(1, 3))
        XCTAssertEqual(reloaded.openingWidth, ScreenFraction(1, 2))
        XCTAssertEqual(reloaded.toggling(3).openingWidth, ScreenFraction(1, 3))
    }

    func testAddingQuartersKeepsTheOpeningWidth() {
        let profile = ScreenProfile(kind: .external, divisions: .normalized([2, 3]), openingWidth: ScreenFraction(2, 3))
        let withQuarters = profile.toggling(4)
        XCTAssertEqual(withQuarters.widths.map(\.percentLabel), ["25%", "33%", "50%", "66%", "75%", "100%"])
        XCTAssertEqual(withQuarters.openingWidth, ScreenFraction(2, 3))
    }
}

/// The opening-width chips: one per width, identified by the width itself.
final class WidthChipTests: XCTestCase {
    private func profile(_ divisions: [Int], opening: ScreenFraction) -> ScreenProfile {
        ScreenProfile(kind: .external, divisions: .normalized(divisions), openingWidth: opening)
    }

    func testEachDivisionSubsetGivesOneChipPerWidthWithUniqueStableIdentities() {
        let half = ScreenFraction(1, 2)
        for divisions in [[2], [3], [4], [2, 3], [2, 4], [3, 4], [2, 3, 4]] {
            let chips = WidthChip.chips(for: profile(divisions, opening: half))
            let widths = ScreenDivisions.normalized(divisions).widths
            XCTAssertEqual(chips.map(\.id), widths, "\(divisions)")
            XCTAssertEqual(Set(chips.map(\.id)).count, chips.count, "\(divisions)")
            XCTAssertLessThanOrEqual(chips.count, 6)
            XCTAssertEqual(chips.filter(\.isSelected).count, 1, "\(divisions)")
        }
        // A width both subsets offer is the same chip in each.
        let halvesAndThirds = WidthChip.chips(for: profile([2, 3], opening: half))
        let withQuarters = WidthChip.chips(for: profile([2, 3, 4], opening: half))
        XCTAssertEqual(Set(halvesAndThirds.map(\.id)).subtracting(withQuarters.map(\.id)), [])
        XCTAssertEqual(withQuarters.first(where: \.isSelected)?.id, halvesAndThirds.first(where: \.isSelected)?.id)
    }

    func testChipsReadAsWholePercents() {
        let chips = WidthChip.chips(for: profile([3, 4], opening: ScreenFraction(1, 3)))
        XCTAssertEqual(chips.map(\.label), ["25%", "33%", "50%", "66%", "75%", "100%"])
        XCTAssertEqual(chips.first(where: \.isSelected)?.label, "33%")
        XCTAssertEqual(chips[2].accessibilityLabel, "50 percent")
    }

    func testTheSelectionMovesToTheNearestWidthWhenItsWidthDisappears() {
        let thirds = profile([2, 3], opening: ScreenFraction(2, 3))
        XCTAssertEqual(WidthChip.chips(for: thirds.toggling(3)).first(where: \.isSelected)?.width, ScreenFraction(1, 2))
        let quarter = profile([2, 4], opening: ScreenFraction(1, 4))
        XCTAssertEqual(WidthChip.chips(for: quarter.toggling(4)).first(where: \.isSelected)?.width, ScreenFraction(1, 2))
    }
}
