// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import ApplicationServices
import Dispatch
import Foundation
@testable import OmniWM
import OmniWMIPC
import XCTest

@MainActor
private final class DiagnosticsEvidenceGate {
    private var released = false
    private var continuation: CheckedContinuation<Void, Never>?

    func wait() async {
        guard !released else { return }
        await withCheckedContinuation { continuation = $0 }
    }

    func release() {
        released = true
        continuation?.resume()
        continuation = nil
    }
}

final class DiagnosticsTraceRecorderTests: XCTestCase {
    func testDiagnosticStringBudgetPreservesValidUTF8() {
        let bounded = RuntimeTraceLimits.boundedString(String(repeating: "🪟", count: 2_000))

        XCTAssertLessThanOrEqual(bounded.utf8.count, RuntimeTraceLimits.diagnosticStringBytes)
        XCTAssertEqual(String(data: Data(bounded.utf8), encoding: .utf8), bounded)
    }

    func testSessionTraceRecorderGatingEvictionAndReset() {
        let recorder = SessionTraceRecorder<Int>(sectionTitle: "Nums", capacity: 3) { "\($0)" }

        recorder.record(1)
        XCTAssertEqual(recorder.dump(), "none", "records dropped while capture inactive")

        recorder.beginCapture()
        recorder.record(1)
        recorder.record(2)
        recorder.record(3)
        recorder.record(4)
        XCTAssertEqual(
            recorder.dump(),
            "incomplete=true evicted=1\n2\n3\n4",
            "ring reports that its oldest record was evicted"
        )

        recorder.record(5)
        XCTAssertEqual(
            recorder.dump(),
            "incomplete=true evicted=2\n3\n4\n5",
            "snapshot rotation retains the newest records across flushes"
        )

        recorder.endCapture()
        recorder.record(6)
        XCTAssertEqual(
            recorder.dump(),
            "incomplete=true evicted=2\n3\n4\n5",
            "records dropped after capture ends without hiding prior eviction"
        )

        recorder.beginCapture()
        XCTAssertEqual(recorder.dump(), "none", "beginCapture resets the ring")
    }

    func testSessionTraceRecorderDoesNotEvaluateWhenInactive() {
        let recorder = SessionTraceRecorder<Int>(sectionTitle: "Nums", capacity: 4) { "\($0)" }
        var evaluations = 0
        let make: () -> Int = {
            evaluations += 1
            return 7
        }

        recorder.record(make())
        XCTAssertEqual(evaluations, 0, "autoclosure must not run while inactive")

        recorder.beginCapture()
        recorder.record(make())
        XCTAssertEqual(evaluations, 1)
    }

    func testSessionTraceRecorderReleaseStorageDropsActiveSpareAndRetainedRings() {
        let recorder = SessionTraceRecorder<Int>(sectionTitle: "Nums", capacity: 4) { "\($0)" }

        XCTAssertFalse(recorder.isStoragePrepared, "active ring must not allocate before capture")
        XCTAssertFalse(recorder.isSpareStoragePrepared, "spare ring must not allocate before capture")
        recorder.beginCapture()
        XCTAssertTrue(recorder.isStoragePrepared)
        XCTAssertTrue(recorder.isSpareStoragePrepared, "snapshot rotation must have spare storage")
        recorder.record(1)
        XCTAssertEqual(recorder.dump(), "1", "dump retains records so the final write can read them")
        XCTAssertTrue(recorder.isRetainedStoragePrepared)
        XCTAssertEqual(recorder.dump(), "1", "an empty active ring must still return retained records")
        recorder.record(2)
        recorder.endCapture()
        XCTAssertTrue(recorder.isStoragePrepared, "endCapture freezes producers without dropping storage")
        XCTAssertEqual(recorder.dump(), "1\n2")

        recorder.releaseStorage()
        XCTAssertFalse(recorder.isStoragePrepared)
        XCTAssertFalse(recorder.isSpareStoragePrepared)
        XCTAssertFalse(recorder.isRetainedStoragePrepared)
        XCTAssertEqual(recorder.dump(), "none", "retained snapshot storage is released too")
        XCTAssertFalse(recorder.isStoragePrepared, "an empty read must not recreate released storage")
        XCTAssertFalse(recorder.isSpareStoragePrepared)
        XCTAssertFalse(recorder.isRetainedStoragePrepared)

        var lines: [String] = []
        recorder.forEachLine {
            lines.append($0)
            return true
        }
        XCTAssertEqual(lines, ["none"])
        XCTAssertFalse(recorder.isStoragePrepared)
        XCTAssertFalse(recorder.isSpareStoragePrepared)
        XCTAssertFalse(recorder.isRetainedStoragePrepared)
    }

