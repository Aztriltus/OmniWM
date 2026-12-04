// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Dispatch
import Foundation
import IOSurface
import ScreenCaptureKit

@MainActor
final class PreviewCaptureCoordinator {
    static let shared = PreviewCaptureCoordinator()
    static let workspaceSwipeBudget = 512 * 1_024 * 1_024

    struct SharedPreview {
        let frame: OverviewPreviewFrame
        let capturedAt: UInt64
    }

    private final class WeakCapture {
        weak var capture: OverviewThumbnailCapture?

        init(_ capture: OverviewThumbnailCapture) {
            self.capture = capture
        }
    }

    @MainActor
    private final class DiscoveryRace {
        var continuation: CheckedContinuation<Void, Never>?
        var outcome: Result<Content, any Error>?

        func finish(_ outcome: Result<Content, any Error>?) {
            guard let continuation else { return }
            self.outcome = outcome
            self.continuation = nil
            continuation.resume()
        }
    }

    private struct RetainedFrame {
        let bytes: Int
        var lastUse: UInt64 = 0
        var pinned = false
        var holders: [(capture: OverviewThumbnailCapture, handle: WindowHandle)] = []
    }

    struct BudgetUsage {
        let retainedBytes: Int
        let pinnedBytes: Int
        let reservedBytes: Int
    }

    @MainActor
    final class Reservation {
        private let coordinator: PreviewCaptureCoordinator
        private let prioritizingPresentation: Bool
        private(set) var bytes: Int

        fileprivate init(coordinator: PreviewCaptureCoordinator, bytes: Int, prioritizingPresentation: Bool) {
            self.coordinator = coordinator
            self.bytes = bytes
            self.prioritizingPresentation = prioritizingPresentation
        }

        isolated deinit {
            coordinator.releaseReservation(bytes)
        }

        func resize(to bytes: Int) -> Bool {
            guard coordinator.resizeReservation(
                from: self.bytes, to: bytes, prioritizingPresentation: prioritizingPresentation
            ) else { return false }
            self.bytes = bytes
            return true
        }
    }

    private struct HeldFrame {
        let frame: OverviewPreviewFrame
        var count: Int
    }

    @MainActor
    final class Presentation {
        private let coordinator: PreviewCaptureCoordinator
        private var frames: [UInt32: HeldFrame] = [:]

        fileprivate init(coordinator: PreviewCaptureCoordinator, frames: [OverviewPreviewFrame]) {
            self.coordinator = coordinator
            for frame in frames { add(frame) }
        }

        isolated deinit {
            for (surfaceID, held) in frames {
                coordinator.unpin(surfaceID, count: held.count)
            }
        }

        func retain(_ frame: OverviewPreviewFrame) -> Bool {
            let id = frame.surface.surfaceID
            if coordinator.pins[id] == nil,
               !coordinator.canPin([id: frame.surface.allocationSize])
            {
                return false
            }
            add(frame)
            return true
        }

        func release(_ frame: OverviewPreviewFrame) {
            let id = frame.surface.surfaceID
            guard let count = frames[id]?.count else { return }
            if count == 1 {
                frames.removeValue(forKey: id)
            } else {
                frames[id]?.count -= 1
            }
            coordinator.unpin(id, count: 1)
        }

        private func add(_ frame: OverviewPreviewFrame) {
            let id = frame.surface.surfaceID
            if frames[id] == nil {
                frames[id] = HeldFrame(frame: frame, count: 1)
            } else {
                frames[id]?.count += 1
            }
            coordinator.pin(id, bytes: frame.surface.allocationSize)
        }
    }

    private struct Pin {
        let bytes: Int
        var count = 1
    }

    private struct Accounting {
        let budget: Int
        var usedUpperBound: Int
    }

    typealias WindowDiscovery = @MainActor () async throws -> [SCWindow]

    /// What one shareable-content query returns that captures need: windows to stream, and the displays and this
    /// app for the display picture.
    struct Content {
        var windows: [SCWindow]
        var displays: [SCDisplay] = []
        var applications: [SCRunningApplication] = []
    }

