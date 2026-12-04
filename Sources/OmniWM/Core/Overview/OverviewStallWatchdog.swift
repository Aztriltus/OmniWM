// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Darwin
import Foundation
import QuartzCore
import Synchronization

/// One symbolicated frame of a sampled main-thread stack.
struct OverviewStackFrame: Equatable, Sendable {
    /// The image's file name, such as `libsystem_kernel.dylib`.
    var image: String
    /// The nearest symbol, demangled when it is a Swift one, or `+0x…` from the image base when there is none.
    var symbol: String
    /// The frame is in this app's own image.
    var isApp: Bool

    var label: String {
        "\(image)`\(symbol)"
    }
}

/// One sample of the main thread's stack, taken while it stalled during an Overview transition.
struct OverviewStallSample: Equatable, Sendable {
    var closing: Bool
    var millisecondsIntoTransition: Double
    /// Innermost first.
    var frames: [OverviewStackFrame]
}

/// Walks an arm64 frame-pointer chain. Pure: memory is read through `read`, and every address is checked against
/// the stack bounds before it is read, so it can be run over a synthetic stack in tests and over a suspended thread's
/// real stack in the watchdog.
///
/// A frame record is two words at the frame pointer: the caller's frame pointer, then the return address. The chain
/// is followed while each record lies inside `[stackLow, stackHigh)`, is 8-byte aligned, and each next record is
/// strictly higher than the last (stacks grow down, so this also ends any cycle). The link register is added after the
/// program counter when it differs from the first record's return address: a leaf function such as a kernel trap has
/// no frame record of its own, so its caller is only in the link register.
enum OverviewFramePointerWalker {
    static let maximumFrames = 48
    /// arm64 user addresses are 47 bits on macOS; pointer-authentication signatures sit above them.
    static let addressMask: UInt64 = 0x0000_7FFF_FFFF_FFFF

    @inline(__always)
    static func strip(_ address: UInt64) -> UInt64 {
        address & addressMask
    }

    /// Whether a frame record (two words) at `address` lies wholly inside `[stackLow, stackHigh)` and is aligned.
    @inline(__always)
    static func isValidFrameRecord(_ address: UInt64, stackLow: UInt64, stackHigh: UInt64) -> Bool {
        address & 0x7 == 0 && stackHigh >= 16 && address >= stackLow && address <= stackHigh - 16
    }

    /// Writes up to `capacity` (at most `maximumFrames`) return addresses into `buffer`, innermost first, and returns
    /// how many. Allocation-free and non-generic, so it is safe to run while the target thread is suspended.
    static func walk(
        pc: UInt64,
        lr: UInt64,
        fp: UInt64,
        stackLow: UInt64,
        stackHigh: UInt64,
        into buffer: UnsafeMutablePointer<UInt64>,
        capacity: Int,
        read: (UInt64) -> UInt64
    ) -> Int {
        let limit = min(capacity, maximumFrames)
        guard limit > 0 else { return 0 }
        var count = 0
        let firstPC = strip(pc)
        if firstPC != 0 {
            buffer[0] = firstPC
            count = 1
        }
        let link = strip(lr)
        var linkPending = link != 0
        var frame = fp
        while count < limit {
            guard isValidFrameRecord(frame, stackLow: stackLow, stackHigh: stackHigh) else { break }
            let next = read(frame)
            let returnAddress = strip(read(frame &+ 8))
            if linkPending {
                linkPending = false
                if link != returnAddress {
                    buffer[count] = link
                    count += 1
                    guard count < limit else { break }
                }
            }
            guard returnAddress != 0 else { break }
            buffer[count] = returnAddress
            count += 1
            guard next > frame else { break }
            frame = next
        }
        // No usable frame record at all: the link register is still the caller.
        if linkPending, count < limit {
            buffer[count] = link
            count += 1
        }
        return count
    }