    func testVerboseEventRecorderPreparesOnlyActiveStorageAndReleasesIt() {
        let recorder = DiagnosticsEventRecorder()

        XCTAssertFalse(recorder.isVerboseStoragePrepared)
        XCTAssertFalse(recorder.isVerboseSpareStoragePrepared)

        recorder.beginVerboseCapture()
        XCTAssertTrue(recorder.isVerboseStoragePrepared)
        XCTAssertFalse(recorder.isVerboseSpareStoragePrepared)
        recorder.recordVerbose(name: "frame.changed", windowId: 42)
        recorder.endVerboseCapture()

        var lines: [String] = []
        recorder.forEachVerboseLine {
            lines.append($0)
            return true
        }
        XCTAssertEqual(lines.count, 1)

        recorder.releaseVerboseStorage()
        XCTAssertFalse(recorder.isVerboseStoragePrepared)
        XCTAssertFalse(recorder.isVerboseSpareStoragePrepared)

        lines.removeAll()
        recorder.forEachVerboseLine {
            lines.append($0)
            return true
        }
        XCTAssertEqual(lines, ["none"])
        XCTAssertFalse(recorder.isVerboseStoragePrepared)

        recorder.recordVerbose(name: "after-release", windowId: 42)
        XCTAssertFalse(recorder.isVerboseStoragePrepared)
    }

    @MainActor
    func testDelayedPriorCaptureLineageIsZeroedDuringNextCapture() {
        let firstGeneration: UInt64 = 101
        let secondGeneration: UInt64 = 102
        FrameApplyTrace.shared.beginCapture()
        AXWriteLatencyTrace.shared.beginCapture()
        FrameEffectTraceContext.beginCapture(generation: firstGeneration)
        let staleTraceRequestId = FrameEffectTraceContext.makeRequestTraceId()
        FrameEffectTraceContext.endCapture()
        FrameApplyTrace.shared.endCapture()
        AXWriteLatencyTrace.shared.endCapture()

        FrameApplyTrace.shared.beginCapture()
        AXWriteLatencyTrace.shared.beginCapture()
        FrameEffectTraceContext.beginCapture(generation: secondGeneration)
        defer {
            FrameEffectTraceContext.endCapture()
            FrameApplyTrace.shared.endCapture()
            AXWriteLatencyTrace.shared.endCapture()
        }

        let pid: pid_t = 701_001
        let windowId = 701_101
        let frame = CGRect(x: 10, y: 20, width: 300, height: 200)
        let expectedWindow = AXWindowRef(
            element: AXUIElementCreateApplication(pid),
            windowId: windowId
        )
        FrameApplyTrace.recordResult(
            AXFrameApplyResult(
                requestId: 1,
                pid: pid,
                windowId: windowId,
                expectedWindow: expectedWindow,
                targetFrame: frame,
                currentFrameHint: nil,
                writeResult: .skipped(
                    targetFrame: frame,
                    currentFrameHint: nil,
                    failureReason: .cancelled
                ),
                traceRequestId: staleTraceRequestId
            )
        )

        let generations = LockedWindowGenerationMap()
        let request = AppAXFrameWriteRequest(
            requestId: 2,
            pid: pid,
            windowId: windowId,
            expectedWindow: expectedWindow,
            frame: frame,
            currentFrameHint: nil,
            generation: generations.nextGeneration(for: windowId),
            verify: true,
            traceRequestId: staleTraceRequestId
        )
        generations.invalidateAndRemove(windowId)
        _ = AppAXFrameBatchWriter(
            generations: generations,
            suppression: nil,
            hardSuppression: nil,
            trace: .init(context: .init(pid: pid, callbackGeneration: 0), bundleId: nil, lane: .ordinary, drainId: 0)
        ).execute(
            [AppAXFrameMailbox.Item(submissionId: 0, index: 0, request: request, enqueuedAt: nil)].span,
            axApp: AXUIElementCreateApplication(pid),
            isCancelled: { false }
        )

        let offMainIdentifier = DispatchQueue.global().sync {
            FrameEffectTraceContext.currentCaptureIdentifier(staleTraceRequestId)
        }
        XCTAssertEqual(offMainIdentifier, 0)
        XCTAssertTrue(FrameApplyTrace.shared.dump().contains("trace=0"))
        XCTAssertFalse(FrameApplyTrace.shared.dump().contains("trace=\(staleTraceRequestId)"))
        XCTAssertTrue(AXWriteLatencyTrace.shared.dump().contains("event=attempt"))
        XCTAssertTrue(AXWriteLatencyTrace.shared.dump().contains("trace=0"))
        XCTAssertFalse(AXWriteLatencyTrace.shared.dump().contains("trace=\(staleTraceRequestId)"))
    }

