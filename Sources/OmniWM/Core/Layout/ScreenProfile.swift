// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

/// An exact share of the screen, k / n, kept reduced.
struct ScreenFraction: Hashable, Comparable, Sendable, CustomStringConvertible {
    let numerator: Int
    let denominator: Int

    init(_ numerator: Int, _ denominator: Int) {
        precondition(denominator > 0 && numerator > 0 && numerator <= denominator)
        let divisor = Self.greatestCommonDivisor(numerator, denominator)
        self.numerator = numerator / divisor
        self.denominator = denominator / divisor
    }

    static let whole = ScreenFraction(1, 1)

    var value: Double {
        Double(numerator) / Double(denominator)
    }

    var description: String {
        denominator == 1 ? "\(numerator)" : "\(numerator)/\(denominator)"
    }

    /// Parses "k/n" or "1".
    init?(parsing text: String) {
        let parts = text.split(separator: "/", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        switch parts.count {
        case 1:
            guard parts[0] == "1" else { return nil }
            self = .whole
        case 2:
            guard let numerator = Int(parts[0]), let denominator = Int(parts[1]),
                  denominator > 0, numerator > 0, numerator <= denominator
            else { return nil }
            self.init(numerator, denominator)
        default:
            return nil
        }
    }

    static func < (lhs: ScreenFraction, rhs: ScreenFraction) -> Bool {
        lhs.numerator * rhs.denominator < rhs.numerator * lhs.denominator
    }

    private static func greatestCommonDivisor(_ a: Int, _ b: Int) -> Int {
        var (a, b) = (a, b)
        while b != 0 { (a, b) = (b, a % b) }
        return a
    }
}

enum ScreenKind: String, CaseIterable, Sendable {
    case laptop
    case external
    case large

    /// An external display whose usable width in points reaches this is Large.
    static let largeWidthInPoints: Double = 3000

    static func classify(isBuiltIn: Bool, widthInPoints: Double) -> ScreenKind {
        if isBuiltIn { return .laptop }
        return widthInPoints >= largeWidthInPoints ? .large : .external
    }

    /// The kinds settings offers options for: those of the connected screens, each once, in the order the kinds
    /// are declared. With no screen connected it is `fallback` alone, so the page never loses its screen options.
    static func shown(forConnected kinds: [ScreenKind], fallback: ScreenKind) -> [ScreenKind] {
        let shown = allCases.filter(kinds.contains)
        return shown.isEmpty ? [fallback] : shown
    }

    var defaultRows: Int {
        self == .large ? 2 : 1
    }

    var defaultOpeningWidth: ScreenFraction {
        switch self {
        case .laptop: .whole
        case .external: ScreenFraction(1, 2)
        case .large: ScreenFraction(1, 3)
        }
    }
}

/// Which ways the screen divides: a non-empty subset of halves (2), thirds (3) and quarters (4).
struct ScreenDivisions: Hashable, Sendable {
    static let allowed: [Int] = [2, 3, 4]
    static let `default` = ScreenDivisions(validated: [2, 3])

    /// Sorted, distinct, each one of `allowed`, never empty.
    let values: [Int]

    private init(validated values: [Int]) {
        self.values = values
    }

    /// Nil when nothing allowed remains.
    init?(_ raw: [Int]) {
        let kept = Self.allowed.filter(raw.contains)
        guard !kept.isEmpty else { return nil }
        self.init(validated: kept)
    }

    /// Unknown values are dropped; an empty result falls back to the default.
    static func normalized(_ raw: [Int]) -> ScreenDivisions {
        ScreenDivisions(raw) ?? .default
    }

    var widths: [ScreenFraction] {
        Array(Set(values.flatMap { n in (1 ... n).map { ScreenFraction($0, n) } })).sorted()
    }
}

struct ScreenProfile: Equatable, Sendable {
    /// Two shares closer than this count as the same width.
    static let matchTolerance = 0.001
    /// How many windows a column holds before a new window opens a new column.
    static let allowedRows = [1, 2]

    let kind: ScreenKind
    let divisions: ScreenDivisions
    let widths: [ScreenFraction]
    let openingWidth: ScreenFraction
    /// The opening width the user asked for. It is what is remembered and saved; `openingWidth` is the nearest of
    /// the screen's widths to it, so turning a division off and on again returns to it.
    let requestedOpeningWidth: ScreenFraction
    /// 1 or 2; anything else falls back to the kind's default.
    let rows: Int

    init(
        kind: ScreenKind,
        divisions: ScreenDivisions = .default,
        openingWidth: ScreenFraction? = nil,
        rows: Int? = nil
    ) {
        self.kind = kind
        self.divisions = divisions
        let widths = divisions.widths
        self.widths = widths
        let wanted = openingWidth ?? kind.defaultOpeningWidth
        requestedOpeningWidth = wanted
        self.openingWidth = widths.contains(wanted) ? wanted : Self.nearest(in: widths, to: wanted.value)
        self.rows = rows.flatMap { Self.allowedRows.contains($0) ? $0 : nil } ?? kind.defaultRows
    }

    static func defaults(for kind: ScreenKind) -> ScreenProfile {
        ScreenProfile(kind: kind)
    }

    /// How many opening-width columns fit side by side.
    var visibleColumnCount: Int {
        max(1, Int((1 / openingWidth.value).rounded()))
    }

    func nearestWidth(to share: Double) -> ScreenFraction {
        Self.nearest(in: widths, to: share)
    }

    /// The narrowest width clearly wider than `share`, or nil at the widest.
    func nextWider(than share: Double) -> ScreenFraction? {
        widths.first { $0.value > share + Self.matchTolerance }
    }

    /// The widest width clearly narrower than `share`, or nil at the narrowest.
    func nextNarrower(than share: Double) -> ScreenFraction? {
        widths.last { $0.value < share - Self.matchTolerance }
    }

    func index(of share: Double) -> Int? {
        widths.firstIndex { abs($0.value - share) <= Self.matchTolerance }
    }

    /// Where a dragged column settles: the nearest width its windows can take. Narrower widths than
    /// `minimumShare` are skipped, so a nearest width below the minimum gives way to the next one up;
    /// so are widths past `maximumShare`. When nothing fits both, the minimum wins.
    func settledWidth(forShare share: Double, minimumShare: Double, maximumShare: Double? = nil) -> ScreenFraction {
        let tolerance = Self.matchTolerance
        let fitting = widths.filter { width in
            width.value >= minimumShare - tolerance
                && maximumShare.map { width.value <= $0 + tolerance } != false
        }
        if !fitting.isEmpty { return Self.nearest(in: fitting, to: share) }
        return widths.first { $0.value >= minimumShare - tolerance } ?? widths[widths.count - 1]
    }

    private static func nearest(in widths: [ScreenFraction], to share: Double) -> ScreenFraction {
        var best = widths[0]
        var bestDistance = abs(best.value - share)
        for width in widths.dropFirst() {
            let distance = abs(width.value - share)
            // Ascending order, so `<=` lets the wider of two equally near widths win.
            if distance <= bestDistance + 1e-12 {
                best = width
                bestDistance = distance
            }
        }
        return best
    }
}
