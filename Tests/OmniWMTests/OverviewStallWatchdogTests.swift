// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Darwin
import Foundation
@testable import OmniWM
import XCTest

final class OverviewStallWatchdogTests: XCTestCase {
    // MARK: Frame-pointer walker

    /// A synthetic stack: words at `base`, `base + 8`, … up to `high`. Reads outside it are recorded, so a test fails
    /// if the walker ever dereferences an address it has not bounds-checked.
    private final class SyntheticStack {
        let base: UInt64 = 0x1_0000_0000
        let words: Int
        var memory: [UInt64]
        var strayReads: [UInt64] = []

        init(words: Int) {
            self.words = words
            memory = Array(repeating: 0, count: words)
        }

        var high: UInt64 {
            base + UInt64(words * 8)
        }

        func address(word: Int) -> UInt64 {
            base + UInt64(word * 8)
        }

        /// A frame record at `word`: the caller's frame pointer, then the return address.
        func record(at word: Int, next: UInt64, returnAddress: UInt64) {
            memory[word] = next
            memory[word + 1] = returnAddress
        }

        func read(_ address: UInt64) -> UInt64 {
            guard address >= base, address + 8 <= high, (address - base) % 8 == 0 else {
                strayReads.append(address)
                return 0xDEAD_BEEF
            }
            return memory[Int((address - base) / 8)]
        }

        func walk(pc: UInt64 = 0xA000, lr: UInt64, fp: UInt64, low: UInt64? = nil, high: UInt64? = nil) -> [UInt64] {
            OverviewFramePointerWalker.walk(
                pc: pc, lr: lr, fp: fp, stackLow: low ?? base, stackHigh: high ?? self.high, read: read
            )
        }
    }

    func testAValidChainIsWalkedToItsEndInnermostFirst() {
        let stack = SyntheticStack(words: 32)
        stack.record(at: 2, next: stack.address(word: 8), returnAddress: 0xB100)
        stack.record(at: 8, next: stack.address(word: 16), returnAddress: 0xB200)
        stack.record(at: 16, next: 0, returnAddress: 0xB300)
        // The link register equals the first record's return address: the top function has its own frame.
        let frames = stack.walk(lr: 0xB100, fp: stack.address(word: 2))
        XCTAssertEqual(frames, [0xA000, 0xB100, 0xB200, 0xB300])
        XCTAssertEqual(stack.strayReads, [])
    }

    func testALeafFunctionsCallerIsTakenFromTheLinkRegister() {
        let stack = SyntheticStack(words: 16)
        stack.record(at: 2, next: 0, returnAddress: 0xB200)
        let frames = stack.walk(lr: 0xB100, fp: stack.address(word: 2))
        XCTAssertEqual(frames, [0xA000, 0xB100, 0xB200])
    }

    func testACycleEndsTheWalk() {
        let stack = SyntheticStack(words: 32)
        stack.record(at: 4, next: stack.address(word: 10), returnAddress: 0xB100)
        // Points back down at the first record.
        stack.record(at: 10, next: stack.address(word: 4), returnAddress: 0xB200)
        let frames = stack.walk(lr: 0xB100, fp: stack.address(word: 4))
        XCTAssertEqual(frames, [0xA000, 0xB100, 0xB200])
        XCTAssertEqual(stack.strayReads, [])
    }

    func testAFramePointerOutsideTheStackIsNeverRead() {
        let stack = SyntheticStack(words: 32)
        stack.record(at: 2, next: stack.high + 64, returnAddress: 0xB100)
        XCTAssertEqual(stack.walk(lr: 0xB100, fp: stack.address(word: 2)), [0xA000, 0xB100])
        // A record whose second word would sit past the top is outside too.
        stack.record(at: 2, next: stack.high - 8, returnAddress: 0xB100)
        XCTAssertEqual(stack.walk(lr: 0xB100, fp: stack.address(word: 2)), [0xA000, 0xB100])
        // Below the lower bound (the stack pointer): not read either.
        stack.record(at: 20, next: stack.address(word: 26), returnAddress: 0xB100)
        XCTAssertEqual(stack.walk(lr: 0xB900, fp: stack.address(word: 20), low: stack.address(word: 22)), [0xA000, 0xB900])
        XCTAssertEqual(stack.strayReads, [])
    }