    func testRetryMailboxQueueDelayExcludesPriorAttemptAndRefetchTime() {
        XCTAssertEqual(
            AppAXFrameWriteTrace.mailboxQueueDelay(attempt: 1, startedNs: 900, enqueuedAt: 400),
            500
        )
        XCTAssertEqual(
            AppAXFrameWriteTrace.mailboxQueueDelay(attempt: 2, startedNs: 9_000, enqueuedAt: 400),
            0
        )
    }

    @MainActor
    func testTerminalRefusalCarriesAcceptedRetryLineage() throws {
        FrameEffectTraceContext.beginCapture(generation: 105)
        defer { FrameEffectTraceContext.endCapture() }

        let ledger = AXFrameApplicationLedger()
        let pid: pid_t = 704_001
        let windowId = 704_101
        let window = AXWindowRef(
            element: AXUIElementCreateApplication(pid),
            windowId: windowId
        )
        let target = CGRect(x: 20, y: 30, width: 640, height: 480)
        let observed = CGRect(x: 20, y: 30, width: 600, height: 440)
        let failure = AXFrameWriteFailureReason.sizeWriteFailed(.attributeUnsupported)
        let firstRequest = try XCTUnwrap(
            ledger.prepareFrameApplication(
                .init(pid: pid, window: window, frame: target),
                isRetry: false,
                terminalObserver: nil,
                traceOrigin: FrameEffectTraceContext.originForSubmission()
            ).request
        )
        _ = ledger.handleFrameApplyResults([
            WindowAdmissionTestSupport.frameResult(
                request: firstRequest,
                observed: observed,
                failure: failure
            )
        ])
        let retryRequest = try XCTUnwrap(
            ledger.prepareFrameApplication(
                .init(pid: pid, window: window, frame: target),
                isRetry: true,
                terminalObserver: nil,
                parentTraceRequestId: firstRequest.traceRequestId
            ).request
        )
        let outcome = ledger.handleFrameApplyResults([
            WindowAdmissionTestSupport.frameResult(
                request: retryRequest,
                observed: observed,
                failure: failure
            )
        ])
        let refusal = try XCTUnwrap(outcome.terminalRefusals.first)

        XCTAssertEqual(refusal.requestId, retryRequest.requestId)
        XCTAssertEqual(refusal.traceRequestId, retryRequest.traceRequestId)
        XCTAssertNotEqual(refusal.traceRequestId, 0)
    }

