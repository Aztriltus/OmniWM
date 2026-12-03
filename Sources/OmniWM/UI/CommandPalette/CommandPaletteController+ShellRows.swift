// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

extension CommandPaletteController {
    func menuRows(into data: inout ShellCommandPaletteData, limit: Float) {
        let items = filteredMenuItems
        var ids: [String] = []
        ids.reserveCapacity(items.count)
        var selected: Int?
        for index in items.indices {
            ids.append(shellRowKey(.menu(items[index].id)))
            if selectedItemID == .menu(items[index].id) { selected = index }
        }
        for index in sliceRows(ids: ids, selectedIndex: selected, limit: limit, into: &data) {
            var row = cachedShellRow(items[index])
            row.selected = index == selected
            data.rows.append(row)
        }
    }

    func cachedShellRow(_ item: MenuItemModel) -> ShellCommandPaletteData.Row {
        if let cached = shellMenuRowCache[item.id] { return cached }
        let row = ShellCommandPaletteData.Row(
            id: shellRowKey(.menu(item.id)), kind: .menu, title: item.title,
            subtitle: item.parentTitles.joined(separator: " > "),
            icon: .init(app: nil, pid: nil, symbol: nil),
            badges: item.keyboardShortcut.map { [.init(text: $0, tone: .shortcut, symbol: nil)] } ?? [],
            marks: [], hint: nil, hintShortcut: nil, selected: false, enabled: true
        )
        shellMenuRowCache[item.id] = row
        return row
    }

}
