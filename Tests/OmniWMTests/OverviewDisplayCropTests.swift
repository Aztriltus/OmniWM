// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import CoreVideo
@testable import OmniWM
import QuartzCore
import XCTest

final class OverviewDisplayCropTests: XCTestCase {
    private let display = CGRect(x: 0, y: 0, width: 1_000, height: 800)

    // MARK: Crop geometry

    func testLeftHalfOfARetinaDisplay() {
        let rect = OverviewDisplayCrop.contentsRect(
            windowFrame: CGRect(x: 0, y: 0, width: 864, height: 1_117),
            displayFrame: CGRect(x: 0, y: 0, width: 1_728, height: 1_117),
            pictureWidth: 3_456,
            pictureHeight: 2_234
        )
        XCTAssertEqual(rect, CGRect(x: 0, y: 0, width: 0.5, height: 1))
    }

    /// AppKit frames grow upwards and the picture's rows run downwards: a window near the bottom of the screen sits
    /// in the last rows of the picture, and at the bottom of the layer's unit space.
    func testFlipsAppKitFramesIntoPictureRowsAndBackIntoLayerUnits() {
        let window = CGRect(x: 100, y: 50, width: 300, height: 200)
        XCTAssertEqual(
            OverviewDisplayCrop.pixelRect(windowFrame: window, displayFrame: display, pictureWidth: 1_000, pictureHeight: 800),
            CGRect(x: 100, y: 550, width: 300, height: 200)
        )
        assertRect(
            OverviewDisplayCrop.contentsRect(
                windowFrame: window, displayFrame: display, pictureWidth: 1_000, pictureHeight: 800
            ),
            CGRect(x: 0.1, y: 0.0625, width: 0.3, height: 0.25)
        )
    }

    func testBackingScaleDoublesThePixelRect() {
        let window = CGRect(x: 100, y: 50, width: 300, height: 200)
        XCTAssertEqual(
            OverviewDisplayCrop.pixelRect(windowFrame: window, displayFrame: display, pictureWidth: 2_000, pictureHeight: 1_600),
            CGRect(x: 200, y: 1_100, width: 600, height: 400)
        )
        assertRect(
            OverviewDisplayCrop.contentsRect(windowFrame: window, displayFrame: display, pictureWidth: 2_000, pictureHeight: 1_600),
            CGRect(x: 0.1, y: 0.0625, width: 0.3, height: 0.25)
        )
    }

    func testSecondaryDisplayLeftOfAndAboveTheMainOne() throws {
        let secondary = CGRect(x: -1_920, y: 200, width: 1_920, height: 1_080)
        let window = CGRect(x: -1_820, y: 280, width: 400, height: 300)
        XCTAssertEqual(
            OverviewDisplayCrop.pixelRect(windowFrame: window, displayFrame: secondary, pictureWidth: 1_920, pictureHeight: 1_080),
            CGRect(x: 100, y: 700, width: 400, height: 300)
        )
        let rect = try XCTUnwrap(OverviewDisplayCrop.contentsRect(
            windowFrame: window, displayFrame: secondary, pictureWidth: 1_920, pictureHeight: 1_080
        ))
        XCTAssertEqual(rect.minX, 100.0 / 1_920, accuracy: 1e-9)
        XCTAssertEqual(rect.minY, 80.0 / 1_080, accuracy: 1e-9)
        XCTAssertEqual(rect.width, 400.0 / 1_920, accuracy: 1e-9)
        XCTAssertEqual(rect.height, 300.0 / 1_080, accuracy: 1e-9)
    }

    func testFractionalEdgesRoundToWholePixels() {
        let pixels = OverviewDisplayCrop.pixelRect(
            windowFrame: CGRect(x: 0.2, y: 0, width: 755.8, height: 982),
            displayFrame: CGRect(x: 0, y: 0, width: 1_512, height: 982),
            pictureWidth: 3_024,
            pictureHeight: 1_964
        )
        XCTAssertEqual(pixels, CGRect(x: 0, y: 0, width: 1_512, height: 1_964))
    }