    @MainActor
    func testOrdinaryPendingCoalescenceRelatesExistingTraceAndKeepsResultLineage() throws {
        let captureGeneration: UInt64 = 103
        FrameApplyTrace.shared.beginCapture()
        FrameEffectTraceContext.beginCapture(generation: captureGeneration)
        defer {
            FrameEffectTraceContext.endCapture()
            FrameApplyTrace.shared.endCapture()
        }

        let ledger = AXFrameApplicationLedger()
        let pid: pid_t = 702_001
        let windowId = 702_101
        let expectedWindow = AXWindowRef(
            element: AXUIElementCreateApplication(pid),
            windowId: windowId
        )
        let frame = CGRect(x: 20, y: 30, width: 400, height: 300)
        let firstRequest = try XCTUnwrap(
            ledger.prepareFrameApplication(
                .init(pid: pid, window: expectedWindow, frame: frame),
                isRetry: false,
                terminalObserver: nil,
                traceOrigin: FrameEffectTraceContext.originForSubmission()
            ).request
        )
        let coalesced = ledger.prepareFrameApplication(
            .init(pid: pid, window: expectedWindow, frame: frame),
            isRetry: false,
            terminalObserver: nil,
            traceOrigin: FrameEffectTraceContext.originForSubmission()
        )

        XCTAssertNil(coalesced.request)
        let coalescedLine = try XCTUnwrap(
            FrameApplyTrace.shared.dump().split(separator: "\n").first {
                $0.contains("event=ledger-coalesced/pending")
            }
        )
        XCTAssertTrue(coalescedLine.contains("related=\(firstRequest.traceRequestId)"))
        XCTAssertFalse(coalescedLine.contains("terminal"))

        let result = AXFrameApplyResult(
            requestId: firstRequest.requestId,
            pid: pid,
            windowId: windowId,
            expectedWindow: expectedWindow,
            targetFrame: frame,
            currentFrameHint: nil,
            writeResult: AXFrameWriteResult(
                observedFrame: frame,
                writeOrder: .sizeThenPosition,
                sizeError: .success,
                positionError: .success,
                failureReason: nil
            ),
            traceRequestId: firstRequest.traceRequestId
        )
        FrameApplyTrace.recordResult(result)
        _ = ledger.handleFrameApplyResults([result])

        let resultLine = try XCTUnwrap(
            FrameApplyTrace.shared.dump().split(separator: "\n").first {
                $0.contains("event=outcome=confirmed")
            }
        )
        XCTAssertTrue(resultLine.contains("trace=\(firstRequest.traceRequestId)"))
    }

    @MainActor
    func testParkPendingCoalescenceTracksRetryAndSupersessionLineage() throws {
        let captureGeneration: UInt64 = 104
        FrameApplyTrace.shared.beginCapture()
        FrameEffectTraceContext.beginCapture(generation: captureGeneration)
        let manager = AXManager()
        defer {
            manager.cleanup()
            FrameEffectTraceContext.endCapture()
            FrameApplyTrace.shared.endCapture()
        }

        let pid: pid_t = 703_001
        let windowId = 703_101
        let expectedWindow = AXWindowRef(
            element: AXUIElementCreateApplication(pid),
            windowId: windowId
        )
        let frame = CGRect(x: 2_559, y: 16, width: 800, height: 600)
        let target = AXFrameApplicationTarget(pid: pid, window: expectedWindow, frame: frame)
        let firstRequest = try XCTUnwrap(manager.prepareParkFrameApplications([target]).first)

        XCTAssertTrue(manager.prepareParkFrameApplications([target]).isEmpty)
        var lines = FrameApplyTrace.shared.dump().split(separator: "\n")
        let firstCoalesced = try XCTUnwrap(lines.first { $0.contains("event=park-ledger-coalesced/pending") })
        XCTAssertTrue(firstCoalesced.contains("related=\(firstRequest.traceRequestId)"))
        XCTAssertFalse(firstCoalesced.contains("terminal"))

        let failedResult = AXFrameApplyResult(
            requestId: firstRequest.requestId,
            pid: pid,
            windowId: windowId,
            expectedWindow: expectedWindow,
            targetFrame: frame,
            currentFrameHint: nil,
            writeResult: AXFrameWriteResult(
                observedFrame: frame.offsetBy(dx: -1, dy: 0),
                writeOrder: .sizeThenPosition,
                sizeError: .success,
                positionError: .success,
                failureReason: .verificationMismatch
            ),
            traceRequestId: firstRequest.traceRequestId
        )
        let retryRequest = try XCTUnwrap(manager.processParkFrameApplyResults([failedResult]).first)
        XCTAssertTrue(manager.prepareParkFrameApplications([target]).isEmpty)

        let replacementTarget = AXFrameApplicationTarget(
            pid: pid,
            window: expectedWindow,
            frame: frame.offsetBy(dx: -20, dy: 0)
        )
        let replacementRequest = try XCTUnwrap(
            manager.prepareParkFrameApplications([replacementTarget]).first
        )
        lines = FrameApplyTrace.shared.dump().split(separator: "\n")
        let retryCoalesced = try XCTUnwrap(
            lines.last { $0.contains("event=park-ledger-coalesced/pending") }
        )
        let superseded = try XCTUnwrap(
            lines.first { $0.contains("event=outcome=ax-park-cancelled/superseded") }
        )
        XCTAssertTrue(retryCoalesced.contains("related=\(retryRequest.traceRequestId)"))
        XCTAssertTrue(superseded.contains("trace=\(retryRequest.traceRequestId)"))
        XCTAssertTrue(superseded.contains("related=\(replacementRequest.traceRequestId)"))
        XCTAssertTrue(
            lines.contains {
                $0.contains("event=outcome=ax-park-failed/verificationMismatch")
                    && $0.contains("trace=\(firstRequest.traceRequestId)")
            }
        )
    }