    /// The same walk into a fresh array, for tests.
    static func walk(
        pc: UInt64,
        lr: UInt64,
        fp: UInt64,
        stackLow: UInt64,
        stackHigh: UInt64,
        capacity: Int = maximumFrames,
        read: (UInt64) -> UInt64
    ) -> [UInt64] {
        let buffer = UnsafeMutablePointer<UInt64>.allocate(capacity: max(1, capacity))
        defer { buffer.deallocate() }
        let count = walk(
            pc: pc, lr: lr, fp: fp, stackLow: stackLow, stackHigh: stackHigh,
            into: buffer, capacity: capacity, read: read
        )
        return Array(UnsafeBufferPointer(start: buffer, count: count))
    }
}

/// When the watchdog samples. Pure, so the rule is testable.
///
/// A stall is the heartbeat (the measuring display link's last callback) older than 1.5 frame budgets. The first
/// sample is taken as soon as that is seen, then one every 8 ms while the same stall goes on, at most four per stall
/// and sixteen per session.
struct OverviewStallSamplingPolicy {
    static let thresholdBudgets = 1.5
    static let resampleInterval: Double = 0.008
    static let maximumSamplesPerStall = 4
    static let maximumSamplesPerSession = 16

    private var stallHeartbeat: Double?
    private(set) var samplesThisStall = 0
    private var lastSampleAt = 0.0

    /// All times in seconds on one monotonic clock.
    mutating func shouldSample(now: Double, heartbeat: Double, budget: Double, sessionSamples: Int) -> Bool {
        guard sessionSamples < Self.maximumSamplesPerSession else { return false }
        guard now - heartbeat > budget * Self.thresholdBudgets else { return false }
        if stallHeartbeat != heartbeat {
            stallHeartbeat = heartbeat
            samplesThisStall = 0
        }
        guard samplesThisStall < Self.maximumSamplesPerStall else { return false }
        if samplesThisStall > 0, now - lastSampleAt < Self.resampleInterval { return false }
        samplesThisStall += 1
        lastSampleAt = now
        return true
    }
}

/// Folds a session's samples into at most four log lines, one per distinct stack, most frequent first. Pure.
enum OverviewStallReport {
    static let maximumLines = 4
    static let maximumLineLength = 900
    static let stackFrames = 10

    /// The innermost ten frames, which is what tells two stalls apart.
    static func signature(_ frames: [OverviewStackFrame]) -> String {
        frames.prefix(stackFrames).map(\.label).joined(separator: " < ")
    }

    /// `overview_stall n=3 at=open ms_into=42 top=libsystem_kernel.dylib`mach_msg2_trap app=… stack=a < b < …`
    static func lines(
        _ samples: [OverviewStallSample],
        maximumLines: Int = maximumLines,
        maximumLength: Int = maximumLineLength
    ) -> [String] {
        struct Group {
            var count: Int
            let first: Int
            let sample: OverviewStallSample
        }
        var groups: [String: Group] = [:]
        for (index, sample) in samples.enumerated() {
            let key = signature(sample.frames)
            if var group = groups[key] {
                group.count += 1
                groups[key] = group
            } else {
                groups[key] = Group(count: 1, first: index, sample: sample)
            }
        }
        let ranked = groups.values.sorted { first, second in
            if first.count != second.count { return first.count > second.count }
            return first.first < second.first
        }
        return ranked.prefix(max(0, maximumLines)).map { line(for: $0.sample, count: $0.count, maximumLength: maximumLength) }
    }

    static func line(for sample: OverviewStallSample, count: Int, maximumLength: Int) -> String {
        let frames = sample.frames
        let top = (frames.first { !$0.isApp } ?? frames.first)?.label ?? "-"
        let app = frames.first(where: \.isApp)?.symbol ?? "-"
        let head = "overview_stall n=\(count) at=\(sample.closing ? "close" : "open")"
            + " ms_into=\(Int(sample.millisecondsIntoTransition.rounded()))"
            + " top=\(top) app=\(app) stack="
        guard head.count < maximumLength else { return String(head.prefix(maximumLength)) }
        var result = head
        var added = 0
        for frame in frames.prefix(stackFrames) {
            let piece = added == 0 ? frame.label : " < " + frame.label
            guard result.count + piece.count <= maximumLength else { break }
            result += piece
            added += 1
        }
        if added == 0 { result += "-" }
        return String(result.prefix(maximumLength))
    }
}