    func testAPictureSmallerThanTheBackingStoreStillMapsTheSameRectangle() {
        let rect = OverviewDisplayCrop.contentsRect(
            windowFrame: CGRect(x: 500, y: 0, width: 500, height: 800),
            displayFrame: display,
            pictureWidth: 500,
            pictureHeight: 400
        )
        XCTAssertEqual(rect, CGRect(x: 0.5, y: 0, width: 0.5, height: 1))
    }

    func testAWindowOffThePictureHasNoRectangle() {
        XCTAssertNil(OverviewDisplayCrop.contentsRect(
            windowFrame: CGRect(x: 2_000, y: 0, width: 100, height: 100),
            displayFrame: display, pictureWidth: 1_000, pictureHeight: 800
        ))
        XCTAssertNil(OverviewDisplayCrop.contentsRect(
            windowFrame: CGRect(x: 10, y: 10, width: 100, height: 100),
            displayFrame: display, pictureWidth: 0, pictureHeight: 800
        ))
    }

    // MARK: Which windows the display picture serves

    func testSideBySideTilesComeFromTheDisplayPicture() {
        let sources = OverviewDisplayCrop.sources(for: [
            .init(frame: CGRect(x: 8, y: 8, width: 488, height: 784)),
            .init(frame: CGRect(x: 504, y: 8, width: 488, height: 784))
        ], displayFrame: display)
        XCTAssertEqual(sources, [.displayPicture, .displayPicture])
    }

    func testTilesSharingAnEdgeDoNotOverlap() {
        let sources = OverviewDisplayCrop.sources(for: [
            .init(frame: CGRect(x: 0, y: 0, width: 500, height: 800)),
            .init(frame: CGRect(x: 500, y: 0, width: 500, height: 800))
        ], displayFrame: display)
        XCTAssertEqual(sources, [.displayPicture, .displayPicture])
    }

    func testOverlappingFloatingWindowsGetTheirOwnStills() {
        let sources = OverviewDisplayCrop.sources(for: [
            .init(frame: CGRect(x: 100, y: 100, width: 400, height: 300)),
            .init(frame: CGRect(x: 300, y: 200, width: 400, height: 300)),
            .init(frame: CGRect(x: 600, y: 500, width: 300, height: 200))
        ], displayFrame: display)
        XCTAssertEqual(sources, [.ownStill, .ownStill, .displayPicture])
    }

    // MARK: Front-to-back order (the owner's MacBook, 2026-12-04)

    /// 1736 x 1133 pt at 2x with a notch: the menu bar is 45 pt, tiled windows sit 6 pt below it and above the
    /// bottom, 1076 pt tall. Frames are AppKit (y up).
    private let macBook = CGRect(x: 0, y: 0, width: 1_736, height: 1_133)
    private let ownPid: pid_t = 99
    private func tile(_ x: CGFloat, _ width: CGFloat) -> CGRect {
        CGRect(x: x, y: 6, width: width, height: 1_076)
    }

    private func server(
        _ id: UInt32, pid: pid_t, _ owner: String, layer: Int = 0, alpha: Double = 1, sharing: Int = 1, _ frame: CGRect
    ) -> OverviewDisplayCrop.ServerWindow {
        .init(id: id, pid: pid, ownerName: owner, layer: layer, alpha: alpha, sharingState: sharing, frame: frame)
    }

    private func managed(_ id: UInt32, _ app: String, _ frame: CGRect, drawn: Bool = true) -> OverviewDisplayCrop.Window {
        .init(frame: frame, isDrawn: drawn, windowId: id, appName: app)
    }

