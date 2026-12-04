// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

/// The tabs of a tabbed column, drawn as small app icons along the top edge of its card. Picking an icon shows that
/// tab.
struct OverviewTabStrip: Equatable {
    static let iconSize: CGFloat = 18
    static let minimumIconSize: CGFloat = 12
    static let spacing: CGFloat = 4
    static let padding: CGFloat = 4
    static let topInset: CGFloat = 6

    /// The card it sits on: the shown tab.
    let handle: WindowHandle
    /// Every tab in column order with its icon's frame, in layout coordinates.
    let icons: [Icon]
    /// The pill behind the icons.
    let frame: CGRect

    struct Icon: Equatable {
        let handle: WindowHandle
        let frame: CGRect
    }

    /// Lays the icons out centred along the top of `card`, shrinking them to fit a narrow card. Nil when even the
    /// smallest icons do not fit.
    init?(handle: WindowHandle, members: [WindowHandle], card: CGRect) {
        guard members.count > 1 else { return nil }
        let count = CGFloat(members.count)
        let room = card.width - 16 - Self.padding * 2 - Self.spacing * (count - 1)
        let size = min(Self.iconSize, floor(room / count))
        guard size >= Self.minimumIconSize, card.height >= size + Self.padding * 2 + Self.topInset * 2 else {
            return nil
        }
        let width = size * count + Self.spacing * (count - 1) + Self.padding * 2
        let height = size + Self.padding * 2
        let frame = CGRect(
            x: (card.midX - width / 2).rounded(),
            y: (card.maxY - Self.topInset - height).rounded(),
            width: width,
            height: height
        )
        self.handle = handle
        self.frame = frame
        icons = members.enumerated().map { index, member in
            Icon(
                handle: member,
                frame: CGRect(
                    x: frame.minX + Self.padding + CGFloat(index) * (size + Self.spacing),
                    y: frame.minY + Self.padding,
                    width: size,
                    height: size
                )
            )
        }
    }

    /// The tab whose icon is at `point`; the gaps between icons go to the nearer one.
    func tab(at point: CGPoint) -> WindowHandle? {
        guard frame.contains(point) else { return nil }
        return icons.min { abs($0.frame.midX - point.x) < abs($1.frame.midX - point.x) }?.handle
    }
}

extension OverviewLayout {
    func tabStrips(for section: OverviewWorkspaceSection) -> [OverviewTabStrip] {
        tabbedWindowGroups(in: section.workspaceId).compactMap { group in
            let members = group.filter { window(for: $0)?.matchesSearch == true }
            guard let active = members.lazy.compactMap({ window(for: $0) }).first(where: \.isDisplayed) else {
                return nil
            }
            return OverviewTabStrip(handle: active.handle, members: members, card: active.overviewFrame)
        }
    }

    func tabStrip(at point: CGPoint) -> OverviewTabStrip? {
        let adjusted = CGPoint(x: point.x, y: point.y + scrollOffset)
        return workspaceSections.lazy.flatMap { tabStrips(for: $0) }.first { $0.frame.contains(adjusted) }
    }

    var searchResultCount: Int {
        workspaceSections.reduce(0) { count, section in
            count + section.windows.lazy.filter(\.matchesSearch).count
        }
    }
}
