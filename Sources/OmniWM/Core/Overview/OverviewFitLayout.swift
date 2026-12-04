// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

/// Fits the whole strip into Overview with nothing to scroll. Pure, so the rule is testable.
///
/// Columns keep their order and their true proportions (their real width by their real height), all shrunk by one
/// scale, and wrap onto lines like text. The number of lines is the one that gives the largest scale; lines are
/// balanced so the widest is as narrow as it can be, centred across the area, and the block of lines is centred down
/// it. On a tie in scale the fewer lines win, and the scale never passes `maximumScale`, so a nearly empty strip does
/// not blow its cards up past a comfortable size.
enum OverviewFitLayout {
    /// Space between neighbouring cards on a line, in points.
    static let columnGap: CGFloat = 24
    /// Space between lines, in points: room for the title shown under a card.
    static let lineGap: CGFloat = 40
    /// The largest share of real size a card is drawn at.
    static let maximumScale: CGFloat = 0.6
    /// Two scales closer than this share of each other are a tie, and the fewer lines win.
    static let tieTolerance: CGFloat = 0.01
    /// Margins of the area cards may use, in points: sides, bottom, and top below the search field.
    static let sideMargin: CGFloat = 48
    static let bottomMargin: CGFloat = 56
    static let topMargin: CGFloat = 80

    struct Result: Equatable {
        /// Real points to Overview points, the same for every card.
        let scale: CGFloat
        /// The columns on each line, in order.
        let lines: [Range<Int>]
        /// Each column's card block, in the order given.
        let slots: [CGRect]
        /// Each line's band: the full width of the area, as tall as the line.
        let lineFrames: [CGRect]

        static let empty = Result(scale: 0, lines: [], slots: [], lineFrames: [])

        func line(of column: Int) -> Int? {
            lines.firstIndex { $0.contains(column) }
        }
    }

    /// The area cards may use on a screen of `bounds`, below a top inset such as the notch.
    static func area(in bounds: CGRect, topInset: CGFloat = 0) -> CGRect {
        let top = topMargin + max(0, topInset)
        return CGRect(
            x: bounds.minX + sideMargin,
            y: bounds.minY + bottomMargin,
            width: max(1, bounds.width - sideMargin * 2),
            height: max(1, bounds.height - bottomMargin - top)
        )
    }

    /// Lays out columns of real `sizes` (points) inside `area` (y up: the first line is at the top).
    static func fit(_ sizes: [CGSize], in area: CGRect) -> Result {
        let count = sizes.count
        guard count > 0, area.width > 0, area.height > 0,
              sizes.allSatisfy({ $0.width > 0 && $0.height > 0 && $0.width.isFinite && $0.height.isFinite })
        else { return .empty }
        let lineHeight = sizes.map(\.height).max() ?? 1

        var chosen: (scale: CGFloat, lines: [Range<Int>])?
        for lineCount in 1 ... count {
            let heightScale = (area.height - lineGap * CGFloat(lineCount - 1)) / (CGFloat(lineCount) * lineHeight)
            guard heightScale > 0 else { break }
            // More lines only ever lower the height limit, so once it cannot beat the best there is no point going on.
            if let chosen, heightScale <= chosen.scale * (1 + tieTolerance) { break }
            guard let candidate = best(sizes, lineCount: lineCount, in: area) else { continue }
            if chosen.map({ candidate.scale > $0.scale * (1 + tieTolerance) }) ?? true {
                chosen = candidate
            }
        }
        guard let chosen, chosen.scale > 0 else { return .empty }
        return place(sizes, lines: chosen.lines, scale: chosen.scale, lineHeight: lineHeight, in: area)
    }

    /// The best layout on exactly `lineCount` lines: its lines and its scale, capped.
    static func best(_ sizes: [CGSize], lineCount: Int, in area: CGRect) -> (scale: CGFloat, lines: [Range<Int>])? {
        guard lineCount >= 1, lineCount <= sizes.count, let lineHeight = sizes.map(\.height).max(), lineHeight > 0
        else { return nil }
        let heightScale = (area.height - lineGap * CGFloat(lineCount - 1)) / (CGFloat(lineCount) * lineHeight)
        guard heightScale > 0, let partition = balancedLines(sizes, count: lineCount, width: area.width) else {
            return nil
        }
        return (min(maximumScale, heightScale, partition.scale), partition.lines)
    }

    /// The split of the columns into exactly `count` lines whose tightest line allows the largest scale, and that
    /// scale. Dynamic programming over split points; a line's limit is the area width less its gaps over its width.
    private static func balancedLines(
        _ sizes: [CGSize],
        count lineCount: Int,
        width: CGFloat
    ) -> (lines: [Range<Int>], scale: CGFloat)? {
        let count = sizes.count
        guard lineCount <= count else { return nil }
        var prefix = [CGFloat](repeating: 0, count: count + 1)
        for index in 0 ..< count { prefix[index + 1] = prefix[index] + sizes[index].width }
        func limit(_ start: Int, _ end: Int) -> CGFloat {
            let available = width - columnGap * CGFloat(end - start - 1)
            let content = prefix[end] - prefix[start]
            return available > 0 && content > 0 ? available / content : 0
        }
        // best[lines][end]: the largest scale for columns 0..<end on `lines` lines; split[lines][end] where the last
        // line starts.
        var best = [[CGFloat]](repeating: [CGFloat](repeating: -1, count: count + 1), count: lineCount + 1)
        var split = [[Int]](repeating: [Int](repeating: 0, count: count + 1), count: lineCount + 1)
        best[0][0] = .greatestFiniteMagnitude
        for lines in 1 ... lineCount {
            for end in lines ... count {
                for start in (lines - 1) ..< end where best[lines - 1][start] >= 0 {
                    let scale = min(best[lines - 1][start], limit(start, end))
                    // Strictly better only: on a tie the earlier lines stay fuller, as text wraps.
                    if scale > best[lines][end] {
                        best[lines][end] = scale
                        split[lines][end] = start
                    }
                }
            }
        }
        guard best[lineCount][count] > 0 else { return nil }
        var lines: [Range<Int>] = []
        var end = count
        for line in stride(from: lineCount, to: 0, by: -1) {
            let start = split[line][end]
            lines.insert(start ..< end, at: 0)
            end = start
        }
        return (lines, best[lineCount][count])
    }

