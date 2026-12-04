// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import OmniWM
import QuartzCore
import XCTest

@MainActor
final class OverviewCaptionTests: XCTestCase {
    /// At rest the app icon sits large in the middle of the card and the title is hidden; under the pointer the
    /// icon shrinks away and the title shows on one line under the card.
    func testACardShowsItsIconAtRestAndItsTitleWhenActive() throws {
        let item = makeItem(height: 200)
        let layers = OverviewWindowLayer()
        layers.updateContent(item, contentsScale: 2)
        layers.updateGeometry(item, frame: item.overviewFrame, state: state())
        XCTAssertEqual(layers.emphasis, .resting)
        XCTAssertEqual(layers.icon.opacity, 1)
        XCTAssertEqual(layers.title.opacity, 0)
        XCTAssertEqual(layers.icon.frame.width, OverviewCardEmphasis.iconSide(for: item.overviewFrame.size))
        XCTAssertEqual(layers.icon.frame.midX, layers.root.bounds.midX, accuracy: 0.001)
        XCTAssertEqual(layers.icon.frame.midY, layers.root.bounds.midY, accuracy: 0.001)

        layers.updateEmphasis(item, state: state(hovered: item.handle))
        XCTAssertEqual(layers.emphasis, .active)
        XCTAssertEqual(layers.icon.opacity, 0)
        XCTAssertEqual(layers.title.opacity, 1)
        XCTAssertEqual(layers.title.string as? String, "Document")
        XCTAssertEqual(layers.title.truncationMode, .end)
        XCTAssertLessThan(layers.title.frame.maxY, layers.root.bounds.minY)
        layers.updateEmphasis(item, state: state(selected: item.handle))
        XCTAssertEqual(layers.emphasis, .active)
        layers.updateEmphasis(item, state: state())
        XCTAssertEqual(layers.emphasis, .resting)
        XCTAssertEqual(layers.icon.opacity, 1)
    }

    func testTheIconNeverOverflowsASmallCard() {
        let layers = OverviewWindowLayer()
        let item = makeItem(height: 30)
        layers.updateContent(item, contentsScale: 2)
        layers.updateGeometry(item, frame: item.overviewFrame, state: state())
        XCTAssertLessThanOrEqual(layers.icon.frame.height, 30 * 0.8 + 0.001)
        XCTAssertTrue(layers.root.bounds.contains(layers.icon.frame))
    }

    private func makeItem(height: CGFloat = 100) -> OverviewWindowItem {
        OverviewWindowItem(
            handle: WindowHandle(id: WindowToken(pid: 1, windowId: 1)),
            windowId: 1,
            workspaceId: UUID(),
            title: "Document",
            appName: "Editor",
            appIcon: nil,
            originalFrame: CGRect(x: 0, y: 0, width: 400, height: height * 2),
            overviewFrame: CGRect(x: 20, y: 30, width: 200, height: height),
            matchesSearch: true
        )
    }

    private func state(selected: WindowHandle? = nil, hovered: WindowHandle? = nil) -> OverviewRenderState {
        OverviewRenderState(
            searchQuery: "",
            selectedWindowHandle: selected,
            hoveredWindowHandle: hovered,
            closeButtonHovered: false,
            progress: 1,
            bounds: CGRect(x: 0, y: 0, width: 800, height: 600),
            palette: .default
        )
    }
}