    typealias ContentDiscovery = @MainActor () async throws -> Content
    private static let contentRefreshDelay: Duration = .milliseconds(500)

    private static let discoveryTimeout: Duration = .seconds(3)

    private let ownedWindowRegistry: OwnedWindowRegistry
    private let discoverContent: ContentDiscovery
    private let sleep: @MainActor (Duration) async throws -> Void
    private let memoryPressure: any DispatchSourceMemoryPressure
    private var captures: [WeakCapture] = []
    private var windowsByToken: [WindowToken: SCWindow] = [:]
    private var displaysById: [CGDirectDisplayID: SCDisplay] = [:]
    private var ownApplication: SCRunningApplication?
    private var ownWindows: [SCWindow] = []
    private var discoveryTask: Task<Int?, Never>?
    private var refreshTask: Task<Void, Never>?
    private var clock: UInt64 = 0
    private var pins: [UInt32: Pin] = [:]
    private var reservedBytes = 0
    private var accounting: Accounting?
    private var swipeOwners = 0
    private var memoryPressureObservers: [UUID: @MainActor (Bool) -> Void] = [:]
    private(set) var isUnderMemoryPressure = false

    init(
        ownedWindowRegistry: OwnedWindowRegistry = .shared,
        sleep: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        discoverWindows: WindowDiscovery? = nil
    ) {
        self.ownedWindowRegistry = ownedWindowRegistry
        self.sleep = sleep
        if let discoverWindows {
            discoverContent = { try await Content(windows: discoverWindows()) }
        } else {
            discoverContent = {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
                return Content(windows: content.windows, displays: content.displays, applications: content.applications)
            }
        }
        memoryPressure = DispatchSource.makeMemoryPressureSource(
            eventMask: [.normal, .warning, .critical],
            queue: .main
        )
        memoryPressure.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.handleMemoryPressure(self?.memoryPressure.data ?? [])
            }
        }
        memoryPressure.activate()
    }

    isolated deinit {
        memoryPressure.cancel()
    }

    func register(_ capture: OverviewThumbnailCapture) {
        invalidateBudgetEstimate()
        if capture.usesStrictCoverage { swipeOwners += 1 }
        captures.append(WeakCapture(capture))
    }

    func retireCapture(swiping: Bool) {
        if swiping { swipeOwners -= 1 }
        invalidateBudgetEstimate()
    }

    func invalidateBudgetEstimate() {
        accounting = nil
    }

    func addMemoryPressureObserver(_ observer: @escaping @MainActor (Bool) -> Void) -> UUID {
        let id = UUID()
        memoryPressureObservers[id] = observer
        return id
    }

    func removeMemoryPressureObserver(_ id: UUID) {
        memoryPressureObservers.removeValue(forKey: id)
    }

    func handleMemoryPressure(_ events: DispatchSource.MemoryPressureEvent) {
        if events.contains(.warning) || events.contains(.critical) {
            isUnderMemoryPressure = true
            releaseCaches(reason: .memoryPressure)
        } else if events.contains(.normal) {
            isUnderMemoryPressure = false
        } else {
            return
        }
        for observer in memoryPressureObservers.values { observer(isUnderMemoryPressure) }
    }

    func nextUse() -> UInt64 {
        clock &+= 1
        return clock
    }

    func window(for token: WindowToken) async -> (window: SCWindow?, discoveredCount: Int?) {
        if let window = windowsByToken[token] { return (window, nil) }
        if let discoveryTask {
            _ = await discoveryTask.value
            return (windowsByToken[token], nil)
        }
        let discoveredCount = await refreshContent()
        return (windowsByToken[token], discoveredCount)
    }

    /// Whether the last shareable-content query listed every one of `tokens`. A still of a window it did not list
    /// waits for a new query first.
    func listsEveryWindow(_ tokens: some Sequence<WindowToken>) -> Bool {
        tokens.allSatisfy { windowsByToken[$0] != nil }
    }

    /// What the display picture needs, from the last shareable-content query: the display, and this app so the
    /// picture leaves out every Overview and tab-rail panel. Nil until a query has run.
    func displayPictureTarget(for displayId: CGDirectDisplayID) -> (display: SCDisplay, ownApplication: SCRunningApplication)? {
        guard let display = displaysById[displayId], let ownApplication else { return nil }
        return (display, ownApplication)
    }

    /// A filter for the whole display without this app. When ScreenCaptureKit did not list this app among its
    /// applications (it lists an app only with a window it knows), this app's known windows are left out one by
    /// one instead. Nil until a query has listed the display.
    func displayFilter(for displayId: CGDirectDisplayID) -> SCContentFilter? {
        guard let display = displaysById[displayId] else { return nil }
        if let ownApplication {
            return SCContentFilter(display: display, excludingApplications: [ownApplication], exceptingWindows: [])
        }
        return SCContentFilter(display: display, excludingWindows: ownWindows)
    }

    /// Refreshes the window and display list, coalesced, off the main thread by ScreenCaptureKit. Only while
    /// Overview is opening, open or closing (`OverviewScreenCaptureGate`): with it closed nothing is queried.
    func scheduleContentRefresh() {
        guard ScreenCapturePermissionMonitor.shared.isGranted, OverviewScreenCaptureGate.allowsCaptureNow else { return }
        refreshTask?.cancel()
        refreshTask = Task { @MainActor [weak self, sleep] in
            do {
                try await sleep(Self.contentRefreshDelay)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            refreshTask = nil
            _ = await refreshContent()
        }
    }

    /// Capture-list queries scheduled or running; zero once Overview has closed.
    var pendingCaptureListQueries: Int {
        (refreshTask == nil ? 0 : 1) + (discoveryTask == nil ? 0 : 1)
    }

    func cancelScheduledRefresh() {
        refreshTask?.cancel()
        refreshTask = nil
    }

    @discardableResult
    func refreshContent() async -> Int? {
        if let discoveryTask { return await discoveryTask.value }
        guard OverviewScreenCaptureGate.allowsCaptureNow else { return nil }
        let task = Task { @MainActor [weak self] () -> Int? in
            guard let self else { return nil }
            do {
                guard let content = try await discoverContentWithinTimeout() else {
                    FallbackFiringRecorder.shared.note(.capture, "overviewContentTimeout")
                    return nil
                }
                return OverviewMainThreadProfiler.shared.measure(.shareableContent) { adopt(content) }
            } catch {
                ScreenCapturePermissionMonitor.shared.noteCaptureFailure(error)
                FallbackFiringRecorder.shared.note(.capture, "overviewContentException")
                return nil
            }
        }
        discoveryTask = task
        let discoveredCount = await task.value
        discoveryTask = nil
        return discoveredCount
    }

    private func adopt(_ content: Content) -> Int {
        windowsByToken = Dictionary(content.windows.compactMap { window in
            guard let app = window.owningApplication,
                  ownedWindowRegistry.isCaptureEligible(windowNumber: Int(window.windowID))
            else { return nil }
            return (WindowToken(pid: app.processID, windowId: Int(window.windowID)), window)
        }, uniquingKeysWith: { first, _ in first })
        if !content.displays.isEmpty {
            displaysById = Dictionary(
                content.displays.map { ($0.displayID, $0) }, uniquingKeysWith: { first, _ in first }
            )
        }
        let pid = getpid()
        if let own = content.applications.first(where: { $0.processID == pid }) { ownApplication = own }
        ownWindows = content.windows.filter { $0.owningApplication?.processID == pid }
        return windowsByToken.count
    }

    private func discoverContentWithinTimeout() async throws -> Content? {
        let race = DiscoveryRace()
        await withCheckedContinuation { continuation in
            race.continuation = continuation
            let timeout = Task { @MainActor [sleep] in
                do {
                    try await sleep(Self.discoveryTimeout)
                } catch {
                    return
                }
                race.finish(nil)
            }
            Task { @MainActor [discoverContent] in
                do {
                    let content = try await discoverContent()
                    race.finish(.success(content))
                } catch {
                    race.finish(.failure(error))
                }
                timeout.cancel()
            }
        }
        return try race.outcome?.get()
    }

    func sharedPreview(
        for token: WindowToken,
        excluding requester: OverviewThumbnailCapture? = nil,
        satisfying request: OverviewPreviewRequest? = nil
    ) -> SharedPreview? {
        var newest: SharedPreview?
        for capture in liveCaptures() where capture !== requester {
            guard let candidate = capture.retainedPreview(matching: token),
                  request.map({ candidate.frame.covers($0) }) ?? true,
                  candidate.capturedAt > newest?.capturedAt ?? 0
            else { continue }
            newest = candidate
        }
        return newest
    }
}

