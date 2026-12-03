// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import OmniWM
import QuartzCore
import XCTest

@MainActor
final class OverviewRibbonBehaviorTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)

    func testShortStripClippedAtLeadingEdgeCanPanWhileFloatingCardStaysFixed() throws {
        let fixture = makeFixture(
            frames: [CGRect(x: -700, y: 100, width: 200, height: 500)],
            floatingFrame: CGRect(x: 200, y: 150, width: 250, height: 200)
        )
        var layout = makeLayout(fixture)
        let section = try XCTUnwrap(layout.workspaceSections.first)
        let tile = try XCTUnwrap(layout.window(for: fixture.handles[0]))
        let floating = try XCTUnwrap(layout.window(for: fixture.handles[1]))
        XCTAssertLessThan(tile.overviewFrame.minX, section.ribbonFrame.minX)
        XCTAssertLessThan(tile.overviewFrame.width, section.ribbonFrame.width)
        XCTAssertTrue(layout.panStrip(fixture.workspaceId, by: section.ribbonFrame.minX - tile.overviewFrame.minX))
        XCTAssertEqual(layout.window(for: tile.handle)?.overviewFrame.minX, section.ribbonFrame.minX)
        XCTAssertEqual(layout.window(for: floating.handle)?.overviewFrame, floating.overviewFrame)
        XCTAssertFalse(floating.isTiled)
    }

    func testPendingPanUsesDesktopUnitsAcrossZoomChanges() throws {
        let fixture = makeFixture(frames: [
            CGRect(x: -1200, y: 100, width: 400, height: 500),
            CGRect(x: 1200, y: 100, width: 400, height: 500)
        ])
        var original = makeLayout(fixture)
        let section = try XCTUnwrap(original.workspaceSections.first)
        let desktopPan: CGFloat = 80
        XCTAssertTrue(original.panStrip(fixture.workspaceId, by: desktopPan * section.contentScale))
        XCTAssertEqual(try XCTUnwrap(original.stripPanByWorkspace[fixture.workspaceId]), desktopPan)
        let baseline = makeLayout(fixture, zoom: 1.4)
        let rebuilt = makeLayout(fixture, zoom: 1.4, pans: original.stripPanByWorkspace)
        let newScale = try XCTUnwrap(rebuilt.workspaceSections.first).contentScale
        for handle in fixture.handles {
            let before = try XCTUnwrap(baseline.window(for: handle))
            let after = try XCTUnwrap(rebuilt.window(for: handle))
            XCTAssertEqual(
                after.overviewFrame.minX - before.overviewFrame.minX,
                desktopPan * newScale
            )
            XCTAssertEqual(after.overviewFrame.size, before.overviewFrame.size)
        }
        XCTAssertEqual(try XCTUnwrap(rebuilt.stripPanByWorkspace[fixture.workspaceId]), desktopPan)
    }

    func testFloatingPreviewUsesUnparkedFrameWithoutChangingOriginalAnimationFrame() throws {
        let parked = CGRect(x: -20000, y: 100, width: 400, height: 300)
        let visible = CGRect(x: 100, y: 200, width: 400, height: 300)
        let fixture = makeFixture(
            frames: [CGRect(x: 500, y: 100, width: 400, height: 500)],
            floatingFrame: parked
        )
        let floating = fixture.handles[1]
        var windows = fixture.windows
        windows[floating]?.floatingPreviewFrame = visible
        let projections: [[WorkspaceDescriptor.ID: NiriOverviewWorkspaceSnapshot]] = [
            [:], [fixture.workspaceId: fixture.snapshot]
        ]
        for snapshots in projections {
            let layout = OverviewLayoutCalculator(screenFrame: screen, scale: 1).calculateLayout(
                workspaces: [OverviewWorkspaceLayoutItem(id: fixture.workspaceId, name: "Workspace", isActive: true)],
                windows: windows, niriSnapshotsByWorkspace: snapshots, searchQuery: ""
            )
            let section = try XCTUnwrap(layout.workspaceSections.first)
            let item = try XCTUnwrap(layout.window(for: floating))
            XCTAssertEqual(item.originalFrame, parked)
            XCTAssertEqual(item.overviewFrame, CGRect(
                x: section.visibleFrame.minX + visible.minX * section.contentScale,
                y: section.visibleFrame.minY + visible.minY * section.contentScale,
                width: visible.width * section.contentScale,
                height: visible.height * section.contentScale
            ))
            XCTAssertTrue(section.visibleFrame.contains(item.overviewFrame))
        }
    }

    func testVerticalStripPansAlongYAndClipsOverflowChrome() throws {
        let fixture = makeFixture(frames: [
            CGRect(x: 100, y: -900, width: 600, height: 300),
            CGRect(x: 100, y: 300, width: 600, height: 300),
            CGRect(x: 100, y: 1500, width: 600, height: 300)
        ], orientation: .vertical)
        var layout = makeLayout(fixture)
        let section = try XCTUnwrap(layout.workspaceSections.first)
        XCTAssertEqual(section.hiddenColumnsBefore, 1)
        XCTAssertEqual(section.hiddenColumnsAfter, 1)
        let pills = layout.overflowPills(for: section)
        XCTAssertEqual(pills.map(\.orientation), [.vertical, .vertical])
        XCTAssertEqual(pills.first?.frame.minY, section.ribbonFrame.minY)
        XCTAssertEqual(pills.last?.frame.maxY, section.ribbonFrame.maxY)
        let before = try XCTUnwrap(layout.window(for: fixture.handles[1])).overviewFrame
        let delta = 100 * section.contentScale
        XCTAssertTrue(layout.panStrip(fixture.workspaceId, by: delta))
        let after = try XCTUnwrap(layout.window(for: fixture.handles[1])).overviewFrame
        XCTAssertEqual(after.minX, before.minX)
        XCTAssertEqual(after.minY - before.minY, delta)

        let renderer = makeRenderer(layout)
        let columns = descendants(of: renderer.root).filter {
            $0.backgroundColor == OverviewRenderStyle.Colors.columnBackground
        }
        XCTAssertFalse(columns.isEmpty)
        for column in columns {
            let clip = try XCTUnwrap(column.superlayer)
            XCTAssertTrue(clip.masksToBounds)
            XCTAssertEqual(clip.frame, section.ribbonFrame)
        }
        XCTAssertTrue(columns.contains { column in
            guard let clip = column.superlayer else { return false }
            return !clip.bounds.contains(column.frame)
        })
    }

    func testTabControlsRevealOneMemberWithoutChangingItsGeometry() throws {
        let frame = CGRect(x: 100, y: 100, width: 600, height: 500)
        let fixture = makeFixture(frames: [frame, frame], tabbed: true)
        var layout = makeLayout(fixture)
        let section = try XCTUnwrap(layout.workspaceSections.first)
        XCTAssertEqual(layout.allWindows.filter(\.isDisplayed).map(\.handle), [fixture.handles[0]])
        let next = try XCTUnwrap(layout.tabControls(for: section).last)
        XCTAssertTrue(next.nextHandle === fixture.handles[1])
        let originalFrame = layout.window(for: fixture.handles[0])?.overviewFrame
        layout.revealTab(try XCTUnwrap(next.nextHandle))
        XCTAssertEqual(layout.allWindows.filter(\.isDisplayed).map(\.handle), [fixture.handles[1]])
        XCTAssertEqual(layout.window(for: fixture.handles[1])?.overviewFrame, originalFrame)
        let renderer = makeRenderer(layout)
        XCTAssertEqual(renderer.windowLayers[fixture.handles[0]]?.root.isHidden, true)
        XCTAssertEqual(renderer.windowLayers[fixture.handles[1]]?.root.isHidden, false)
    }

    func testSearchRevealsMatchingInactiveTab() throws {
        let frame = CGRect(x: 100, y: 100, width: 600, height: 500)
        let fixture = makeFixture(frames: [frame, frame], tabbed: true)
        let layout = makeLayout(fixture, query: "Window 2")
        let matching = try XCTUnwrap(layout.window(for: fixture.handles[1]))
        XCTAssertTrue(matching.matchesSearch)
        XCTAssertTrue(matching.isDisplayed)
        XCTAssertEqual(layout.window(for: fixture.handles[0])?.isDisplayed, false)
        let point = CGPoint(x: matching.overviewFrame.midX, y: matching.overviewFrame.midY)
        XCTAssertTrue(layout.windowAt(point: point)?.handle === matching.handle)
        let section = try XCTUnwrap(layout.workspaceSections.first)
        XCTAssertTrue(layout.tabControls(for: section).isEmpty)
    }

    func testTabControlsOnlyCycleMatchingMembersDuringSearch() throws {
        let frame = CGRect(x: 100, y: 100, width: 600, height: 500)
        let fixture = makeFixture(frames: Array(repeating: frame, count: 12), tabbed: true)
        var layout = makeLayout(fixture, query: "Window 1")
        let section = try XCTUnwrap(layout.workspaceSections.first)
        let controls = layout.tabControls(for: section)
        let control = try XCTUnwrap(controls.first)
        XCTAssertEqual(controls.count, 1)
        XCTAssertEqual([control.previousHandle, control.nextHandle], [nil, fixture.handles[9]])
        for handle in [control.previousHandle, control.nextHandle].compactMap({ $0 }) {
            XCTAssertTrue(try XCTUnwrap(layout.window(for: handle)).matchesSearch)
            layout.revealTab(handle)
            XCTAssertTrue(try XCTUnwrap(layout.window(for: handle)).isDisplayed)
        }
    }

    func testSearchUpdatesCachedTabControlsWhenActiveCardStaysTheSame() {
        let frame = CGRect(x: 100, y: 100, width: 600, height: 500)
        let fixture = makeFixture(frames: [frame, frame], tabbed: true)
        let renderer = makeRenderer(makeLayout(fixture))
        XCTAssertTrue(descendants(of: renderer.root)
            .contains { ($0 as? CATextLayer)?.string as? String == "1 / 2" })
        let filtered = makeLayout(fixture, query: "Window 1")
        let state = OverviewRenderState(
            searchQuery: "Window 1", selectedWindowHandle: nil, hoveredWindowHandle: nil, closeButtonHovered: false,
            progress: 1, bounds: screen, palette: .default
        )
        renderer.updateLayout(filtered, state: state, caretAnimated: false)
        renderer.updatePresentation(filtered, state: state)
        XCTAssertFalse(descendants(of: renderer.root)
            .contains { ($0 as? CATextLayer)?.string as? String == "1 / 2" })
    }

    func testCombinedTabControlHasSeparateStepAndPickerTargets() throws {
        let fixture = makeFixture(
            frames: Array(repeating: CGRect(x: 100, y: 100, width: 600, height: 500), count: 4),
            tabbed: true
        )
        var layout = makeLayout(fixture)
        layout.revealTab(fixture.handles[1])
        let section = try XCTUnwrap(layout.workspaceSections.first)
        let control = try XCTUnwrap(layout.tabControls(for: section).first)
        XCTAssertEqual(control.label(for: .picker), "⌄")
        XCTAssertEqual(
            control.steppedHandle(at: CGPoint(x: control.frame.minX + 8, y: control.frame.midY)),
            fixture.handles[0]
        )
        XCTAssertNil(control.steppedHandle(at: CGPoint(x: control.frame.midX, y: control.frame.midY)))
        XCTAssertEqual(
            control.steppedHandle(at: CGPoint(x: control.frame.maxX - 8, y: control.frame.midY)),
            fixture.handles[2]
        )
        let renderer = makeRenderer(layout)
        XCTAssertTrue(renderer.tabControlLayers[control.handle]?.superlayer === renderer.windowLayers[control.handle]?
            .root)
    }

    func testTabPickerUsesMatchingTitlesAndCheckedPreviewWithoutActivating() throws {
        _ = NSApplication.shared
        let fixture = makeFixture(
            frames: Array(repeating: CGRect(x: 100, y: 100, width: 600, height: 500), count: 12),
            tabbed: true
        )
        let layout = makeLayout(fixture, query: "Window 1")
        let members = layout.tabMembers(for: fixture.handles[0])
        var selected: [WindowHandle] = []
        let picker = OverviewTabPicker(handle: fixture.handles[0], members: members) { selected.append($0) }
        XCTAssertEqual(picker.menu.items.map(\.title), ["Window 1", "Window 10", "Window 11", "Window 12"])
        XCTAssertEqual(picker.menu.items.map(\.state), [.on, .off, .off, .off])
        picker.menu.performActionForItem(at: 1)
        XCTAssertEqual(selected, [fixture.handles[9]])
        XCTAssertEqual(layout.searchResultCount, 4)
    }

    func testRenderedChevronCentersSelectTabsAtEveryControlWidth() throws {
        for count in [2, 12] {
            for width: CGFloat in [100, 128] {
                for activeIndex in [0, count - 1] {
                    let fixture = makeFixture(
                        frames: Array(repeating: CGRect(x: 100, y: 100, width: 600, height: 500), count: count),
                        tabbed: true
                    )
                    var layout = makeLayout(fixture)
                    layout.revealTab(fixture.handles[activeIndex])
                    layout.scrollOffset = 35
                    layout.replaceWorkspaceSections(layout.workspaceSections.map { section in
                        var section = section
                        for index in section.windows.indices {
                            section.windows[index].overviewFrame.size.width = width
                        }
                        return section
                    })
                    let (view, panel) = makeView(layout)
                    defer { panel.close() }
                    let handle = fixture.handles[activeIndex]
                    let control = try XCTUnwrap(view.layerRenderer.tabControlLayers[handle])
                    var selected: [WindowHandle] = []
                    view.onTabSelected = { selected.append($0) }
                    for symbol in ["‹", "›"] {
                        let text = try XCTUnwrap(control.sublayers?.compactMap { $0 as? CATextLayer }
                            .first { $0.string as? String == symbol })
                        let point = text.convert(
                            CGPoint(x: text.bounds.midX, y: text.bounds.midY),
                            to: view.layerRenderer.root
                        )
                        let hit = try XCTUnwrap(view.layerRenderer.tabControl(at: point, layout: layout))
                        XCTAssertEqual(
                            hit.steppedHandle(at: point),
                            symbol == "‹"
                                ? (activeIndex > 0 ? fixture.handles[activeIndex - 1] : nil)
                                : (activeIndex + 1 < count ? fixture.handles[activeIndex + 1] : nil)
                        )
                        XCTAssertEqual(text.opacity, hit.isEnabled(symbol == "‹" ? .previous : .next) ? 1 : 0.35)
                        view.mouseDown(with: try mouseEvent(.leftMouseDown, at: point, in: panel))
                    }
                    XCTAssertEqual(selected, [fixture.handles[activeIndex == 0 ? 1 : count - 2]])
                    XCTAssertFalse(view.isTabPickerOpen)
                    let countText = try XCTUnwrap(control.sublayers?.compactMap { $0 as? CATextLayer }
                        .first { $0.string as? String == "\(activeIndex + 1) / \(count)" })
                    let point = countText.convert(
                        CGPoint(x: countText.bounds.midX, y: countText.bounds.midY),
                        to: view.layerRenderer.root
                    )
                    XCTAssertNil(try XCTUnwrap(view.layerRenderer.tabControl(at: point, layout: layout))
                        .steppedHandle(at: point))
                }
            }
        }
    }

    func testSearchLeavesStripGeometryStable() {
        let fixture = makeFixture(frames: [CGRect(x: 100, y: 100, width: 600, height: 500)])
        let before = makeLayout(fixture)
        let filtered = makeLayout(fixture, query: "Missing")
        XCTAssertEqual(filtered.searchResultCount, 0)
        XCTAssertEqual(before.workspaceSections.map(\.visibleFrame), filtered.workspaceSections.map(\.visibleFrame))
        XCTAssertEqual(before.searchBarFrame, filtered.searchBarFrame)
    }

    func testModelAndRendererRejectHitsOutsideTiledAndFloatingClips() throws {
        let fixture = makeFixture(
            frames: [CGRect(x: -700, y: 100, width: 400, height: 500)],
            floatingFrame: CGRect(x: -200, y: 100, width: 300, height: 200)
        )
        let layout = makeLayout(fixture)
        let section = try XCTUnwrap(layout.workspaceSections.first)
        let renderer = makeRenderer(layout)
        for handle in fixture.handles {
            let item = try XCTUnwrap(layout.window(for: handle))
            let clip = section.clipFrame(for: item)
            let outside = CGPoint(x: clip.minX - 5, y: item.overviewFrame.midY)
            let inside = CGPoint(x: clip.minX + 5, y: item.overviewFrame.midY)
            XCTAssertTrue(item.overviewFrame.contains(outside))
            XCTAssertNil(layout.windowHit(at: outside))
            XCTAssertNil(renderer.windowHit(at: outside, layout: layout))
            XCTAssertTrue(layout.windowHit(at: inside)?.window.handle === handle)
            XCTAssertTrue(renderer.windowHit(at: inside, layout: layout)?.window.handle === handle)
            let mask = try XCTUnwrap(renderer.windowLayers[handle]?.root.mask)
            XCTAssertEqual(mask.frame, clip.offsetBy(dx: -item.overviewFrame.minX, dy: -item.overviewFrame.minY))
        }
    }

    func testRightMousePanDoesNotArmWindowDragOrActivateCard() throws {
        let fixture = makeFixture(frames: [CGRect(x: 100, y: 100, width: 600, height: 500)])
        let layout = makeLayout(fixture)
        let (view, panel) = makeView(layout)
        defer { panel.close() }
        let frame = try XCTUnwrap(layout.window(for: fixture.handles[0])).overviewFrame
        let start = CGPoint(x: frame.midX, y: frame.midY)
        let end = CGPoint(x: start.x + 35, y: start.y + 8)
        final class PanRecorder {
            var deltas: [CGFloat] = []
        }
        let recorder = PanRecorder()
        var unintendedCallbacks = 0
        view.onStripPan = { _, delta in recorder.deltas.append(delta) }
        view.onWindowSelected = { _ in unintendedCallbacks += 1 }
        view.onDragBegin = { _, _ in unintendedCallbacks += 1 }
        view.onDragEnd = { _ in unintendedCallbacks += 1 }
        view.onDismiss = { unintendedCallbacks += 1 }
        view.rightMouseDown(with: try mouseEvent(.rightMouseDown, at: start, in: panel))
        view.rightMouseDragged(with: try mouseEvent(.rightMouseDragged, at: end, in: panel))
        view.rightMouseUp(with: try mouseEvent(.rightMouseUp, at: end, in: panel))
        view.rightMouseDragged(with: try mouseEvent(.rightMouseDragged, at: start, in: panel))
        XCTAssertEqual(recorder.deltas, [35])
        XCTAssertEqual(unintendedCallbacks, 0)
    }

    private struct Fixture {
        let workspaceId: WorkspaceDescriptor.ID
        let handles: [WindowHandle]
        let windows: [WindowHandle: OverviewWindowLayoutData]
        let snapshot: NiriOverviewWorkspaceSnapshot
    }

    private func makeFixture(
        frames: [CGRect],
        floatingFrame: CGRect? = nil,
        orientation: Monitor.Orientation = .horizontal,
        tabbed: Bool = false
    ) -> Fixture {
        let workspaceId = UUID()
        let allFrames = frames + (floatingFrame.map { [$0] } ?? [])
        let handles = allFrames.indices.map { WindowHandle(id: WindowToken(pid: 2, windowId: $0 + 1)) }
        let windows = Dictionary(uniqueKeysWithValues: zip(handles, allFrames).map { handle, frame in
            (handle, OverviewWindowLayoutData(
                token: handle.id, workspaceId: workspaceId,
                title: "Window \(handle.id.windowId)", appName: "App", appIcon: nil, frame: frame
            ))
        })
        let groups = tabbed && !frames.isEmpty ? [Array(frames.indices)] : frames.indices.map { [$0] }
        let columns = groups.enumerated().map { index, indices in
            NiriOverviewColumnSnapshot(
                index: index, widthWeight: 1, preferredWidth: frames[indices[0]].width,
                tiles: indices.map {
                    NiriOverviewTileSnapshot(
                        token: handles[$0].id,
                        preferredHeight: frames[$0].height,
                        stripFrame: frames[$0]
                    )
                },
                stripFrame: frames[indices[0]], isTabbed: tabbed, activeToken: handles[indices[0]].id
            )
        }
        return Fixture(
            workspaceId: workspaceId, handles: handles, windows: windows,
            snapshot: NiriOverviewWorkspaceSnapshot(
                workspaceId: workspaceId, columns: columns,
                strip: NiriOverviewStripGeometry(workingFrame: screen, secondaryGap: 20, orientation: orientation)
            )
        )
    }

    private func makeLayout(
        _ fixture: Fixture,
        zoom: CGFloat = 1,
        query: String = "",
        pans: [WorkspaceDescriptor.ID: CGFloat] = [:],
        monitorId: Monitor.ID? = nil
    ) -> OverviewLayout {
        OverviewLayoutCalculator(screenFrame: screen, scale: zoom).calculateLayout(
            workspaces: [OverviewWorkspaceLayoutItem(id: fixture.workspaceId, name: "Workspace", isActive: true)],
            windows: fixture.windows, niriSnapshotsByWorkspace: [fixture.workspaceId: fixture.snapshot],
            searchQuery: query, stripPans: pans, monitorId: monitorId
        )
    }

    private func descendants(of layer: CALayer) -> [CALayer] {
        (layer.sublayers ?? []).flatMap { [$0] + descendants(of: $0) }
    }

    private func makeRenderer(_ layout: OverviewLayout) -> OverviewLayerRenderer {
        let renderer = OverviewLayerRenderer()
        updateRenderer(renderer, layout: layout)
        return renderer
    }

    private func updateRenderer(_ renderer: OverviewLayerRenderer, layout: OverviewLayout) {
        let state = OverviewRenderState(
            searchQuery: "", selectedWindowHandle: nil, hoveredWindowHandle: nil, closeButtonHovered: false,
            progress: 1, bounds: screen, palette: .default
        )
        renderer.updateLayout(layout, state: state, caretAnimated: false, update: .immediate)
        renderer.updatePresentation(layout, state: state)
    }

    private func makeView(_ layout: OverviewLayout) -> (OverviewView, NSPanel) {
        let view = OverviewView(frame: screen)
        let panel = NSPanel(contentRect: screen, styleMask: [.borderless], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.contentView = view
        view.updateLayout(layout, state: .open, searchQuery: "", selectedWindowHandle: nil)
        view.updateLayer()
        return (view, panel)
    }

    private func mouseEvent(_ type: NSEvent.EventType, at point: CGPoint, in panel: NSPanel) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: 1,
            windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ))
    }
}