    /// The system's windows as `CGWindowListCopyWindowInfo` listed them on the owner's Mac, front to back, around
    /// `middle` (the managed windows in their order): a menu-bar helper spread over the whole display at level 26,
    /// the menu bar, this app's 1 pt edge panels, then below the windows a zero-alpha helper, desktop widgets, the
    /// desktop and the wallpaper.
    private func ownersScreen(_ middle: [OverviewDisplayCrop.ServerWindow]) -> [OverviewDisplayCrop.ServerWindow] {
        [
            server(900, pid: 10, "MenuBarAgent", layer: 26, macBook),
            server(901, pid: 11, "Window Server", layer: 24, CGRect(x: 0, y: 1_088, width: 1_736, height: 45)),
            server(902, pid: ownPid, "ZmniWM Dev", layer: 19, CGRect(x: 1_735, y: 0, width: 1, height: 1_088)),
            server(903, pid: ownPid, "ZmniWM Dev", layer: 19, CGRect(x: 0, y: 0, width: 1, height: 1_088))
        ] + middle + [
            server(904, pid: 12, "BetterDisplay", alpha: 0, CGRect(x: 0, y: 0, width: 1, height: 1)),
            server(905, pid: 13, "Notification Center", layer: -2_147_483_601, CGRect(x: 8, y: 720, width: 360, height: 180)),
            server(906, pid: 14, "Finder", layer: Int(CGWindowLevelForKey(.desktopIconWindow)), macBook),
            server(907, pid: 15, "WindowManager", layer: Int(CGWindowLevelForKey(.desktopWindow)), macBook)
        ]
    }

    /// The state behind `crops=0 crop_skip=no_eligible_window` at 13:01: a 1148 pt column fully on screen, a 50%
    /// column cut by the left edge, System Settings parked with the tile, the rest parked 1 pt inside the right edge.
    /// The menu-bar helper over the whole display was counted as a window over every card; it draws nothing there.
    func testTheOwnersStripCutsTheColumnFullyOnScreen() {
        let claude = tile(583, 1_148)
        let slack = tile(-282, 859)
        let settings = CGRect(x: -739, y: 213, width: 740, height: 625)
        let chrome = tile(1_735, 1_724)
        let windows = [
            managed(4, "Claude", claude), managed(5, "Slack", slack), managed(6, "System Settings", settings),
            managed(8, "Google Chrome", chrome)
        ]
        let order = ownersScreen([
            server(4, pid: 20, "Claude", claude), server(5, pid: 21, "Slack", slack),
            server(6, pid: 22, "System Settings", settings), server(8, pid: 23, "Google Chrome", chrome)
        ])
        let verdicts = OverviewDisplayCrop.verdicts(
            for: windows, displayFrame: macBook, serverOrder: order, ownProcess: ownPid
        )
        XCTAssertEqual(verdicts, [
            .displayPicture,
            .ownStill(.init(reason: .off, by: "display", byFrame: macBook)),
            .offDisplay,
            .offDisplay
        ])
    }

    func testTwoHalfColumnsFillingTheScreenAreBothCut() {
        let left = tile(6, 859)
        let right = tile(871, 859)
        let sources = OverviewDisplayCrop.sources(
            for: [managed(1, "Slack", left), managed(2, "Telegram", right)],
            displayFrame: macBook,
            serverOrder: ownersScreen([server(2, pid: 21, "Telegram", right), server(1, pid: 20, "Slack", left)]),
            ownProcess: ownPid
        )
        XCTAssertEqual(sources, [.displayPicture, .displayPicture])
    }

    /// Only what is in front counts: the same unmanaged window covers the card when above it, and is hidden by it
    /// when below.
    func testAnUnmanagedWindowCountsOnlyWhenInFrontOfTheCard() {
        let claude = tile(583, 1_148)
        let other = CGRect(x: 900, y: 300, width: 500, height: 400)
        let windows = [managed(4, "Claude", claude)]
        let above = OverviewDisplayCrop.verdicts(
            for: windows, displayFrame: macBook,
            serverOrder: ownersScreen([server(50, pid: 30, "Raycast", other), server(4, pid: 20, "Claude", claude)]),
            ownProcess: ownPid
        )
        XCTAssertEqual(above, [.ownStill(.init(reason: .foreign, by: "Raycast", byFrame: other))])
        let below = OverviewDisplayCrop.verdicts(
            for: windows, displayFrame: macBook,
            serverOrder: ownersScreen([server(4, pid: 20, "Claude", claude), server(50, pid: 30, "Raycast", other)]),
            ownProcess: ownPid
        )
        XCTAssertEqual(below, [.displayPicture])
    }