extension PreviewCaptureCoordinator {
    var enforcesBudget: Bool {
        swipeOwners != 0 || reservedBytes != 0 || !pins.isEmpty
    }

    var budgetUsage: BudgetUsage {
        let frames = retainedFrames(in: liveCaptures())
        return BudgetUsage(
            retainedBytes: frames.values.reduce(0) { $0 + $1.bytes },
            pinnedBytes: frames.values.reduce(0) { $0 + ($1.pinned ? $1.bytes : 0) },
            reservedBytes: reservedBytes
        )
    }

    func reserve(bytes: Int, prioritizingPresentation: Bool) -> Reservation? {
        guard resizeReservation(from: 0, to: bytes, prioritizingPresentation: prioritizingPresentation) else {
            return nil
        }
        return Reservation(coordinator: self, bytes: bytes, prioritizingPresentation: prioritizingPresentation)
    }

    func pinPresentation(_ frames: [OverviewPreviewFrame]) -> Presentation? {
        var sizes: [UInt32: Int] = [:]
        for frame in frames {
            sizes[frame.surface.surfaceID] = frame.surface.allocationSize
        }
        guard canPin(sizes) else { return nil }
        return Presentation(coordinator: self, frames: frames)
    }

    func admitPreview(
        _ frame: OverviewPreviewFrame,
        replacing handle: WindowHandle,
        in capture: OverviewThumbnailCapture,
        prioritizingPresentation: Bool
    ) -> Bool {
        let bytes = frame.surface.allocationSize
        if let accounting, bytes <= accounting.budget - accounting.usedUpperBound {
            self.accounting?.usedUpperBound += bytes
            return true
        }
        return makeRoom(
            reserving: 0,
            pinning: [frame.surface.surfaceID: bytes],
            replacing: (capture, handle),
            prioritizingPresentation: prioritizingPresentation
        )
    }