    func testAMisalignedFramePointerEndsTheWalk() {
        let stack = SyntheticStack(words: 32)
        stack.record(at: 2, next: stack.address(word: 8) + 4, returnAddress: 0xB100)
        XCTAssertEqual(stack.walk(lr: 0xB100, fp: stack.address(word: 2)), [0xA000, 0xB100])
        XCTAssertEqual(stack.walk(lr: 0xB100, fp: stack.address(word: 2) + 1), [0xA000, 0xB100])
        XCTAssertEqual(stack.strayReads, [])
    }

    func testTheWalkStopsAtFortyEightFrames() {
        let stack = SyntheticStack(words: 256)
        for index in 0 ..< 100 {
            stack.record(at: index * 2, next: stack.address(word: index * 2 + 2), returnAddress: 0xC000 + UInt64(index))
        }
        let frames = stack.walk(lr: 0xC000, fp: stack.address(word: 0))
        XCTAssertEqual(frames.count, OverviewFramePointerWalker.maximumFrames)
        XCTAssertEqual(frames.first, 0xA000)
        XCTAssertEqual(frames.last, 0xC000 + UInt64(OverviewFramePointerWalker.maximumFrames - 2))
    }

    func testPointerAuthenticationBitsAreStripped() {
        let stack = SyntheticStack(words: 16)
        let signed: UInt64 = 0x802A_0000_0000_0000 | 0x1_8000_1234
        stack.record(at: 2, next: 0, returnAddress: signed)
        let frames = stack.walk(pc: 0x0055_0001_0000_4000, lr: 0x0011_0001_8000_1234, fp: stack.address(word: 2))
        // The signed link register strips to the same return address, so it is not counted twice.
        XCTAssertEqual(frames, [0x1_0000_4000, 0x1_8000_1234])
    }

    func testNoUsableFrameRecordLeavesTheProgramCounterAndLinkRegister() {
        let stack = SyntheticStack(words: 8)
        XCTAssertEqual(stack.walk(lr: 0xB100, fp: 0), [0xA000, 0xB100])
        XCTAssertEqual(stack.walk(lr: 0, fp: 0), [0xA000])
        XCTAssertEqual(stack.strayReads, [])
    }

    #if arch(arm64)
    /// The capture reads registers by index from `arm_thread_state64_t`; the SDK's layout must match.
    func testThreadStateLayoutMatchesTheCapturesIndices() {
        XCTAssertEqual(MemoryLayout<arm_thread_state64_t>.size, 34 * 8)
        XCTAssertEqual(MemoryLayout<arm_thread_state64_t>.offset(of: \.__fp), 29 * 8)
        XCTAssertEqual(MemoryLayout<arm_thread_state64_t>.offset(of: \.__lr), 30 * 8)
        XCTAssertEqual(MemoryLayout<arm_thread_state64_t>.offset(of: \.__sp), 31 * 8)
        XCTAssertEqual(MemoryLayout<arm_thread_state64_t>.offset(of: \.__pc), 32 * 8)
    }

    /// The real thing, on the test runner's own main thread: blocked on a semaphore, it is suspended, walked,
    /// resumed and symbolicated from another thread. Opens nothing and starts no capture.
    @MainActor
    func testCapturesTheBlockedMainThreadsStack() {
        let identity = OverviewMainThreadIdentity.current()
        let release = DispatchSemaphore(value: 0)
        /// Written by the capturing thread before it signals, read here after the wait.
        final class Result: @unchecked Sendable {
            var frames: [OverviewStackFrame] = []
        }
        let result = Result()
        let thread = Thread {
            usleep(20_000)
            let capture = OverviewThreadStackCapture()
            let taken = capture.capture(identity)
            if taken.stage == .none {
                let addresses = Array(UnsafeBufferPointer(start: capture.frames, count: taken.count))
                result.frames = OverviewStackSymbolizer.symbolicate(addresses)
            }
            release.signal()
        }
        thread.start()
        release.wait()
        let frames = result.frames
        XCTAssertGreaterThan(frames.count, 3, "\(frames.map(\.label))")
        XCTAssertFalse(frames[0].isApp, "\(frames.map(\.label))")
        XCTAssertTrue(
            frames.contains { $0.isApp && $0.symbol.contains("testCapturesTheBlockedMainThreadsStack") },
            "\(frames.map(\.label))"
        )
    }
    #endif