    func testANotificationBannerOverAWindowKeepsItOutOfThePicture() {
        let left = tile(6, 859)
        let right = tile(871, 859)
        let banner = CGRect(x: 1_364, y: 1_000, width: 360, height: 80)
        let verdicts = OverviewDisplayCrop.verdicts(
            for: [managed(1, "Slack", left), managed(2, "Telegram", right)],
            displayFrame: macBook,
            serverOrder: ownersScreen([
                server(60, pid: 31, "NotificationCenter", layer: 23, banner),
                server(1, pid: 20, "Slack", left), server(2, pid: 21, "Telegram", right)
            ]),
            ownProcess: ownPid
        )
        XCTAssertEqual(verdicts, [
            .displayPicture, .ownStill(.init(reason: .foreign, by: "NotificationCenter", byFrame: banner))
        ])
    }

    /// A floating member of the desktop tile hanging over a tiled window covers it; the member itself, in front, is
    /// cut.
    func testAFloatingWindowInFrontOfATileCoversOnlyTheTile() {
        let column = tile(583, 1_148)
        let settings = CGRect(x: 400, y: 300, width: 740, height: 625)
        let verdicts = OverviewDisplayCrop.verdicts(
            for: [managed(4, "Claude", column), managed(6, "System Settings", settings)],
            displayFrame: macBook,
            serverOrder: ownersScreen([
                server(6, pid: 22, "System Settings", settings), server(4, pid: 20, "Claude", column)
            ]),
            ownProcess: ownPid
        )
        XCTAssertEqual(verdicts, [
            .ownStill(.init(reason: .overlap, by: "System Settings", byFrame: settings)), .displayPicture
        ])
    }

    func testAnInactiveTabInFrontOfTheShownTabCoversItAndBehindItDoesNot() {
        let column = tile(583, 1_148)
        let windows = [managed(4, "Claude", column), managed(7, "Claude", column, drawn: false)]
        let hiddenInFront = OverviewDisplayCrop.verdicts(
            for: windows, displayFrame: macBook,
            serverOrder: ownersScreen([server(7, pid: 20, "Claude", column), server(4, pid: 20, "Claude", column)]),
            ownProcess: ownPid
        )
        XCTAssertEqual(hiddenInFront, [.ownStill(.init(reason: .tab, by: "Claude", byFrame: column)), .offDisplay])
        let hiddenBehind = OverviewDisplayCrop.verdicts(
            for: windows, displayFrame: macBook,
            serverOrder: ownersScreen([server(4, pid: 20, "Claude", column), server(7, pid: 20, "Claude", column)]),
            ownProcess: ownPid
        )
        XCTAssertEqual(hiddenBehind, [.displayPicture, .offDisplay])
    }

    /// This app's panels are left out of the picture, whatever their level and size: the Overview panel ordered in
    /// transparently over the whole display, a tab rail over a column's edge, the tile's frame on the desktop.
    func testThisAppsOwnPanelsNeverCount() {
        let column = tile(583, 1_148)
        let verdicts = OverviewDisplayCrop.verdicts(
            for: [managed(4, "Claude", column)],
            displayFrame: macBook,
            serverOrder: ownersScreen([
                server(70, pid: ownPid, "ZmniWM Dev", layer: 101, macBook),
                server(71, pid: ownPid, "ZmniWM Dev", layer: 3, CGRect(x: 583, y: 1_060, width: 1_148, height: 24)),
                server(4, pid: 20, "Claude", column),
                server(72, pid: ownPid, "ZmniWM Dev", layer: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1, macBook)
            ]),
            ownProcess: ownPid
        )
        XCTAssertEqual(verdicts, [.displayPicture])
    }

    /// Helpers that keep a window over everything but draw nothing there: fully transparent, kept out of captures,
    /// or a see-through overlay spread over the whole display above the windows (a screen-recording tool's). A
    /// display-sized window at the normal level is an app's window and does count.
    func testInvisibleAndCaptureExcludedHelpersNeverCount() {
        let column = tile(583, 1_148)
        let windows = [managed(4, "Claude", column)]
        func verdict(_ helper: OverviewDisplayCrop.ServerWindow) -> OverviewDisplayCrop.Verdict? {
            OverviewDisplayCrop.verdicts(
                for: windows, displayFrame: macBook,
                serverOrder: ownersScreen([helper, server(4, pid: 20, "Claude", column)]),
                ownProcess: ownPid
            ).first
        }
        XCTAssertEqual(verdict(server(80, pid: 40, "Helper", layer: 1_000, alpha: 0, macBook)), .displayPicture)
        XCTAssertEqual(verdict(server(81, pid: 41, "Recorder", layer: 0, sharing: 0, macBook)), .displayPicture)
        XCTAssertEqual(verdict(server(82, pid: 42, "Screen Studio", layer: 102, macBook)), .displayPicture)
        XCTAssertEqual(
            verdict(server(83, pid: 43, "Notes", layer: 0, macBook)),
            .ownStill(.init(reason: .foreign, by: "Notes", byFrame: macBook))
        )
        XCTAssertEqual(
            verdict(server(84, pid: 44, "", layer: 3, CGRect(x: 600, y: 600, width: 300, height: 200))),
            .ownStill(.init(reason: .foreign, by: "layer:3", byFrame: CGRect(x: 600, y: 600, width: 300, height: 200)))
        )
    }