    private func resizeReservation(from previous: Int, to bytes: Int, prioritizingPresentation: Bool) -> Bool {
        guard bytes >= 0 else { return false }
        if bytes <= previous {
            releaseReservation(previous - bytes)
            return true
        }
        let additional = bytes - previous
        guard makeRoom(reserving: additional, prioritizingPresentation: prioritizingPresentation) else { return false }
        reservedBytes += additional
        return true
    }

    private func releaseReservation(_ bytes: Int) {
        reservedBytes -= bytes
        accounting?.usedUpperBound -= bytes
    }

    private func canPin(_ pins: [UInt32: Int]) -> Bool {
        makeRoom(reserving: 0, pinning: pins, prioritizingPresentation: true)
    }

    private func makeRoom(
        reserving additional: Int,
        pinning pins: [UInt32: Int] = [:],
        replacing: (OverviewThumbnailCapture, WindowHandle)? = nil,
        prioritizingPresentation: Bool
    ) -> Bool {
        let captures = liveCaptures()
        let budget = retainedBudget(in: captures)
        guard additional <= budget, pins.values.reduce(0, +) <= budget - additional else { return false }
        var frames = retainedFrames(in: captures, replacing: replacing)
        for (id, bytes) in pins { frames[id, default: RetainedFrame(bytes: bytes)].pinned = true }
        let remaining = budget - additional - reservedBytes
        if prioritizingPresentation, reservedBytes != 0, frames.values.reduce(0, { $0 + $1.bytes }) > remaining {
            suspendSpeculativeSources()
            return makeRoom(
                reserving: additional, pinning: pins, replacing: replacing, prioritizingPresentation: false
            )
        }
        guard remaining >= 0 else { return false }
        return makeRoom(for: frames, budget: budget, reserving: reservedBytes + additional)
    }

