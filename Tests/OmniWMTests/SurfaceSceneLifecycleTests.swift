// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import OmniWM
import XCTest

@MainActor
final class SurfaceSceneLifecycleTests: XCTestCase {
    func testReplacingSurfaceIDRemovesPreviousObjectReverseIndex() {
        let scene = SurfaceScene()
        let firstWindow = NSPanel()
        let secondWindow = NSPanel()
        scene.beginRuntimeCapture()

        scene.register(window: firstWindow, node: node(id: "shared", window: firstWindow))
        scene.register(window: secondWindow, node: node(id: "shared", window: secondWindow))

        XCTAssertFalse(scene.contains(window: firstWindow))
        XCTAssertTrue(scene.contains(window: secondWindow))
        scene.unregister(window: firstWindow)
        XCTAssertTrue(scene.contains(window: secondWindow))
        let snapshot = scene.runtimeSnapshot()
        XCTAssertEqual(snapshot.total, 1)
        XCTAssertEqual(snapshot.reverseEntries, secondWindow.windowNumber > 0 ? 2 : 1)
        XCTAssertEqual(snapshot.orphanReverseEntries, 0)
        XCTAssertEqual(snapshot.highWater, 1)

        scene.unregister(id: "shared")
        XCTAssertFalse(scene.contains(window: secondWindow))
        XCTAssertEqual(scene.runtimeSnapshot().total, 0)
        firstWindow.close()
        secondWindow.close()
    }

    func testDeallocatedWindowBackedNodeIsInvisibleAndReapedOnNumberLookup() {
        let scene = SurfaceScene()
        weak var releasedWindow: NSPanel?
        autoreleasepool {
            let window = NSPanel()
            releasedWindow = window
            scene.register(window: window, node: SurfaceScene.SurfaceNode(
                id: "ephemeral",
                policy: SurfacePolicy(
                    kind: .utility,
                    hitTestPolicy: .interactive,
                    capturePolicy: .excluded,
                    suppressesManagedFocusRecovery: true
                ),
                window: window,
                windowObjectIdentifier: ObjectIdentifier(window),
                windowNumber: 92,
                frameProvider: nil,
                visibilityProvider: nil
            ))
            window.close()
        }

        XCTAssertNil(releasedWindow)
        XCTAssertTrue(scene.visibleSurfaceIDs().isEmpty)
        XCTAssertTrue(scene.isCaptureEligible(windowNumber: 92))
        XCTAssertFalse(scene.contains(windowNumber: 92))
        XCTAssertEqual(scene.runtimeSnapshot().total, 0)
        XCTAssertEqual(scene.runtimeSnapshot().reverseEntries, 0)
    }

    func testWindowReusingADeallocatedRegistrationAddressIsNotContained() throws {
        let scene = SurfaceScene()
        var stale = Set<ObjectIdentifier>()
        autoreleasepool {
            for index in 0 ..< 200 {
                let window = NSPanel()
                stale.insert(ObjectIdentifier(window))
                scene.register(window: window, node: node(id: "leaked-\(index)", window: window))
                window.close()
            }
        }
        let candidates = (0 ..< 200).map { _ in NSPanel() }
        defer { candidates.forEach { $0.close() } }
        let reused = try XCTUnwrap(
            candidates.first { stale.contains(ObjectIdentifier($0)) },
            "allocator did not reuse a released window address"
        )
        XCTAssertFalse(scene.contains(window: reused))
    }

    private func node(id: String, window: NSWindow) -> SurfaceScene.SurfaceNode {
        SurfaceScene.SurfaceNode(
            id: id,
            policy: SurfacePolicy(
                kind: .utility,
                hitTestPolicy: .passthrough,
                capturePolicy: .excluded,
                suppressesManagedFocusRecovery: false
            ),
            window: window,
            windowObjectIdentifier: ObjectIdentifier(window),
            windowNumber: window.windowNumber > 0 ? window.windowNumber : nil,
            frameProvider: nil,
            visibilityProvider: nil
        )
    }
}