    /// The Dock, the menu bar and its status items are left out by their level even where they meet a window; the
    /// same rectangle at a floating level counts.
    func testTheDockMenuBarAndStatusItemsNeverCount() {
        let window = CGRect(x: 100, y: 0, width: 1_200, height: 1_133)
        let dock = CGRect(x: 300, y: 0, width: 1_100, height: 70)
        let menuBar = CGRect(x: 0, y: 1_088, width: 1_736, height: 45)
        let statusItem = CGRect(x: 1_000, y: 1_088, width: 40, height: 45)
        let windows = [managed(4, "Claude", window)]
        let ignored = OverviewDisplayCrop.verdicts(
            for: windows, displayFrame: macBook,
            serverOrder: [
                server(91, pid: 50, "Dock", layer: Int(CGWindowLevelForKey(.dockWindow)), dock),
                server(92, pid: 51, "Window Server", layer: Int(CGWindowLevelForKey(.mainMenuWindow)), menuBar),
                server(93, pid: 52, "Control Centre", layer: Int(CGWindowLevelForKey(.statusWindow)), statusItem),
                server(4, pid: 20, "Claude", window)
            ],
            ownProcess: ownPid
        )
        XCTAssertEqual(ignored, [.displayPicture])
        let floating = OverviewDisplayCrop.verdicts(
            for: windows, displayFrame: macBook,
            serverOrder: [server(94, pid: 53, "Palette", layer: 3, dock), server(4, pid: 20, "Claude", window)],
            ownProcess: ownPid
        )
        XCTAssertEqual(floating, [.ownStill(.init(reason: .foreign, by: "Palette", byFrame: dock))])
    }

    /// A parked neighbour in front of the column shows 1 pt and covers nothing.
    func testParkedNeighboursInFrontOverlapNothing() {
        let column = tile(6, 1_724)
        let right = tile(1_735, 859)
        let left = tile(-858, 859)
        let verdicts = OverviewDisplayCrop.verdicts(
            for: [managed(1, "Figma", column), managed(2, "Telegram", left), managed(3, "Grok Bot", right)],
            displayFrame: macBook,
            serverOrder: ownersScreen([
                server(3, pid: 22, "Grok Bot", right), server(2, pid: 21, "Telegram", left),
                server(1, pid: 20, "Figma", column)
            ]),
            ownProcess: ownPid
        )
        XCTAssertEqual(verdicts, [.displayPicture, .offDisplay, .offDisplay])
    }

    func testAWindowTheServerDoesNotListOnScreenIsNotCut() {
        let column = tile(583, 1_148)
        let verdicts = OverviewDisplayCrop.verdicts(
            for: [managed(4, "Claude", column)], displayFrame: macBook,
            serverOrder: ownersScreen([]), ownProcess: ownPid
        )
        XCTAssertEqual(verdicts, [.ownStill(.init(reason: .unlisted))])
    }

    /// Without the window server's list (or a window's id) the managed windows are checked against each other, and
    /// nothing else counts.
    func testWithoutTheServerListOnlyManagedWindowsAreCheckedBothWays() {
        let column = tile(583, 1_148)
        let settings = CGRect(x: 400, y: 300, width: 740, height: 625)
        let verdicts = OverviewDisplayCrop.verdicts(
            for: [managed(4, "Claude", column), managed(6, "System Settings", settings)], displayFrame: macBook
        )
        XCTAssertEqual(verdicts.map(\.rejection?.reason), [.overlap, .overlap])
    }