    private func pin(_ id: UInt32, bytes: Int) {
        if pins[id] == nil {
            pins[id] = Pin(bytes: bytes)
        } else {
            pins[id]?.count += 1
        }
    }

    private func unpin(_ id: UInt32, count: Int) {
        guard let current = pins[id], current.count >= count else { return }
        if current.count == count {
            pins.removeValue(forKey: id)
        } else {
            pins[id]?.count -= count
        }
    }

    private func retainedBudget(in captures: [OverviewThumbnailCapture]) -> Int {
        guard !captures.isEmpty else { return Self.workspaceSwipeBudget }
        return captures.reduce(0) { max($0, $1.maximumRetainedBytes) }
    }

    private func suspendSpeculativeSources() {
        for capture in liveCaptures() { capture.suspendSpeculativeSources() }
    }

    private func retainedFrames(
        in captures: [OverviewThumbnailCapture],
        replacing: (capture: OverviewThumbnailCapture, handle: WindowHandle)? = nil
    ) -> [UInt32: RetainedFrame] {
        var frames: [UInt32: RetainedFrame] = [:]
        for (id, pin) in pins {
            frames[id] = RetainedFrame(bytes: pin.bytes, pinned: true)
        }
        for capture in captures {
            let pinned = capture.pinsAllRetainedPreviews
            capture.forEachRetainedPreview { handle, frame, lastUse in
                if let replacing, capture === replacing.capture, handle === replacing.handle { return }
                let key = frame.surface.surfaceID
                var entry = frames[key] ?? RetainedFrame(bytes: frame.surface.allocationSize)
                entry.lastUse = max(entry.lastUse, lastUse)
                entry.pinned = entry.pinned || pinned
                entry.holders.append((capture, handle))
                frames[key] = entry
            }
        }
        return frames
    }

    private func makeRoom(for frames: [UInt32: RetainedFrame], budget: Int, reserving: Int) -> Bool {
        let pinnedBytes = frames.values.reduce(0) { $0 + ($1.pinned ? $1.bytes : 0) }
        guard pinnedBytes <= budget - reserving else { return false }
        retainWithinBudget(frames, budget: budget, reserving: reserving, pinnedBytes: pinnedBytes)
        return true
    }

    func trimRetainedPreviews() {
        let captures = liveCaptures()
        guard let budget = captures.map(\.maximumRetainedBytes).max() else { return }
        let frames = retainedFrames(in: captures)
        let pinnedBytes = frames.values.reduce(0) { $0 + ($1.pinned ? $1.bytes : 0) }
        retainWithinBudget(frames, budget: budget, reserving: reservedBytes, pinnedBytes: pinnedBytes)
    }

    private func retainWithinBudget(
        _ frames: [UInt32: RetainedFrame], budget: Int, reserving: Int, pinnedBytes: Int
    ) {
        let total = frames.values.reduce(reserving) { $0 + $1.bytes }
        var remaining = budget - reserving - pinnedBytes
        if total > budget {
            for entry in frames.values.filter({ !$0.pinned }).sorted(by: { $0.lastUse > $1.lastUse }) {
                if entry.bytes <= remaining {
                    remaining -= entry.bytes
                } else {
                    for holder in entry.holders {
                        holder.capture.evictRetainedPreview(for: holder.handle)
                    }
                }
            }
        }
        accounting = Accounting(budget: budget, usedUpperBound: total > budget ? budget - remaining : total)
    }

    func windowRemoved(_ token: WindowToken) {
        windowsByToken[token] = nil
        for capture in liveCaptures() {
            capture.remove(token: token)
        }
    }

    func releaseCaches(reason: OverviewThumbnailCapture.CacheReleaseReason) {
        if reason == .memoryPressure { suspendSpeculativeSources() }
        for capture in liveCaptures() {
            capture.releaseCache(reason: reason)
        }
    }

    private func liveCaptures() -> [OverviewThumbnailCapture] {
        captures.removeAll { $0.capture == nil }
        return captures.compactMap(\.capture)
    }
}