    // MARK: Sampling

    func testSamplesOnceAStallPassesOneAndAHalfBudgetsThenEveryEightMillisecondsUpToFour() {
        var policy = OverviewStallSamplingPolicy()
        let budget = 1.0 / 120
        XCTAssertFalse(policy.shouldSample(now: 10.012, heartbeat: 10, budget: budget, sessionSamples: 0))
        XCTAssertTrue(policy.shouldSample(now: 10.013, heartbeat: 10, budget: budget, sessionSamples: 0))
        XCTAssertFalse(policy.shouldSample(now: 10.015, heartbeat: 10, budget: budget, sessionSamples: 1))
        XCTAssertTrue(policy.shouldSample(now: 10.022, heartbeat: 10, budget: budget, sessionSamples: 1))
        XCTAssertTrue(policy.shouldSample(now: 10.031, heartbeat: 10, budget: budget, sessionSamples: 2))
        XCTAssertTrue(policy.shouldSample(now: 10.040, heartbeat: 10, budget: budget, sessionSamples: 3))
        XCTAssertFalse(policy.shouldSample(now: 10.100, heartbeat: 10, budget: budget, sessionSamples: 4))
        // A new heartbeat, then a new stall: sampled again.
        XCTAssertFalse(policy.shouldSample(now: 10.105, heartbeat: 10.1, budget: budget, sessionSamples: 4))
        XCTAssertTrue(policy.shouldSample(now: 10.115, heartbeat: 10.1, budget: budget, sessionSamples: 4))
    }

    func testStopsAtSixteenSamplesASession() {
        var policy = OverviewStallSamplingPolicy()
        XCTAssertFalse(policy.shouldSample(now: 11, heartbeat: 10, budget: 0.008, sessionSamples: 16))
        XCTAssertTrue(policy.shouldSample(now: 11, heartbeat: 10, budget: 0.008, sessionSamples: 15))
    }

    // MARK: Report

    private func frame(_ image: String, _ symbol: String, app: Bool = false) -> OverviewStackFrame {
        OverviewStackFrame(image: image, symbol: symbol, isApp: app)
    }

    private var machWait: [OverviewStackFrame] {
        [
            frame("libsystem_kernel.dylib", "mach_msg2_trap"),
            frame("SkyLight", "SLSGetWindowBounds"),
            frame("OmniWM", "OverviewSnapshot.build()", app: true),
            frame("OmniWM", "OverviewController.beginOpening() -> Bool", app: true),
        ]
    }

    private var commit: [OverviewStackFrame] {
        [frame("QuartzCore", "CA::Transaction::commit()"), frame("OmniWM", "OverviewView.updateLayer()", app: true)]
    }