    func testServerWindowsKeepTheOrderAndConvertToAppKit() {
        func entry(_ id: Int, layer: Int, alpha: Double? = nil, sharing: Int? = nil) -> [String: Any] {
            var entry: [String: Any] = [
                kCGWindowNumber as String: id, kCGWindowOwnerPID as String: 7, kCGWindowLayer as String: layer,
                kCGWindowOwnerName as String: "App",
                kCGWindowBounds as String: ["X": 10, "Y": 20, "Width": 300, "Height": 100]
            ]
            if let alpha { entry[kCGWindowAlpha as String] = alpha }
            if let sharing { entry[kCGWindowSharingState as String] = sharing }
            return entry
        }
        var noBounds = entry(4, layer: 0)
        noBounds.removeValue(forKey: kCGWindowBounds as String)
        let windows = OverviewDisplayCrop.serverWindows(
            from: [entry(3, layer: 25, alpha: 0.5, sharing: 0), noBounds, entry(1, layer: 0)],
            toAppKit: { CGRect(x: $0.minX, y: 1_133 - $0.maxY, width: $0.width, height: $0.height) }
        )
        XCTAssertEqual(windows.map(\.id), [3, 1])
        XCTAssertEqual(windows.first?.layer, 25)
        XCTAssertEqual(windows.first?.alpha, 0.5)
        XCTAssertEqual(windows.first?.sharingState, 0)
        XCTAssertEqual(windows.first?.ownerName, "App")
        XCTAssertEqual(windows.first?.frame, CGRect(x: 10, y: 1_013, width: 300, height: 100))
        XCTAssertEqual(windows.last?.alpha, 1)
        XCTAssertEqual(windows.last?.sharingState, 1)
    }

    // MARK: Log

    func testReasonCountsInReasonOrderWithoutZeros() {
        let counts = OverviewDisplayCrop.reasonCounts([
            .init(reason: .foreign), .init(reason: .off), .init(reason: .overlap), .init(reason: .foreign),
            .init(reason: .off), .init(reason: .tab)
        ])
        XCTAssertEqual(counts, "off:2,tab:1,overlap:1,foreign:2")
        XCTAssertNil(OverviewDisplayCrop.reasonCounts([]))
    }

    func testTheExplainedRejectionIsTheFirstThatIsNotJustOffScreen() {
        let off = (appName: "Slack", frame: tile(-282, 859), rejection: OverviewDisplayCrop.Rejection(reason: .off))
        let covered = (
            appName: "Claude", frame: tile(583, 1_148),
            rejection: OverviewDisplayCrop.Rejection(reason: .foreign, by: "MenuBarAgent", byFrame: macBook)
        )
        XCTAssertEqual(OverviewDisplayCrop.explained([off, covered])?.appName, "Claude")
        XCTAssertEqual(OverviewDisplayCrop.explained([off])?.appName, "Slack")
        XCTAssertNil(OverviewDisplayCrop.explained([]))
    }

    func testRejectLineFormat() {
        XCTAssertEqual(
            OverviewDisplayCrop.rejectLine(
                appName: "Claude",
                frame: CGRect(x: 583, y: 6, width: 1_148, height: 1_076),
                rejection: .init(reason: .foreign, by: "MenuBarAgent", byFrame: macBook)
            ),
            "overview_crop_reject window=Claude reason=foreign by=MenuBarAgent frames=583,6,1148x1076 0,0,1736x1133"
        )
        XCTAssertEqual(
            OverviewDisplayCrop.rejectLine(
                appName: "", frame: CGRect(x: 0.4, y: 5.6, width: 10, height: 10), rejection: .init(reason: .unlisted)
            ),
            "overview_crop_reject window=- reason=unlisted by=- frames=0,6,10x10 -"
        )
    }

    func testAnOverlapJustPastTheToleranceCounts() {
        let sources = OverviewDisplayCrop.sources(for: [
            .init(frame: CGRect(x: 0, y: 0, width: 503, height: 800)),
            .init(frame: CGRect(x: 500, y: 0, width: 500, height: 800))
        ], displayFrame: display)
        XCTAssertEqual(sources, [.ownStill, .ownStill])
    }