/// Symbolicates sampled addresses with `dladdr`, demangling Swift names when the runtime's demangler is there.
/// Called only after the main thread has been resumed, off the main thread.
enum OverviewStackSymbolizer {
    static let maximumSymbolLength = 120

    private typealias Demangle = @convention(c) (
        UnsafePointer<CChar>?, Int, UnsafeMutablePointer<CChar>?, UnsafeMutablePointer<Int>?, UInt32
    ) -> UnsafeMutablePointer<CChar>?

    private static let demangler: Demangle? = {
        // RTLD_DEFAULT
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "swift_demangle") else { return nil }
        return unsafeBitCast(symbol, to: Demangle.self)
    }()

    /// The base address of the image this code is in: the app's own image.
    static let appImageBase: UInt = {
        let marker: @convention(c) () -> Void = {}
        var info = Dl_info()
        guard dladdr(unsafeBitCast(marker, to: UnsafeRawPointer.self), &info) != 0 else { return 0 }
        return UInt(bitPattern: info.dli_fbase)
    }()

    /// Frames innermost first. Return addresses (every frame after the first) point after their call, so they are
    /// looked up one byte earlier. Consecutive identical frames are folded into one.
    static func symbolicate(_ addresses: [UInt64]) -> [OverviewStackFrame] {
        var frames: [OverviewStackFrame] = []
        for (index, address) in addresses.enumerated() {
            let lookup = index == 0 || address == 0 ? address : address - 1
            let frame = symbolicate(address: lookup)
            if frame != frames.last { frames.append(frame) }
        }
        return frames
    }

    private static func symbolicate(address: UInt64) -> OverviewStackFrame {
        var info = Dl_info()
        guard let pointer = UnsafeRawPointer(bitPattern: UInt(address)), dladdr(pointer, &info) != 0 else {
            return OverviewStackFrame(image: "?", symbol: "0x" + String(address, radix: 16), isApp: false)
        }
        let base = UInt(bitPattern: info.dli_fbase)
        let image = info.dli_fname.map { String(cString: $0) }.map { ($0 as NSString).lastPathComponent } ?? "?"
        let symbol: String
        if let name = info.dli_sname {
            symbol = demangled(name)
        } else {
            symbol = "+0x" + String(UInt(address) &- base, radix: 16)
        }
        return OverviewStackFrame(image: image, symbol: symbol, isApp: base != 0 && base == appImageBase)
    }

    private static func demangled(_ name: UnsafePointer<CChar>) -> String {
        var text = String(cString: name)
        if let demangler, let result = demangler(name, strlen(name), nil, nil, 0) {
            text = String(cString: result)
            free(result)
        }
        text = text.replacingOccurrences(of: "OmniWM.", with: "")
        return text.count > maximumSymbolLength ? String(text.prefix(maximumSymbolLength - 1)) + "…" : text
    }
}

/// The main thread's Mach port and stack range, read once on the main thread.
struct OverviewMainThreadIdentity: Sendable {
    let port: mach_port_t
    let stackLow: UInt64
    let stackHigh: UInt64

    @MainActor
    static func current() -> OverviewMainThreadIdentity {
        let thread = pthread_self()
        let high = UInt64(UInt(bitPattern: pthread_get_stackaddr_np(thread)))
        let size = UInt64(pthread_get_stacksize_np(thread))
        return OverviewMainThreadIdentity(
            port: pthread_mach_thread_np(thread),
            stackLow: high > size ? high - size : 0,
            stackHigh: high
        )
    }
}

#if arch(arm64)
/// Suspends a thread, reads its registers, walks its frame-pointer chain and resumes it.
///
/// Between `thread_suspend` and `thread_resume` only Mach calls and raw reads of the target's stack run, into buffers
/// allocated in `init`: the suspended thread may hold the malloc, dyld, Objective-C or Swift runtime lock, so taking
/// any of them here would deadlock the app. `init` also walks a synthetic stack once, so any lazily created runtime
/// state the walk needs exists before the first real suspension.
final class OverviewThreadStackCapture {
    enum Stage: String {
        case none, suspend, state, resume
    }

    struct Result {
        var count: Int
        var stage: Stage
        var code: kern_return_t
    }