    func testOneLinePerStackMostFrequentFirstThenFirstSeen() {
        let samples = [
            OverviewStallSample(closing: false, millisecondsIntoTransition: 4, frames: commit),
            OverviewStallSample(closing: false, millisecondsIntoTransition: 12.4, frames: machWait),
            OverviewStallSample(closing: false, millisecondsIntoTransition: 20, frames: machWait),
            OverviewStallSample(closing: true, millisecondsIntoTransition: 30, frames: [frame("AppKit", "-[NSView display]")]),
        ]
        let lines = OverviewStallReport.lines(samples)
        XCTAssertEqual(lines.count, 3)
        XCTAssertEqual(
            lines[0],
            "overview_stall n=2 at=open ms_into=12 top=libsystem_kernel.dylib`mach_msg2_trap"
                + " app=OverviewSnapshot.build() stack=libsystem_kernel.dylib`mach_msg2_trap < SkyLight`SLSGetWindowBounds"
                + " < OmniWM`OverviewSnapshot.build() < OmniWM`OverviewController.beginOpening() -> Bool"
        )
        XCTAssertTrue(lines[1].hasPrefix("overview_stall n=1 at=open ms_into=4 top=QuartzCore`CA::Transaction::commit()"))
        XCTAssertTrue(lines[2].hasPrefix("overview_stall n=1 at=close ms_into=30 top=AppKit`-[NSView display] app=- "))
    }

    func testAtMostFourLinesEachUnderTheLengthCap() {
        let long = String(repeating: "x", count: 119)
        var samples: [OverviewStallSample] = []
        for index in 0 ..< 6 {
            let frames = (0 ..< 20).map { frame("Image\(index)", "\(long)\($0)", app: $0 == 5) }
            samples.append(OverviewStallSample(closing: false, millisecondsIntoTransition: 1, frames: frames))
        }
        let lines = OverviewStallReport.lines(samples)
        XCTAssertEqual(lines.count, 4)
        for line in lines {
            XCTAssertLessThanOrEqual(line.count, OverviewStallReport.maximumLineLength)
            // Cut at a frame boundary, never inside one.
            XCTAssertFalse(line.hasSuffix(" < "))
            XCTAssertTrue(line.contains(" stack=Image"))
        }
    }

    func testTheSignatureIsTheInnermostTenFrames() {
        let deep = (0 ..< 14).map { frame("Lib", "f\($0)") }
        var other = deep
        other[12] = frame("Lib", "different")
        XCTAssertEqual(OverviewStallReport.signature(deep), OverviewStallReport.signature(other))
        other[3] = frame("Lib", "different")
        XCTAssertNotEqual(OverviewStallReport.signature(deep), OverviewStallReport.signature(other))
    }

    // MARK: Kept picture

    private func conditions(
        capturedAt: Double = 10.2,
        lastChange: Double = 10.0,
        runningSince: Double? = 1,
        now: Double = 10.21
    ) -> OverviewWarmFrameRule.Conditions {
        .init(
            wanted: true,
            animationsEnabled: true,
            lowPower: false,
            permitted: true,
            sameDisplay: true,
            runningSince: runningSince,
            stripMoving: false,
            picture: (capturedAt, 3_456, 2_234),
            expectedSize: (3_456, 2_234),
            lastGeometryChange: lastChange,
            now: now
        )
    }

    func testWarmSkipReasonsInOrder() {
        XCTAssertNil(OverviewWarmFrameRule.skipReason(conditions()))
        var value = conditions()
        value.animationsEnabled = false
        value.lowPower = true
        XCTAssertEqual(OverviewWarmFrameRule.skipReason(value), .disabled)
        value = conditions()
        value.wanted = false
        XCTAssertEqual(OverviewWarmFrameRule.skipReason(value), .disabled)
        value = conditions()
        value.lowPower = true
        value.permitted = false
        XCTAssertEqual(OverviewWarmFrameRule.skipReason(value), .lowPower)
        value = conditions()
        value.permitted = false
        value.sameDisplay = false
        XCTAssertEqual(OverviewWarmFrameRule.skipReason(value), .noPermission)
        value = conditions()
        value.sameDisplay = false
        value.runningSince = nil
        XCTAssertEqual(OverviewWarmFrameRule.skipReason(value), .wrongDisplay)
        value = conditions()
        value.runningSince = nil
        value.stripMoving = true
        XCTAssertEqual(OverviewWarmFrameRule.skipReason(value), .off)
        value = conditions()
        value.stripMoving = true
        value.picture = nil
        XCTAssertEqual(OverviewWarmFrameRule.skipReason(value), .stripMoving)
        value = conditions()
        value.picture = nil
        XCTAssertEqual(OverviewWarmFrameRule.skipReason(value), .noFrameYet)
        value = conditions(capturedAt: 10.01)
        value.expectedSize = (3_024, 1_964)
        XCTAssertEqual(OverviewWarmFrameRule.skipReason(value), .sizeMismatch)
        XCTAssertEqual(OverviewWarmFrameRule.skipReason(conditions(capturedAt: 10.01)), .staleGeometry)
    }