    func testAnInactiveTabStackedUnderTheActiveOneBlocksTheCrop() {
        let frame = CGRect(x: 100, y: 0, width: 600, height: 800)
        let sources = OverviewDisplayCrop.sources(
            for: [.init(frame: frame), .init(frame: frame)],
            displayFrame: display
        )
        XCTAssertEqual(sources, [.ownStill, .ownStill])
    }

    func testPartlyOffScreenAndFullscreenWindowsGetTheirOwnStills() {
        let sources = OverviewDisplayCrop.sources(for: [
            .init(frame: CGRect(x: 900, y: 0, width: 300, height: 800)),
            .init(frame: display, isNativeFullscreen: true)
        ], displayFrame: display)
        XCTAssertEqual(sources, [.ownStill, .ownStill])
    }

    func testParkedWindowsAndEdgeSliversAreOffTheDisplayAndOverlapNothing() {
        let sources = OverviewDisplayCrop.sources(for: [
            .init(frame: CGRect(x: 2_000, y: 0, width: 500, height: 800)),
            .init(frame: CGRect(x: 999, y: 0, width: 500, height: 800)),
            .init(frame: CGRect(x: 500, y: 0, width: 500, height: 800)),
            .init(frame: .zero)
        ], displayFrame: display)
        XCTAssertEqual(sources, [.offDisplay, .offDisplay, .displayPicture, .offDisplay])
    }

    /// The strip as it is on screen: tiles 6 pt apart, the shown tab of a tabbed column with its hidden tab sharing
    /// the column's frame, a neighbour parked at each edge with half a point showing, a float in the desktop tile
    /// overlapping nothing, and one hanging over a tile. Every tile but the one under the float is cut from the
    /// picture.
    func testTiledWindowsSixPointsApartWithTabsAndParkedNeighboursComeFromThePicture() {
        let screen = CGRect(x: 0, y: 0, width: 1_728, height: 1_117)
        let top: CGFloat = 1_117 - 38
        func tile(_ x: CGFloat, _ width: CGFloat) -> CGRect {
            CGRect(x: x, y: 6, width: width, height: top - 6)
        }
        let first = tile(6, 560)
        let tabbed = tile(first.maxX + 6, 560)
        let third = tile(tabbed.maxX + 6, 584)
        let sources = OverviewDisplayCrop.sources(for: [
            .init(frame: first),
            .init(frame: tabbed),
            .init(frame: tabbed, isDrawn: false),
            .init(frame: third),
            .init(frame: CGRect(x: -899.5, y: 6, width: 900, height: top - 6)),
            .init(frame: CGRect(x: 1_727.5, y: 6, width: 900, height: top - 6)),
            .init(frame: CGRect(x: 300, y: 300, width: 200, height: 150)),
            .init(frame: CGRect(x: third.minX + 50, y: 200, width: 300, height: 200))
        ], displayFrame: screen)
        XCTAssertEqual(sources, [
            .ownStill, .displayPicture, .offDisplay, .ownStill, .offDisplay, .offDisplay, .ownStill, .ownStill
        ])
    }

    func testTilesSixPointsApartNeverCountAsOverlapping() {
        let sources = OverviewDisplayCrop.sources(for: [
            .init(frame: CGRect(x: 6, y: 6, width: 491, height: 788)),
            .init(frame: CGRect(x: 503, y: 6, width: 491, height: 788))
        ], displayFrame: display)
        XCTAssertEqual(sources, [.displayPicture, .displayPicture])
    }

    /// The hidden tab of a tabbed column is not drawn: it neither blocks its shown tab nor gets cut itself.
    func testAHiddenTabNeitherBlocksTheShownTabNorIsCut() {
        let column = CGRect(x: 100, y: 0, width: 600, height: 800)
        let sources = OverviewDisplayCrop.sources(
            for: [.init(frame: column), .init(frame: column, isDrawn: false)],
            displayFrame: display
        )
        XCTAssertEqual(sources, [.displayPicture, .offDisplay])
    }

    // MARK: The crop on a layer