    /// `arm_thread_state64_t`: x0-x28, fp, lr, sp, pc, cpsr and padding, as 34 words (68 `natural_t`s).
    static let resumeAttempts = 50
    private static let stateWords = 34
    private static let fpIndex = 29
    private static let lrIndex = 30
    private static let spIndex = 31
    private static let pcIndex = 32

    let frames: UnsafeMutablePointer<UInt64>
    private let state: UnsafeMutablePointer<UInt64>
    private let stateAsNatural: UnsafeMutablePointer<natural_t>
    private let stateCount: UnsafeMutablePointer<mach_msg_type_number_t>

    init() {
        frames = .allocate(capacity: OverviewFramePointerWalker.maximumFrames)
        frames.initialize(repeating: 0, count: OverviewFramePointerWalker.maximumFrames)
        state = .allocate(capacity: Self.stateWords)
        state.initialize(repeating: 0, count: Self.stateWords)
        stateAsNatural = UnsafeMutableRawPointer(state).assumingMemoryBound(to: natural_t.self)
        stateCount = .allocate(capacity: 1)
        stateCount.initialize(to: 0)
        warmUp()
    }

    deinit {
        frames.deallocate()
        state.deallocate()
        stateCount.deallocate()
    }

    /// Captures `target`'s stack into `frames`.
    func capture(_ target: OverviewMainThreadIdentity) -> Result {
        let suspended = thread_suspend(target.port)
        guard suspended == KERN_SUCCESS else { return Result(count: 0, stage: .suspend, code: suspended) }
        // --- The target is stopped: no allocation, locks, logging or runtime calls until it is resumed. ---
        stateCount.pointee = mach_msg_type_number_t(Self.stateWords * 2)
        let got = thread_get_state(target.port, ARM_THREAD_STATE64, stateAsNatural, stateCount)
        var count = 0
        if got == KERN_SUCCESS {
            let sp = state[Self.spIndex]
            count = OverviewFramePointerWalker.walk(
                pc: state[Self.pcIndex],
                lr: state[Self.lrIndex],
                fp: state[Self.fpIndex],
                stackLow: max(target.stackLow, sp),
                stackHigh: target.stackHigh,
                into: frames,
                capacity: OverviewFramePointerWalker.maximumFrames,
                read: Self.readWord
            )
        }
        var resumed = thread_resume(target.port)
        // A failed resume leaves the main thread stopped, so it is tried again before anything else: a few dozen
        // attempts with a yield between, which allocate nothing.
        var attempts = 1
        while resumed != KERN_SUCCESS, attempts < Self.resumeAttempts {
            _ = sched_yield()
            resumed = thread_resume(target.port)
            attempts += 1
        }
        // --- Resumed. ---
        if resumed != KERN_SUCCESS { return Result(count: 0, stage: .resume, code: resumed) }
        if got != KERN_SUCCESS { return Result(count: 0, stage: .state, code: got) }
        return Result(count: count, stage: .none, code: KERN_SUCCESS)
    }

    @inline(__always)
    private static func readWord(_ address: UInt64) -> UInt64 {
        UnsafePointer<UInt64>(bitPattern: UInt(address))?.pointee ?? 0
    }

    private func warmUp() {
        let words = UnsafeMutablePointer<UInt64>.allocate(capacity: 8)
        defer { words.deallocate() }
        words.initialize(repeating: 0, count: 8)
        let low = UInt64(UInt(bitPattern: words))
        words[2] = low + 32
        words[3] = 0x1000
        _ = OverviewFramePointerWalker.walk(
            pc: 0x2000, lr: 0x3000, fp: low + 16, stackLow: low, stackHigh: low + 64,
            into: frames, capacity: OverviewFramePointerWalker.maximumFrames, read: Self.readWord
        )
        _ = state[Self.pcIndex]
        stateCount.pointee = 0
    }
}
#endif

/// When the watchdog may run at all. Pure, so the rule is testable.
///
/// It is off unless the defaults key `OverviewStallWatchdog` is true, except for the first `measuredSessions`
/// Overview sessions after each launch, so real measurements keep flowing without it running forever.
enum OverviewStallWatchdogGate {
    static let defaultsKey = "OverviewStallWatchdog"
    static let measuredSessions = 20
    /// A transition that has run this long (seconds) is not ending: the watchdog thread and the frame clock stop.
    static let transitionTimeout: Double = 3

