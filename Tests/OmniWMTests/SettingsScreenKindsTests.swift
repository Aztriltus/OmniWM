// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

@testable import OmniWM
import XCTest

/// Which kinds of screen settings lists, given the screens connected.
final class SettingsScreenKindsTests: XCTestCase {
    private let laptop = ScreenKind.classify(isBuiltIn: true, widthInPoints: 1512)
    private let external = ScreenKind.classify(isBuiltIn: false, widthInPoints: 2560)
    private let large = ScreenKind.classify(isBuiltIn: false, widthInPoints: 3840)

    private func shown(_ connected: [ScreenKind], fallback: ScreenKind = .large) -> [ScreenKind] {
        ScreenKind.shown(forConnected: connected, fallback: fallback)
    }

    func testLaptopAloneShowsLaptopOnly() {
        XCTAssertEqual(shown([laptop]), [.laptop])
    }

    func testLaptopWithAnExternalShowsBoth() {
        XCTAssertEqual(shown([laptop, external]), [.laptop, .external])
    }

    func testLidClosedShowsOnlyTheExternal() {
        XCTAssertEqual(shown([external]), [.external])
        XCTAssertEqual(shown([large]), [.large])
    }

    func testTwoScreensOfOneKindShowItOnce() {
        XCTAssertEqual(shown([external, external]), [.external])
    }

    func testLaptopWithALargeScreenSkipsExternal() {
        XCTAssertEqual(shown([laptop, large]), [.laptop, .large])
    }

    func testOrderFollowsTheKindsNotTheScreens() {
        XCTAssertEqual(shown([large, external, laptop, external]), [.laptop, .external, .large])
    }

    func testNoScreenFallsBackToTheKindBeingTiled() {
        XCTAssertEqual(shown([], fallback: .external), [.external])
        XCTAssertEqual(shown([], fallback: .laptop), [.laptop])
    }

    func testTheFallbackIsNotAddedWhenAScreenIsConnected() {
        XCTAssertEqual(shown([laptop], fallback: .large), [.laptop])
    }
}