    /// Renders a layer through Core Animation's software renderer: a picture whose top half is red and bottom half
    /// blue, cropped to a window in the top half of the screen, must show red.
    @MainActor
    func testTheCropShowsTheWindowsOwnRowsOnALayer() throws {
        let picture = try makeTwoBandPicture(width: 8, height: 8)
        let screen = CGRect(x: 0, y: 0, width: 8, height: 8)
        let topWindow = CGRect(x: 0, y: 4, width: 8, height: 4)
        let bottomWindow = CGRect(x: 0, y: 0, width: 8, height: 4)
        XCTAssertEqual(try renderedColor(picture, window: topWindow, screen: screen), .red)
        XCTAssertEqual(try renderedColor(picture, window: bottomWindow, screen: screen), .blue)
    }

    func testACropSharesTheSurfaceAndCountsOnlyItsRectangle() throws {
        let picture = try makeOverviewPreviewFrame(width: 200, height: 100)
        let crop = OverviewPreviewFrame(cropping: picture, to: CGRect(x: 0.5, y: 0, width: 0.5, height: 1))
        XCTAssertTrue(crop.surface === picture.surface)
        XCTAssertTrue(crop.isDisplayCrop)
        XCTAssertFalse(picture.isDisplayCrop)
        XCTAssertEqual(crop.contentPixelCount, 10_000)
        XCTAssertEqual(picture.contentPixelCount, 20_000)
        let handle = WindowHandle(id: WindowToken(pid: 1, windowId: 1))
        XCTAssertTrue(crop.covers(OverviewPreviewRequest(handle: handle, pixelWidth: 100, pixelHeight: 100)))
        XCTAssertFalse(crop.covers(OverviewPreviewRequest(handle: handle, pixelWidth: 120, pixelHeight: 100)))
    }

    private func assertRect(_ actual: CGRect?, _ expected: CGRect, file: StaticString = #filePath, line: UInt = #line) {
        guard let actual else { return XCTFail("No rectangle", file: file, line: line) }
        XCTAssertEqual(actual.minX, expected.minX, accuracy: 1e-9, file: file, line: line)
        XCTAssertEqual(actual.minY, expected.minY, accuracy: 1e-9, file: file, line: line)
        XCTAssertEqual(actual.width, expected.width, accuracy: 1e-9, file: file, line: line)
        XCTAssertEqual(actual.height, expected.height, accuracy: 1e-9, file: file, line: line)
    }

    private enum Band {
        case red, blue, other
    }

    private func makeTwoBandPicture(width: Int, height: Int) throws -> OverviewPreviewFrame {
        let picture = try makeOverviewPreviewFrame(width: width, height: height)
        let surface = picture.surface
        XCTAssertEqual(surface.lock(options: [], seed: nil), 0)
        let bytes = surface.baseAddress.assumingMemoryBound(to: UInt8.self)
        for row in 0 ..< height {
            for column in 0 ..< width {
                let offset = row * surface.bytesPerRow + column * 4
                // BGRA: the first rows of memory are the top of the picture.
                bytes[offset] = row < height / 2 ? 0 : 255
                bytes[offset + 1] = 0
                bytes[offset + 2] = row < height / 2 ? 255 : 0
                bytes[offset + 3] = 255
            }
        }
        XCTAssertEqual(surface.unlock(options: [], seed: nil), 0)
        return picture
    }

    @MainActor
    private func renderedColor(_ picture: OverviewPreviewFrame, window: CGRect, screen: CGRect) throws -> Band {
        let rect = try XCTUnwrap(OverviewDisplayCrop.contentsRect(
            windowFrame: window, displayFrame: screen,
            pictureWidth: picture.surface.width, pictureHeight: picture.surface.height
        ))
        let crop = OverviewPreviewFrame(cropping: picture, to: rect)
        let layer = CALayer()
        layer.frame = CGRect(x: 0, y: 0, width: 16, height: 16)
        layer.contentsGravity = .resize
        layer.contents = crop.surface
        layer.contentsRect = crop.contentsRect
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 64,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        layer.render(in: context)
        let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        let offset = (8 * 16 + 8) * 4
        let red = pixels[offset]
        let blue = pixels[offset + 2]
        if red > 200, blue < 50 { return .red }
        if blue > 200, red < 50 { return .blue }
        return .other
    }
}