    private func observationRequest(
        traceRequestId: UInt64,
        requestId: AXFrameRequestId,
        pid: pid_t,
        windowId: Int,
        frame: CGRect
    ) -> AppAXFrameWriteRequest {
        AppAXFrameWriteRequest(
            requestId: requestId,
            pid: pid,
            windowId: windowId,
            expectedWindow: AXWindowRef(element: AXUIElementCreateApplication(pid), windowId: windowId),
            frame: frame,
            currentFrameHint: nil,
            generation: 1,
            verify: false,
            traceRequestId: traceRequestId
        )
    }

    @MainActor
    func testFrameObservationStaleScheduleHandsOffWithoutSamplingReplacement() throws {
        let tracker = FrameEffectObservationTracker(timeoutNs: 1_000, maxMismatchCount: 2)
        let captureGeneration: UInt64 = 91
        let firstTraceId = captureGeneration << 32 | 1
        let replacementTraceId = captureGeneration << 32 | 2
        let firstTarget = CGRect(x: 10, y: 20, width: 300, height: 200)
        let replacementTarget = CGRect(x: 40, y: 50, width: 600, height: 400)
        tracker.beginCapture(generation: captureGeneration, startTimeoutTask: false)
        defer { tracker.endCapture() }

        tracker.register(
            observationRequest(
                traceRequestId: firstTraceId,
                requestId: 1,
                pid: 7,
                windowId: 42,
                frame: firstTarget
            ),
            pid: 7,
            lane: .ordinary,
            attempt: 1,
            startedNs: 10
        )
        let staleToken = try XCTUnwrap(tracker.noteFrameChanged(windowId: 42, eventNs: 20))
        tracker.register(
            observationRequest(
                traceRequestId: replacementTraceId,
                requestId: 2,
                pid: 7,
                windowId: 42,
                frame: replacementTarget
            ),
            pid: 7,
            lane: .ordinary,
            attempt: 1,
            startedNs: 30
        )
        XCTAssertNil(tracker.noteFrameChanged(windowId: 42, eventNs: 40))

        guard case let .reschedule(replacementToken) = tracker.prepareObservation(
            windowId: 42,
            token: staleToken
        ) else {
            return XCTFail("stale task must hand off without sampling")
        }
        XCTAssertEqual(tracker.pendingCount, 1)
        XCTAssertEqual(
            tracker.prepareObservation(windowId: 42, token: replacementToken),
            .sample
        )
        XCTAssertNil(
            tracker.completeObservation(
                windowId: 42,
                token: replacementToken,
                observed: replacementTarget,
                sampledNs: 50
            )
        )
        XCTAssertEqual(tracker.pendingCount, 0)
    }

    @MainActor
    func testFrameObservationEndCaptureReleasesDictionaryStorage() {
        let tracker = FrameEffectObservationTracker(timeoutNs: 1_000, maxMismatchCount: 2)
        let captureGeneration: UInt64 = 96
        let traceRequestId = captureGeneration << 32 | 1

        tracker.beginCapture(generation: captureGeneration, startTimeoutTask: false)
        tracker.register(
            observationRequest(
                traceRequestId: traceRequestId,
                requestId: 1,
                pid: 7,
                windowId: 42,
                frame: CGRect(x: 10, y: 20, width: 300, height: 200)
            ),
            pid: 7,
            lane: .ordinary,
            attempt: 1,
            startedNs: 10
        )
        XCTAssertNotNil(tracker.noteFrameChanged(windowId: 42, eventNs: 20))
        XCTAssertNil(tracker.noteFrameChanged(windowId: 42, eventNs: 30))
        XCTAssertGreaterThanOrEqual(tracker.retainedStorageCapacity, 3)

        tracker.endCapture()

        XCTAssertEqual(tracker.pendingCount, 0)
        XCTAssertEqual(tracker.retainedStorageCapacity, 0)
    }