    /// `sessionsBegun` counts the session now starting.
    static func allows(sessionsBegun: Int, defaultsEnabled: Bool) -> Bool {
        defaultsEnabled || sessionsBegun <= measuredSessions
    }

    static func hasOverrun(transitionStart: Double, now: Double) -> Bool {
        now - transitionStart > transitionTimeout
    }
}

/// Samples the main thread's stack while an Overview open or close transition stalls, so the log names what blocked
/// it even when no timed section did.
///
/// While a transition runs, and only then, a high-priority background thread wakes every 2 ms and compares the
/// heartbeat (stamped by the measuring display link's callback on the main thread) with the clock. When the heartbeat
/// is older than 1.5 frame budgets it suspends the main thread, walks its frame-pointer chain, resumes it, and only
/// then symbolicates (`OverviewStallSamplingPolicy` decides when). The samples are folded into log lines when the
/// session ends (`OverviewStallReport`).
///
/// Off on anything but arm64, outside an app bundle (tests), when `isEnabled` is false, after the first
/// `OverviewStallWatchdogGate.measuredSessions` sessions unless the defaults key `OverviewStallWatchdog` is true, and
/// for the rest of the process after any Mach call fails. A transition running longer than
/// `OverviewStallWatchdogGate.transitionTimeout` stops it, with one log line.
final class OverviewStallWatchdog: @unchecked Sendable {
    static let shared = OverviewStallWatchdog()
    /// Kill switch.
    static let isEnabled = true
    private static let pollMicroseconds: useconds_t = 2_000

    private let running = Atomic<Bool>(false)
    private let generation = Atomic<UInt64>(0)
    private let heartbeatBits = Atomic<UInt64>(0)
    private let transitionStartBits = Atomic<UInt64>(0)
    private let budgetBits = Atomic<UInt64>(0)
    private let closing = Atomic<Bool>(false)
    private let disabled = Atomic<Bool>(false)
    private let sessionSamples = Atomic<Int>(0)
    private let capturing = Atomic<Bool>(false)
    private let samples = Mutex<[OverviewStallSample]>([])
    private let identity = Mutex<OverviewMainThreadIdentity?>(nil)
    private let sessionsBegun = Atomic<Int>(0)
    private let optedIn = Atomic<Bool>(false)
    private let timeoutLogged = Atomic<Bool>(false)
    private let isAppBundle: Bool
    private let defaults: UserDefaults

    init(requiresAppBundle: Bool = true, defaults: UserDefaults = .standard) {
        isAppBundle = !requiresAppBundle || Bundle.main.bundleURL.pathExtension == "app"
        self.defaults = defaults
    }

    private var canRun: Bool {
        #if arch(arm64)
            Self.isEnabled && isAppBundle && !disabled.load(ordering: .relaxed)
                && OverviewStallWatchdogGate.allows(
                    sessionsBegun: sessionsBegun.load(ordering: .relaxed),
                    defaultsEnabled: optedIn.load(ordering: .relaxed)
                )
        #else
            false
        #endif
    }

    /// A new session: earlier samples are dropped.
    @MainActor
    func beginSession() {
        sessionsBegun.wrappingAdd(1, ordering: .relaxed)
        optedIn.store(defaults.bool(forKey: OverviewStallWatchdogGate.defaultsKey), ordering: .relaxed)
        sessionSamples.store(0, ordering: .relaxed)
        samples.withLock { $0.removeAll() }
    }

    /// The session's samples, oldest first.
    @MainActor
    func takeSamples() -> [OverviewStallSample] {
        samples.withLock { taken in
            defer { taken.removeAll() }
            return taken
        }
    }