    private static func place(
        _ sizes: [CGSize],
        lines: [Range<Int>],
        scale: CGFloat,
        lineHeight: CGFloat,
        in area: CGRect
    ) -> Result {
        let drawnLineHeight = lineHeight * scale
        let blockHeight = drawnLineHeight * CGFloat(lines.count) + lineGap * CGFloat(lines.count - 1)
        var top = area.midY + blockHeight / 2
        var slots = [CGRect](repeating: .zero, count: sizes.count)
        var lineFrames: [CGRect] = []
        for line in lines {
            let width = line.reduce(0) { $0 + sizes[$1].width * scale } + columnGap * CGFloat(line.count - 1)
            var x = area.midX - width / 2
            let bottom = top - drawnLineHeight
            for index in line {
                let size = CGSize(width: sizes[index].width * scale, height: sizes[index].height * scale)
                slots[index] = CGRect(
                    x: x, y: bottom + (drawnLineHeight - size.height) / 2, width: size.width, height: size.height
                )
                x += size.width + columnGap
            }
            lineFrames.append(CGRect(x: area.minX, y: bottom, width: area.width, height: drawnLineHeight))
            top = bottom - lineGap
        }
        return Result(scale: scale, lines: lines, slots: slots, lineFrames: lineFrames)
    }

    /// Maps `frame`, given inside the real column rectangle `column`, into that column's card block `slot`.
    static func map(_ frame: CGRect, from column: CGRect, to slot: CGRect, scale: CGFloat) -> CGRect {
        CGRect(
            x: slot.minX + (frame.minX - column.minX) * scale,
            y: slot.minY + (frame.minY - column.minY) * scale,
            width: max(1, frame.width * scale),
            height: max(1, frame.height * scale)
        )
    }
}

extension OverviewFitLayout {
    /// One strip fitted: the cards of its columns and of every window in them.
    struct StripPlacement: Equatable {
        let fit: Result
        /// Each placed column: its index in the snapshot's column list and its card block.
        let columns: [(snapshotIndex: Int, slot: CGRect)]
        let tiles: [WindowToken: CGRect]

        static func == (lhs: StripPlacement, rhs: StripPlacement) -> Bool {
            lhs.fit == rhs.fit && lhs.tiles == rhs.tiles
                && lhs.columns.map(\.snapshotIndex) == rhs.columns.map(\.snapshotIndex)
                && lhs.columns.map(\.slot) == rhs.columns.map(\.slot)
        }
    }

    /// Fits `snapshot`'s columns into `area`, each window drawn where it sits inside its column.
    static func place(_ snapshot: NiriOverviewWorkspaceSnapshot, in area: CGRect) -> StripPlacement {
        let placed: [(index: Int, rect: CGRect)] = snapshot.columns.enumerated().compactMap { index, column in
            let rect = column.stripFrame
                ?? column.tiles.compactMap(\.stripFrame).reduce(CGRect.null) { $0.union($1) }
            guard !rect.isNull, rect.width > 0, rect.height > 0 else { return nil }
            return (index, rect)
        }
        let fit = fit(placed.map(\.rect.size), in: area)
        guard fit.slots.count == placed.count else {
            return StripPlacement(fit: .empty, columns: [], tiles: [:])
        }
        var tiles: [WindowToken: CGRect] = [:]
        for (position, column) in placed.enumerated() {
            let slot = fit.slots[position]
            for tile in snapshot.columns[column.index].tiles {
                guard let frame = tile.stripFrame else {
                    tiles[tile.token] = slot
                    continue
                }
                // A fullscreen window is placed against the screen, not its column: it fills the card.
                if tile.isViewportAnchored, !column.rect.insetBy(dx: -2, dy: -2).contains(frame) {
                    tiles[tile.token] = aspectFit(frame.size, in: slot)
                } else {
                    tiles[tile.token] = map(frame, from: column.rect, to: slot, scale: fit.scale)
                }
            }
        }
        return StripPlacement(
            fit: fit,
            columns: placed.enumerated().map { ($0.element.index, fit.slots[$0.offset]) },
            tiles: tiles
        )
    }

    static func aspectFit(_ size: CGSize, in bounds: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0 else { return bounds }
        let scale = min(bounds.width / size.width, bounds.height / size.height)
        let fitted = CGSize(width: size.width * scale, height: size.height * scale)
        return CGRect(
            x: bounds.midX - fitted.width / 2, y: bounds.midY - fitted.height / 2,
            width: fitted.width, height: fitted.height
        )
    }
}