    /// The stream delivers only when the screen changes, so the frame showing windows where they stopped is taken
    /// within a frame or two of the move and no later one comes. Once a quiet period has passed it serves.
    func testAFrameTakenOnTheHeelsOfTheLastMoveServesOnceTheStreamHasBeenQuiet() {
        let quiet = OverviewWarmFrameRule.quietPeriod
        XCTAssertEqual(OverviewWarmFrameRule.skipReason(conditions(capturedAt: 10.016, now: 10.1)), .staleGeometry)
        XCTAssertNil(OverviewWarmFrameRule.skipReason(conditions(capturedAt: 10.016, now: 10 + quiet + 0.001)))
        // Overview's close bumps the clock but its panel is not in the picture: an older frame serves after the quiet.
        XCTAssertNil(OverviewWarmFrameRule.skipReason(conditions(capturedAt: 5, now: 10 + quiet + 0.001)))
        // A stream that started after the move has not had the quiet period yet.
        XCTAssertEqual(
            OverviewWarmFrameRule.skipReason(conditions(capturedAt: 10.016, runningSince: 10.2, now: 10 + quiet + 0.001)),
            .staleGeometry
        )
        // Taken well after the move: serves at once.
        XCTAssertNil(OverviewWarmFrameRule.skipReason(conditions(capturedAt: 10.06, now: 10.07)))
    }

    // MARK: Lateness and gaps

    func testLatenessIsCallbackTimeBehindTheTimestamp() {
        XCTAssertEqual(OverviewSessionStats.lateness(timestamp: 10, callbackAt: 10.0042), 4.2, accuracy: 1e-9)
        XCTAssertEqual(OverviewSessionStats.lateness(timestamp: 10, callbackAt: 9.999), 0)
    }

    /// Callbacks that each run late, but for consecutive refreshes, are late without being stalls: gaps come from
    /// the timestamps only.
    @MainActor
    func testLateCallbacksAreNotStallsWhenTheTimestampsAdvanceOneRefreshAtATime() {
        let recorder = OverviewSessionRecorder(sink: { _ in })
        recorder.begin(windowCount: 1, displaySize: .zero, refreshRate: 120, at: 0)
        recorder.transitionChanged(active: true, closing: false)
        let budget = 1.0 / 120
        for index in 0 ..< 20 {
            let timestamp = Double(index) * budget
            recorder.frame(at: timestamp, callbackAt: timestamp + (index == 10 ? 0.020 : 0.001))
        }
        recorder.end()
        let line = recorder.lastLine ?? ""
        XCTAssertTrue(line.contains(" stalls=0 "), line)
        XCTAssertTrue(line.contains(" late_p95=1.0ms late_max=20.0ms "), line)
        XCTAssertTrue(line.hasSuffix(" warm=- stall_samples=0"), line)
    }

    @MainActor
    func testTheWarmFieldSaysWhetherTheKeptPictureServed() {
        let recorder = OverviewSessionRecorder(sink: { _ in })
        recorder.begin(windowCount: 1, displaySize: .zero, refreshRate: 120, at: 0)
        recorder.warmPicture(skipped: .staleGeometry)
        recorder.end()
        XCTAssertTrue(recorder.lastLine?.contains(" warm=skip:stale_geometry ") == true, recorder.lastLine ?? "")
        recorder.begin(windowCount: 1, displaySize: .zero, refreshRate: 120, at: 0)
        recorder.warmPicture(skipped: nil)
        recorder.end()
        XCTAssertTrue(recorder.lastLine?.contains(" warm=used ") == true, recorder.lastLine ?? "")
    }
}