    /// A transition began, or changed direction: `ms_into` counts from here.
    @MainActor
    func transitionBegan(closing: Bool, budgetSeconds: Double, at now: Double = CACurrentMediaTime()) {
        guard canRun, budgetSeconds > 0 else { return }
        heartbeatBits.store(now.bitPattern, ordering: .releasing)
        transitionStartBits.store(now.bitPattern, ordering: .releasing)
        budgetBits.store(budgetSeconds.bitPattern, ordering: .releasing)
        self.closing.store(closing, ordering: .releasing)
        guard !running.load(ordering: .acquiring) else { return }
        let target: OverviewMainThreadIdentity
        if let stored = identity.withLock({ $0 }) {
            target = stored
        } else {
            target = OverviewMainThreadIdentity.current()
            identity.withLock { $0 = target }
        }
        running.store(true, ordering: .releasing)
        let mine = generation.wrappingAdd(1, ordering: .acquiringAndReleasing).newValue
        let thread = Thread { [self] in run(generation: mine, target: target) }
        thread.name = "app.zmniwm.overview.stall-watchdog"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    /// The frame budget changed (a session began on a display with another refresh rate).
    @MainActor
    func updateBudget(seconds: Double) {
        guard seconds > 0 else { return }
        budgetBits.store(seconds.bitPattern, ordering: .releasing)
    }

    /// The measuring display link's callback ran on the main thread.
    @MainActor
    func beat(at now: Double = CACurrentMediaTime()) {
        heartbeatBits.store(now.bitPattern, ordering: .releasing)
    }

    /// The transition ended: the watchdog thread stops within one poll.
    @MainActor
    func transitionEnded() {
        running.store(false, ordering: .releasing)
    }

    private func run(generation mine: UInt64, target: OverviewMainThreadIdentity) {
        #if arch(arm64)
            let capture = OverviewThreadStackCapture()
            var policy = OverviewStallSamplingPolicy()
            while running.load(ordering: .acquiring), generation.load(ordering: .acquiring) == mine,
                  !disabled.load(ordering: .acquiring)
            {
                usleep(Self.pollMicroseconds)
                let now = CACurrentMediaTime()
                if OverviewStallWatchdogGate.hasOverrun(
                    transitionStart: Double(bitPattern: transitionStartBits.load(ordering: .acquiring)),
                    now: now
                ) {
                    running.store(false, ordering: .releasing)
                    if !timeoutLogged.exchange(true, ordering: .acquiringAndReleasing) {
                        Log.overview.error("overview_stall_watchdog stopped: a transition ran past 3 s")
                    }
                    return
                }
                let heartbeat = Double(bitPattern: heartbeatBits.load(ordering: .acquiring))
                let budget = Double(bitPattern: budgetBits.load(ordering: .acquiring))
                guard policy.shouldSample(
                    now: now,
                    heartbeat: heartbeat,
                    budget: budget,
                    sessionSamples: sessionSamples.load(ordering: .acquiring)
                ) else { continue }
                // Two watchdog threads can overlap for one poll after a quick end and begin; only one captures.
                guard capturing.compareExchange(expected: false, desired: true, ordering: .acquiringAndReleasing)
                    .exchanged else { continue }
                let result = capture.capture(target)
                capturing.store(false, ordering: .releasing)
                guard result.stage == .none else {
                    disable(stage: result.stage.rawValue, code: result.code)
                    return
                }
                guard result.count > 0,
                      sessionSamples.wrappingAdd(1, ordering: .acquiringAndReleasing).newValue
                      <= OverviewStallSamplingPolicy.maximumSamplesPerSession
                else { continue }
                let addresses = Array(UnsafeBufferPointer(start: capture.frames, count: result.count))
                let start = Double(bitPattern: transitionStartBits.load(ordering: .acquiring))
                let sample = OverviewStallSample(
                    closing: closing.load(ordering: .acquiring),
                    millisecondsIntoTransition: max(0, now - start) * 1000,
                    frames: OverviewStackSymbolizer.symbolicate(addresses)
                )
                samples.withLock { $0.append(sample) }
            }
        #endif
    }

    private func disable(stage: String, code: kern_return_t) {
        guard !disabled.exchange(true, ordering: .acquiringAndReleasing) else { return }
        running.store(false, ordering: .releasing)
        Log.overview.error("overview_stall_watchdog disabled stage=\(stage) kr=\(code)")
    }
}