    @MainActor
    func testFrameObservationCaptureRestartDiscardsPriorScheduledToken() throws {
        let tracker = FrameEffectObservationTracker(timeoutNs: 1_000, maxMismatchCount: 2)
        let firstGeneration: UInt64 = 93
        let secondGeneration: UInt64 = 94
        let target = CGRect(x: 10, y: 20, width: 300, height: 200)
        let firstTraceRequestId = firstGeneration << 32 | 1
        let secondTraceRequestId = secondGeneration << 32 | 1

        tracker.beginCapture(generation: firstGeneration, startTimeoutTask: false)
        tracker.register(
            observationRequest(
                traceRequestId: firstTraceRequestId,
                requestId: 1,
                pid: 7,
                windowId: 42,
                frame: target
            ),
            pid: 7,
            lane: .ordinary,
            attempt: 1,
            startedNs: 10
        )
        let priorToken = try XCTUnwrap(tracker.noteFrameChanged(windowId: 42, eventNs: 20))
        tracker.endCapture()

        tracker.beginCapture(generation: secondGeneration, startTimeoutTask: false)
        defer { tracker.endCapture() }
        tracker.register(
            observationRequest(
                traceRequestId: secondTraceRequestId,
                requestId: 2,
                pid: 7,
                windowId: 42,
                frame: target
            ),
            pid: 7,
            lane: .ordinary,
            attempt: 1,
            startedNs: 30
        )
        let currentToken = try XCTUnwrap(tracker.noteFrameChanged(windowId: 42, eventNs: 40))

        XCTAssertEqual(tracker.prepareObservation(windowId: 42, token: priorToken), .none)
        XCTAssertEqual(tracker.prepareObservation(windowId: 42, token: currentToken), .sample)
    }

    @MainActor
    func testCancelledOrdinaryRetryRetiresServerObservation() {
        let captureGeneration: UInt64 = 95
        let manager = AXManager()
        let pid: pid_t = 705_001
        let windowId = 705_101
        let target = CGRect(x: 10, y: 20, width: 300, height: 200)
        let expectedWindow = AXWindowRef(
            element: AXUIElementCreateApplication(pid),
            windowId: windowId
        )

        FrameApplyTrace.shared.beginCapture()
        FrameEffectTraceContext.beginCapture(generation: captureGeneration)
        FrameEffectObservationTracker.shared.beginCapture(
            generation: captureGeneration,
            startTimeoutTask: false
        )
        defer {
            manager.cleanup()
            FrameEffectObservationTracker.shared.endCapture()
            FrameEffectTraceContext.endCapture()
            FrameApplyTrace.shared.endCapture()
        }

        let traceRequestId = FrameEffectTraceContext.makeRequestTraceId()
        FrameEffectObservationTracker.shared.register(
            observationRequest(
                traceRequestId: traceRequestId,
                requestId: 1,
                pid: pid,
                windowId: windowId,
                frame: target
            ),
            pid: pid,
            lane: .ordinary,
            attempt: 1,
            startedNs: 10
        )
        manager.scheduleFrameRetry(
            AXFrameRetryRequest(
                requestId: 1,
                pid: pid,
                windowId: windowId,
                expectedWindow: expectedWindow,
                frame: target,
                currentFrameHint: target.offsetBy(dx: -1, dy: 0),
                traceRequestId: traceRequestId
            )
        )

        manager.cancelPendingFrameJobs([(pid: pid, windowId: windowId)], reason: "test")

        XCTAssertEqual(FrameEffectObservationTracker.shared.pendingCount, 0)
        let trace = FrameApplyTrace.shared.dump()
        XCTAssertTrue(trace.contains("event=outcome=skip/cancelled"))
        XCTAssertTrue(trace.contains("event=server-observation/write-terminal/terminal"))
        XCTAssertFalse(trace.contains("server-observation/timeout"))
    }

    @MainActor
    func testFrameJobCancellationRecordsItsCauseAndWhatItCleared() {
        let manager = AXManager()
        let pid: pid_t = 705_002
        let windowId = 705_102
        let target = CGRect(x: 10, y: 20, width: 300, height: 200)
        let window = AXWindowRef(element: AXUIElementCreateApplication(pid), windowId: windowId)
        manager.cancelPendingFrameJobs([(pid: pid, windowId: windowId)], reason: "before-capture")

        FrameApplyTrace.shared.beginCapture()
        defer {
            manager.cleanup()
            FrameApplyTrace.shared.endCapture()
        }
        manager.cancelPendingFrameJobs([(pid: pid, windowId: windowId)], reason: "idle")
        XCTAssertNotNil(manager.stageFrameWrite(for: AXFrameApplicationTarget(pid: pid, window: window, frame: target)))
        manager.cancelPendingFrameJobs([(pid: pid, windowId: windowId)], reason: "invalidation")

        let trace = FrameApplyTrace.shared.dump()
        XCTAssertFalse(trace.contains("cancelled/before-capture"))
        XCTAssertFalse(trace.contains("cancelled/idle"))
        XCTAssertTrue(trace.contains("event=outcome=cancelled/invalidation/pending target=(10,20 300x200)"))
        XCTAssertFalse(manager.hasPendingFrameWrite(for: windowId))
    }

    @MainActor
    func testFrameObservationStopsWhenAXValuesCannotBeCreated() {
        let tracker = FrameEffectObservationTracker(timeoutNs: 1_000, maxMismatchCount: 2)
        let captureGeneration: UInt64 = 92
        let traceRequestId = captureGeneration << 32 | 1
        let target = CGRect(x: 10, y: 20, width: 300, height: 200)
        tracker.beginCapture(generation: captureGeneration, startTimeoutTask: false)
        defer { tracker.endCapture() }
        tracker.register(
            observationRequest(
                traceRequestId: traceRequestId,
                requestId: 1,
                pid: 7,
                windowId: 42,
                frame: target
            ),
            pid: 7,
            lane: .ordinary,
            attempt: 1,
            startedNs: 10
        )

        tracker.noteWriteResult(
            AXFrameApplyResult(
                requestId: 1,
                pid: 7,
                windowId: 42,
                expectedWindow: AXWindowRef(
                    element: AXUIElementCreateApplication(7),
                    windowId: 42
                ),
                targetFrame: target,
                currentFrameHint: nil,
                writeResult: .skipped(
                    targetFrame: target,
                    currentFrameHint: nil,
                    failureReason: .valueCreationFailed
                ),
                traceRequestId: traceRequestId
            )
        )

        XCTAssertEqual(tracker.pendingCount, 0)
    }

    func testLogErrorTapCapturesOnlyErrorAndFault() {
        LogErrorTap.shared.reset()

        Log.config.error("boom-error")
        Log.terminal.fault("boom-fault")
        Log.layout.debug("boom-debug")
        Log.ax.info("boom-info")
        Log.overview.notice("boom-notice")

        let dump = LogErrorTap.shared.dump()
        XCTAssertTrue(dump.contains("boom-error"))
        XCTAssertTrue(dump.contains("boom-fault"))
        XCTAssertFalse(dump.contains("boom-debug"))
        XCTAssertFalse(dump.contains("boom-info"))
        XCTAssertFalse(dump.contains("boom-notice"))
        XCTAssertTrue(dump.contains("[error] config"))
        XCTAssertTrue(dump.contains("[fault] terminal"))

        LogErrorTap.shared.reset()
        XCTAssertEqual(LogErrorTap.shared.dump(), "none")
    }

    func testLogErrorTapBoundsIndividualStrings() {
        LogErrorTap.shared.reset()
        let oversized = String(repeating: "🪟", count: 2_000)

        LogErrorTap.shared.record(category: oversized, level: oversized, message: oversized)

        let dump = LogErrorTap.shared.dump()
        XCTAssertFalse(dump.contains(oversized))
        XCTAssertLessThanOrEqual(
            dump.utf8.count,
            RuntimeTraceLimits.diagnosticStringBytes * 3 + 128
        )
        LogErrorTap.shared.reset()
    }

    func testLayoutBuildMetricsSeparatesRoutes() {
        var metrics = LayoutBuildMetrics()
        metrics.recordBuild(seconds: 0.001, route: .relayout, workspaceCount: 1, windowCount: 12)
        metrics.recordBuild(seconds: 0.002, route: .scrollTick, workspaceCount: 1, windowCount: 12)

        let dump = metrics.dump()
        XCTAssertTrue(dump.contains("builds=2"))
        XCTAssertTrue(dump.contains("route=relayout ws=1 win=11-20"))
        XCTAssertTrue(dump.contains("route=scrollTick ws=1 win=11-20"))
    }
}
